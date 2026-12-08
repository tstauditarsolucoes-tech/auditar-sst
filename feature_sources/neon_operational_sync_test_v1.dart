import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_inbox_v1.dart';
import 'neon_operational_sync_v1.dart';

const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const epoch='sst-homologacao-20261207';
int serial=0;
String op()=> '00000000-0000-4000-8000-${(++serial).toString().padLeft(12,'0')}';
void check(bool x,String m){if(!x)throw StateError(m);}
Map<String,dynamic> edit(String id,String title)=> {
 'table':'inspections','id':id,'companyId':company,'deleted':false,
 'localVersion':1,'baseServerVersion':0,'payload':{'company_id':company,'title':title}
};
Map<String,dynamic> remote(String id,int v,String title)=> {
 'table':'inspections','id':id,'companyId':company,'deleted':false,
 'serverVersion':v,'payload':{'company_id':company,'title':title}
};
Future<void> fails(Future<void> Function() run,String code)async{
 try{await run();}on CentralSyncException catch(e){check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected $code');
}
Future<void> main()async{
 sqfliteFfiInit();
 final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
 try {
  await db.execute('CREATE TABLE qa_inspections(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,title TEXT NOT NULL)');
  final out=NeonOutbox(db,account:'qa1',companyId:company,epoch:epoch,deviceId:'qa',
   platform:'windows',newOperationId:op);
  int pushes=0;
  bool remoteFail=true;
  final transport=NeonSyncTransport(origin:Uri.parse('https://central.example'),
   expectedAccount:'qa1',expectedEpoch:epoch,
   token:()async=>'qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'qa1'}))).replaceAll('=','')}.token',
   sender:(method,uri,token,body)async{
    Map<String,dynamic> r;
    if(uri.path.endsWith('/capabilities')){
      r={'ok':true,'protocol':'sst-sync-v1','epoch':epoch};
    }else if(uri.path.endsWith('/push')){
      pushes++;
      final changes=(jsonDecode(body!)['changes'] as List);
      check(changes.length==1 && changes.single['id']=='local','only new local edit');
      r={'ok':true,'processed':1,'accepted':1,'version':1,'acceptedChanges':[
        {'table':'inspections','id':'local','localVersion':1,'serverVersion':1}],'conflicts':[]};
    }else{
      final since=int.parse(uri.queryParameters['sinceVersion']!);
      r={'ok':true,'version':2,'nextSinceVersion':2,'hasMore':false,
       'changes':since==0?[remote('local',1,'local'),remote('remote',2,'remote')]:[]};
    }
    return CentralResponse(200,jsonEncode(r));
   });
  final sync=NeonOperationalSync(outbox:out,transport:transport,
   writeLocal:(tx,row)async{
    final p=row['payload'] as Map;
    if(p['title']=='fail')throw const CentralSyncException('local_failure');
    await tx.insert('qa_inspections',{'id':row['id'],'company_id':company,'title':p['title']});
   },writeRemote:(tx,row)async{
    final p=row['payload'] as Map;
    if(remoteFail && row['id']=='remote')throw const CentralSyncException('remote_failure');
    await tx.insert('qa_inspections',{'id':row['id'],'company_id':company,'title':p['title']},
     conflictAlgorithm:ConflictAlgorithm.replace);
   });
  await sync.initialize();
  await fails(()async{await sync.recordEdit(edit('bad','fail'));},'local_failure');
  check((await out.pending()).isEmpty,'failed local write rolls back outbox');
  await sync.recordEdit(edit('local','local'));
  check((await db.query('qa_inspections')).length==1 && (await out.pending()).length==1,'atomic local write');
  final a=sync.synchronize(),b=sync.synchronize();
  check(identical(a,b),'single flight');
  await fails(()async{await a;},'remote_failure');
  check(pushes==1 && await sync.inbox.cursor()==0,'remote failure does not advance cursor');
  check((await sync.inbox.remoteRecords()).isEmpty,'remote mirror rolled back');
  check((await db.query('qa_inspections')).length==1,'operational rollback');
  remoteFail=false;
  final done=await sync.synchronize();
  check(done['cursor']==2 && pushes==1,'retry remote without resending accepted local edit');
  check((await db.query('qa_inspections')).length==2,'remote business write');
  await sync.close();
  await fails(()async{await sync.recordEdit(edit('closed','closed'));},'session_closed');
  final previewOut=NeonOutbox(db,account:'qa2',companyId:company,epoch:epoch,
   deviceId:'qa',platform:'windows',newOperationId:op);
  final preview=NeonInbox(previewOut);await preview.initialize();
  await preview.applyPage(0,{'ok':true,'changes':[remote('old',1,'old')],
   'nextSinceVersion':1,'version':1,'hasMore':false});
  final otherTransport=NeonSyncTransport(origin:Uri.parse('https://central.example'),
   expectedAccount:'qa2',expectedEpoch:epoch,token:()async=>null);
  final next=NeonOperationalSync(outbox:previewOut,transport:otherTransport,
   writeLocal:(_,__)async{},writeRemote:(_,__)async{});
  await fails(next.initialize,'operational_bootstrap_required');
  print('NEON_OPERATIONAL_SYNC_TEST_OK');
 } finally {await db.close();}
}
