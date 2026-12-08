import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_publication_v1.dart';

const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',op='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',epoch='sst-homologacao-20261207';
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() f,String code)async{
 try{await f();}on CentralSyncException catch(e){check(e.code==code,e.code);return;}
 throw StateError('expected '+code);
}
Future<void> main()async{
 sqfliteFfiInit();
 final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,options:OpenDatabaseOptions(singleInstance:false));
 try{
  for(final s in ['CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT)','CREATE TABLE non_conformities(id TEXT PRIMARY KEY,inspection_id TEXT)','CREATE TABLE answers(id TEXT PRIMARY KEY,inspection_id TEXT)','CREATE TABLE action_plans(id TEXT PRIMARY KEY,inspection_id TEXT)']){await db.execute(s);}
  await db.insert('inspections',{'id':'qa','company_id':c});
  await db.insert('non_conformities',{'id':'nc','inspection_id':'qa'});
  final out=NeonOutbox(db,account:'qa',companyId:c,epoch:epoch,deviceId:'qa',platform:'windows',newOperationId:()=>op);
  await out.initialize();
  final bodies=<String>[];
  final token=['e30',base64Url.encode(utf8.encode('{"sub":"qa"}')).replaceAll('=',''),'sig'].join('.');
  final transport=NeonSyncTransport(origin:Uri.parse('https://qa.example'),expectedAccount:'qa',expectedEpoch:epoch,expectedCompany:c,token:()async=>token,sender:(method,uri,t,body)async{
   if(uri.path.endsWith('capabilities'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch}));
   bodies.add(body!);
   if(bodies.length==1)throw StateError('connection lost');
   return CentralResponse(200,jsonEncode({'ok':true,'status':'published','inspectionId':op,'findings':1}));
  });
  final p=NeonPublication(outbox:out,transport:transport);await p.initialize();
  final title={'title':'QA','inspectedAt':'2026-12-07T12:00:00Z'};
  final findings=[{'recordId':'nc','title':'QA','description':'QA','priority':'high'}];
  await fails(()=>p.prepare(inspectionId:'qa',inspection:title,findings:[]),'publication_incomplete_findings');
  await fails(()=>p.prepare(inspectionId:'qa',inspection:title,findings:findings),'publication_pending_sync');
  for(final row in [{'table_name':'inspections','record_id':'qa','server_version':1},{'table_name':'non_conformities','record_id':'nc','server_version':2}]){
   await db.insert('neon_known_v1',{'scope':out.scope,...row});
  }
  await p.prepare(inspectionId:'qa',inspection:title,findings:findings);
  await fails(()=>p.prepare(inspectionId:'qa',inspection:title,findings:findings),'publication_already_prepared');
  await fails(()async{await p.send('qa');},'connection_unavailable');
  final reopened=NeonPublication(outbox:out,transport:transport);
  final r=await reopened.send('qa');
  check(r['status']=='published','receipt');
  check(bodies.length==2&&bodies[0]==bodies[1],'exact retry');
  check(jsonDecode(bodies[0])['serverVersion']==1,'confirmed version');
  await reopened.send('qa');check(bodies.length==2,'no duplicate send');
 }finally{await db.close();}
 print('NEON_PUBLICATION_TEST_OK');
}
