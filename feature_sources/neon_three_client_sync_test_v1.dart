// Three independent persisted clients against one deterministic fake server.
// No credentials, no production data, no claim of native browser runtime.
import 'dart:convert';
import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_operational_sync_v1.dart';

const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const epoch='sst-homologacao-20261208-v1';
int seq=0;
String op()=> '00000000-0000-4000-8000-'+(++seq).toString().padLeft(12,'0');
void check(bool ok,String label){if(!ok)throw StateError(label);}
class Server {
 int version=0;
 bool online=true,loseReply=false;
 final records=<String,Map<String,dynamic>>{};
 final history=<Map<String,dynamic>>[];
 final receipts=<String,({String body,String response})>{};
 Future<CentralResponse> send(String method,Uri uri,String token,String? body)async{
  if(!online)return const CentralResponse(503,'');
  if(uri.path.endsWith('/capabilities'))return CentralResponse(200,jsonEncode(
   {'ok':true,'protocol':'sst-sync-v1','epoch':epoch}));
  check(uri.path.contains(company),'company scoped');
  if(uri.path.endsWith('/pull')){
   final since=int.parse(uri.queryParameters['sinceVersion']!);
   final rows=history.where((r)=>(r['serverVersion'] as int)>since).toList();
   return CentralResponse(200,jsonEncode({'ok':true,'changes':rows,
    'version':version,'nextSinceVersion':rows.isEmpty?since:rows.last['serverVersion'],'hasMore':false}));
  }
  final batch=jsonDecode(body!) as Map;
  final operation=batch['operation_id'] as String;
  final prior=receipts[operation];
  if(prior!=null){check(prior.body==body,'identical replay');return CentralResponse(200,prior.response);}
  final accepted=<Map<String,dynamic>>[],conflicts=<Map<String,dynamic>>[];
  for(final raw in batch['changes'] as List){
   final row=Map<String,dynamic>.from(raw as Map),id=row['id'] as String;
   final existing=records[id];
   final ack={'id':id,'table':row['table'],'localVersion':row['localVersion']};
   if(row['baseServerVersion']!=(existing?['serverVersion']??0)){
    conflicts.add({...?existing,...ack,'serverVersion':existing?['serverVersion']??0});
   }else{
    final remote={'table':row['table'],'id':id,'companyId':company,
     'deleted':false,'payload':row['payload'],'serverVersion':++version};
    records[id]=remote;history.add(remote);accepted.add({...ack,'serverVersion':version});
   }
  }
  final response=jsonEncode({'ok':true,'version':version,'processed':accepted.length+conflicts.length,
   'accepted':accepted.length,'acceptedChanges':accepted,'conflicts':conflicts});
  receipts[operation]=(body:body,response:response);
  if(loseReply){loseReply=false;throw StateError('response lost after commit');}
  return CentralResponse(200,response);
 }
}
class Client {
 final String path,platform;
 final Server server;
 late Database db;
 late NeonOperationalSync sync;
 bool opened=false;
 Client(this.path,this.platform,this.server);
 Future<void> open()async{
  db=await databaseFactoryFfi.openDatabase(path);opened=true;
  await db.execute('CREATE TABLE IF NOT EXISTS qa_inspections(id TEXT PRIMARY KEY,title TEXT NOT NULL)');
  final out=NeonOutbox(db,account:'qa',companyId:company,epoch:epoch,
   deviceId:'qa-$platform',platform:platform,newOperationId:op);
  Future<void> writer(Transaction tx,Map<String,dynamic> row)async{
   await tx.insert('qa_inspections',{'id':row['id'],'title':(row['payload'] as Map)['title']},
    conflictAlgorithm:ConflictAlgorithm.replace);
  }
  final transport=NeonSyncTransport(origin:Uri.parse('https://central.example'),
   expectedAccount:'qa',expectedCompany:company,expectedEpoch:epoch,
   token:()async=>'qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'qa'}))).replaceAll('=','')}.token',
   sender:server.send);
  sync=NeonOperationalSync(outbox:out,transport:transport,writeLocal:writer,writeRemote:writer);
  await sync.initialize();
 }
 Future<void> close()async{if(!opened)return;await sync.close();await db.close();opened=false;}
 Future<void> edit(String title,int base,int local)=>sync.recordEdit({
  'table':'inspections','id':'shared','companyId':company,'deleted':false,
  'baseServerVersion':base,'localVersion':local,'payload':{'company_id':company,'title':title}});
 Future<String> title()async=>(await db.query('qa_inspections')).single['title'] as String;
}
Future<void> failure(Future<Map<String,int>> Function() run,String code)async{
 try{await run();}on CentralSyncException catch(e){check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected failure $code');
}
Future<void> main()async{
 sqfliteFfiInit();
 final dir=await Directory.systemTemp.createTemp('sst-three-client-');
 final server=Server();
 final clients=['android','windows','web'].map((p)=>Client(
  '${dir.path}${Platform.pathSeparator}$p.sqlite',p,server)).toList();
 final a=clients[0],w=clients[1],b=clients[2];
 try{
  for(final c in clients){await c.open();}
  server.online=false;
  await a.edit('android offline',0,1);
  await failure(a.sync.synchronize,'central_not_ready');
  final body=(await a.sync.outbox.prepare())!.body;
  await a.close();await a.open();
  check(await a.title()=='android offline','offline local record persisted');
  check((await a.sync.outbox.prepare())!.body==body,'exact operation persisted');
  server.online=true;server.loseReply=true;
  await failure(a.sync.synchronize,'connection_unavailable');
  check(server.version==1&&server.receipts.length==1,'committed once before lost reply');
  await a.close();await a.open();
  await a.sync.synchronize();
  check(server.version==1&&server.receipts.length==1,'restart retry no duplication');
  await w.sync.synchronize();await b.sync.synchronize();
  check(await w.title()=='android offline'&&await b.title()=='android offline','both receive android');
  server.online=false;
  await w.edit('windows edit',1,2);await b.edit('web edit',1,2);
  await failure(w.sync.synchronize,'central_not_ready');
  await failure(b.sync.synchronize,'central_not_ready');
  await b.close();await b.open();
  check(await b.title()=='web edit','web-tagged SQLite edit survives restart');
  server.online=true;
  await w.sync.synchronize();await b.sync.synchronize();await a.sync.synchronize();
  check(server.version==2,'one competing update accepted');
  check(await a.title()=='windows edit'&&await w.title()=='windows edit','windows update reaches android');
  check(await b.title()=='web edit','conflict preserves local text');
  final conflict=(await b.sync.outbox.pending()).single;
  check(jsonDecode(conflict['conflict_json'] as String)['serverVersion']==2,'remote version preserved');
  check(await b.sync.outbox.prepare()==null,'conflict not blindly resent');
  await b.close();await b.open();
  check((await b.sync.outbox.pending()).single['conflict_json']==conflict['conflict_json'],'conflict persists');
  check(await b.sync.inbox.cursor()==2,'cursor survives restart');
  await a.edit('android second edit',2,3);await a.sync.synchronize();
  await w.sync.synchronize();await b.sync.synchronize();
  check(await w.title()=='android second edit','subsequent changes continue');
  check(await b.title()=='web edit','later pull does not overwrite conflict');
  check(server.records.length==1&&server.version==3,'no duplicate logical record');
  print('NEON_THREE_CLIENT_PERSISTENCE_QA_OK');
 }finally{for(final c in clients){await c.close();}await dir.delete(recursive:true);}
}
