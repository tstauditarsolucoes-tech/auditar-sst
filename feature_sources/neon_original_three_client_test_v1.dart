// Three original-schema SQLite fixtures; synthetic server and no actual credentials.
import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_original_save_bridge_v1.dart';
import 'neon_original_company_map_v1.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'dart:convert';
import 'neon_three_client_sync_test_v1.dart' as qa;

const old='original-company';
class OriginalClient {
 final String path,platform;
 final qa.Server server;
 late Database db;
 late NeonOriginalSaveBridge bridge;
 late NeonOutbox out;
 late NeonSyncTransport transport;
 bool opened=false;
 OriginalClient(this.path,this.platform,this.server);
 Future<void> open()async{
  db=await databaseFactoryFfi.openDatabase(path);opened=true;
  for(final ddl in [
   'CREATE TABLE companies(id TEXT PRIMARY KEY,name TEXT NOT NULL,logo_path TEXT)',
   'CREATE TABLE worksites(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL,type TEXT NOT NULL)',
   'CREATE TABLE sectors(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL)',
   'CREATE TABLE workers(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL,aso_path TEXT)',
   'CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,area TEXT NOT NULL,checklist_type TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL,technician_signature_path TEXT)',
   'CREATE TABLE answers(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,question_id TEXT NOT NULL,status TEXT NOT NULL)',
   'CREATE TABLE non_conformities(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,code TEXT NOT NULL,description TEXT NOT NULL,created_at TEXT NOT NULL)',
   'CREATE TABLE action_plans(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,non_conformity TEXT NOT NULL,corrective_action TEXT NOT NULL,priority TEXT NOT NULL,status TEXT NOT NULL)',
   'CREATE TABLE sst_records(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,type TEXT NOT NULL,title TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL,priority TEXT NOT NULL,payload TEXT NOT NULL)',
   'CREATE TABLE device_sync_changes(id TEXT PRIMARY KEY)'
  ]){await db.execute(ddl.replaceFirst('CREATE TABLE ','CREATE TABLE IF NOT EXISTS '));}

  if((await db.query('companies')).isEmpty){
   await db.insert('companies',{'id':old,'name':'Original QA'});
   await db.insert('device_sync_changes',{'id':'old-queue'});
  }
  final profile=DeviceProfile('qa','QA','tecnico',
   [const DeviceCompany(qa.company,'Original QA','technician',old)],legacyUserId:'old-user');
  final mapping=NeonOriginalCompanyMap.fromProfile(profile,'old-user',old);
  out=NeonOutbox(db,account:'qa',companyId:qa.company,epoch:qa.epoch,
   deviceId:'original-$platform',platform:platform,newOperationId:qa.op);
  bridge=NeonOriginalSaveBridge(mapping:mapping,outbox:out,authorized:()=>opened,isolatedQaCopy:true);
  transport=NeonSyncTransport(origin:Uri.parse('https://central.example'),expectedAccount:'qa',
   expectedCompany:qa.company,expectedEpoch:qa.epoch,
   token:()async=>'qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'qa'}))).replaceAll('=','')}.token',
   sender:server.send);
  await bridge.initialize();
 }
 Future<void> close()async{if(!opened)return;bridge.close();await db.close();opened=false;}
 Future<void> cycle()async{await bridge.synchronizeOnce(transport,receive:true);}
 Future<void> create()async{
  await bridge.save(table:'inspections',id:'qa-inspection',write:(tx)async{
   await tx.insert('inspections',{'id':'qa-inspection','company_id':old,'area':'QA',
    'checklist_type':'QA','date':'2026-12-09','status':'Rascunho'});
  });
  await bridge.save(table:'answers',id:'qa-answer',write:(tx)async{
   await tx.insert('answers',{'id':'qa-answer','inspection_id':'qa-inspection',
    'question_id':'qa-question','status':'Não conforme'});
  });
  await bridge.save(table:'non_conformities',id:'qa-finding',write:(tx)async{
   await tx.insert('non_conformities',{'id':'qa-finding','inspection_id':'qa-inspection',
    'answer_id':'qa-answer','code':'QA-1','description':'Synthetic finding','created_at':'2026-12-09'});
  });
  await bridge.save(table:'action_plans',id:'qa-action',write:(tx)async{
   await tx.insert('action_plans',{'id':'qa-action','inspection_id':'qa-inspection',
    'answer_id':'qa-answer','non_conformity':'Synthetic finding',
    'corrective_action':'Synthetic action','priority':'Alta','status':'Pendente'});
  });
 }
 Future<void> edit(String status)=>bridge.save(table:'action_plans',id:'qa-action',write:(tx)async{
  await tx.update('action_plans',{'status':status},where:'id=?',whereArgs:['qa-action']);
 });
 Future<String> status()async=>(await db.query('action_plans')).single['status'] as String;
 Future<void> checkTree()async{
  qa.check((await db.query('inspections')).single['company_id']==old,'original company mapping');
  qa.check((await db.query('answers')).single['inspection_id']=='qa-inspection','answer linked');
  qa.check((await db.query('non_conformities')).single['answer_id']=='qa-answer','finding linked');
  qa.check((await db.query('action_plans')).single['inspection_id']=='qa-inspection','action linked');
  qa.check((await db.query('device_sync_changes')).single['id']=='old-queue','legacy queue untouched');
 }
}
Future<void> failure(Future<void> Function() run,String code)async{
 try{await run();}on CentralSyncException catch(e){qa.check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected $code');
}
Future<void> main()async{
 sqfliteFfiInit();
 final dir=await Directory.systemTemp.createTemp('sst-original-three-');
 final server=qa.Server();
 final clients=['android','windows','web'].map((p)=>OriginalClient(
  '${dir.path}${Platform.pathSeparator}$p.sqlite',p,server)).toList();
 final a=clients[0],w=clients[1],b=clients[2];
 try{
  for(final c in clients){await c.open();}
  server.online=false;
  await a.create();await a.checkTree();
  await failure(a.cycle,'central_not_ready');
  final frozen=(await a.out.prepare())!.body;
  await a.close();await a.open();await a.checkTree();
  qa.check((await a.out.prepare())!.body==frozen,'original aggregate queue durable');
  server.online=true;server.loseReply=true;
  await failure(a.cycle,'connection_unavailable');
  qa.check(server.records.length==4&&server.version==4,'one accepted aggregate');
  await a.close();await a.open();await a.cycle();
  qa.check(server.receipts.length==1&&server.version==4,'no duplicate aggregate after restart');
  await w.cycle();await b.cycle();
  for(final c in clients){await c.checkTree();qa.check(await c.status()=='Pendente','same action state');}
  server.online=false;
  await w.edit('Em andamento');await b.edit('Concluído');
  await failure(w.cycle,'central_not_ready');await failure(b.cycle,'central_not_ready');
  server.online=true;
  await w.cycle();await b.cycle();await a.cycle();
  qa.check(await a.status()=='Em andamento'&&await b.status()=='Concluído','local conflict protected');
  final row=(await b.bridge.listConflicts()).single;
  await b.close();await b.open();
  await b.bridge.resolveTextConflict(table:'action_plans',id:'qa-action',
   expectedLocal:row['change_json'] as String,expectedRemote:row['conflict_json'] as String,
   keepLocal:true);
  await b.cycle();await w.cycle();await a.cycle();
  for(final c in clients){
   await c.checkTree();
   qa.check(await c.status()=='Concluído','explicitly resolved action converges');
   qa.check((await c.out.pending()).isEmpty,'no pending duplicate');
  }
  qa.check(server.records.length==4&&server.version==6,'four original records and two updates');
  qa.check((await b.db.query('neon_conflict_decisions_v1')).length==1,'private decision logged');
  print('NEON_ORIGINAL_THREE_CLIENT_QA_OK');
 }finally{for(final c in clients){await c.close();}await dir.delete(recursive:true);}
}
