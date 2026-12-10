import 'dart:convert';
import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';

const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const epoch='sst-homologacao-20261207';
int seq=0;
String newId()=> '00000000-0000-4000-8000-${(++seq).toString().padLeft(12,'0')}';
void check(bool ok,String name){if(!ok)throw StateError(name);}
Map<String,dynamic> change(String id,int local,{int base=0,String c=company})=>{
  'table':'inspections','id':id,'companyId':c,'localVersion':local,
  'baseServerVersion':base,'deleted':false,'payload':{'company_id':c,'title':'QA $local'}
};
NeonOutbox queue(Database db,{String account='qa1',String c=company,String e=epoch})=>
  NeonOutbox(db,account:account,companyId:c,epoch:e,deviceId:'qa-device',platform:'windows',newOperationId:newId);
Map<String,dynamic> result(List<Map<String,dynamic>> accepted,List<Map<String,dynamic>> conflicts,int high)=> {
  'ok':true,'processed':accepted.length+conflicts.length,'accepted':accepted.length,
  'version':high,'acceptedChanges':accepted,'conflicts':conflicts
};
Map<String,dynamic> ack(String id,int local,int server)=> {
  'table':'inspections','id':id,'localVersion':local,'serverVersion':server
};
Future<void> fails(Future<void> Function() run,String code) async {
  try {await run();} on CentralSyncException catch(e) {check(e.code==code,'expected $code got ${e.code}');return;}
  throw StateError('expected $code');
}
Future<void> main() async {
  sqfliteFfiInit();
  final dir=await Directory.systemTemp.createTemp('sst-outbox-');
  final path='${dir.path}${Platform.pathSeparator}test.sqlite';
  Database? db;
  try {
    db=await databaseFactoryFfi.openDatabase(path);
    var q=queue(db);
    await q.initialize();
    check(await q.prepare()==null,'empty environment');
    await q.enqueue(change('a',1));await q.enqueue(change('b',1));
    final first=(await q.prepare())!;
    final body=first.body;
    check(first.localVersions.length==2,'two records');
    await q.enqueue(change('a',2));
    // Restart before response arrives.
    await db.close();db=await databaseFactoryFfi.openDatabase(path);
    q=queue(db);await q.initialize();
    final restored=(await q.prepare())!;
    check(restored.body==body,'retry exact same operation and body');
    check(await queue(db,account:'qa2').prepare()==null,'account isolation');
    check(await queue(db,c:other).prepare()==null,'company isolation');
    check(await queue(db,e:'another-epoch-20261207').prepare()==null,'epoch isolation');
    await fails(()async{await q.complete(restored,result([ack('a',1,3)],[],3));},'invalid_response');
    check((await q.prepare())!.body==body,'invalid reply leaves batch');
    // Error on second acknowledgement must roll back the first update.
    await fails(()async{await q.complete(restored,result([ack('a',1,3),ack('b',1,0)],[],3));},'invalid_response');
    check((await q.pending()).first['base_version']==0,'atomic rollback');
    await q.complete(restored,result([ack('a',1,3)],[{...ack('b',1,2),'payload':{'title':'remote'}}],3));
    final pending=await q.pending();
    check(pending.length==2,'new edit and conflict retained');
    check(pending.first['local_version']==2 && pending.first['base_version']==3,'new edit rebased');
    check(pending.last['conflict_json']!=null,'conflict retained');
    final next=(await q.prepare())!;
    final decoded=jsonDecode(next.body);
    check(decoded['changes'].length==1 && decoded['changes'][0]['baseServerVersion']==3,'only non-conflict batched');
    await fails(()async{await q.complete(restored,result([ack('a',1,3)],[ack('b',1,2)],3));},'stale_batch');
    await q.complete(next,result([ack('a',2,4)],[],4));
    check(await q.prepare()==null,'conflict is not automatically retried');
    check((await q.pending()).length==1,'accepted current edit cleared');
    await fails(()async{await q.enqueue(change('a',3,base:0));},'unknown_base_version');
    await q.enqueue(change('a',3,base:4));
    final t=NeonSyncTransport(origin:Uri.parse('https://central.example'),expectedEpoch:epoch,expectedAccount:'qa1',
      token:()async=>'qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'qa1'}))).replaceAll('=','')}.token',sender:(_,__,___,____)async=>const CentralResponse(503,''));
    final saved=(await q.prepare())!.body;
    await fails(()async{await q.sendOnce(t);},'central_not_ready');
    check((await q.prepare())!.body==saved,'offline failure leaves frozen batch');
    final wrong=NeonSyncTransport(origin:Uri.parse('https://central.example'),
      expectedEpoch:epoch,expectedAccount:'qa1',expectedCompany:other,
      token:()async=>throw StateError('cross-company must not request token'),
      sender:(_,__,___,____)async=>throw StateError('cross-company must not send'));
    await fails(()async{await q.sendOnce(wrong);},'scope_mismatch');
    check((await q.prepare())!.body==saved,'other company does not change batch');
    // Three independent file-backed clients with synthetic data only. The
    // server accepts once, then loses its response; restart and replay.
    final acceptedOperations=<String,String>{};
    for(final platform in ['android','windows','web']){
      final qaPath='${dir.path}${Platform.pathSeparator}$platform.sqlite';
      const qaEpoch='sst-homologacao-20261208-v1';
      final token='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'qa1'}))).replaceAll('=','')}.token';
      var client=await databaseFactoryFfi.openDatabase(qaPath);
      NeonOutbox makeQueue()=>NeonOutbox(client,account:'qa1',companyId:company,
        epoch:qaEpoch,deviceId:'qa-$platform',platform:platform,newOperationId:newId);
      var loseReply=true;
      final transport=NeonSyncTransport(origin:Uri.parse('https://central.example'),
        expectedEpoch:qaEpoch,expectedAccount:'qa1',expectedCompany:company,
        token:()async=>token,sender:(method,uri,token,body)async{
          if(uri.path.endsWith('/capabilities'))return CentralResponse(200,jsonEncode(
            {'ok':true,'protocol':'sst-sync-v1','epoch':qaEpoch}));
          final data=jsonDecode(body!) as Map;
          final operation=data['operation_id'] as String;
          final previous=acceptedOperations[operation];
          if(previous==null){acceptedOperations[operation]=body;}
          else{check(previous==body,'retry exact frozen payload');}
          if(loseReply){loseReply=false;throw StateError('reply lost after commit');}
          return CentralResponse(200,jsonEncode(result([ack(platform,1,1)],[],1)));
        });
      try{
        var clientQueue=makeQueue();await clientQueue.initialize();
        await clientQueue.enqueue(change(platform,1));
        await fails(()async{await clientQueue.sendOnce(transport);},'connection_unavailable');
        final exact=(await clientQueue.prepare())!.body;
        await client.close();client=await databaseFactoryFfi.openDatabase(qaPath);
        clientQueue=makeQueue();await clientQueue.initialize();
        check((await clientQueue.prepare())!.body==exact,'$platform durable restart');
        check(await clientQueue.sendOnce(transport),'$platform retry acknowledged');
        check((await clientQueue.pending()).isEmpty,'$platform no duplicate pending');
        check(!await clientQueue.sendOnce(transport),'$platform idle after acknowledgement');
      }finally{await client.close();}
    }
    check(acceptedOperations.length==3,'one unique operation per platform');
    print('NEON_OUTBOX_TEST_OK');
  } finally {await db?.close();await dir.delete(recursive:true);}
}
