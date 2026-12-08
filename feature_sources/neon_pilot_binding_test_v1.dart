import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_pilot_binding_v1.dart';

const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const epoch='sst-homologacao-20261207';
int serial=0;
String op()=> '00000000-0000-4000-8000-${(++serial).toString().padLeft(12,'0')}';
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() run,String code)async{
 try{await run();}on CentralSyncException catch(e){check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected $code');
}
Future<Database> makeDb()async{
 final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,options:OpenDatabaseOptions(singleInstance:false));
 for(final sql in [
   'CREATE TABLE companies(id TEXT PRIMARY KEY,name TEXT NOT NULL,logo_path TEXT)',
   'CREATE TABLE worksites(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL,type TEXT NOT NULL)',
   'CREATE TABLE sectors(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL)',
   'CREATE TABLE workers(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,sector_id TEXT,name TEXT NOT NULL,aso_path TEXT)',
   'CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,worksite_id TEXT,sector_id TEXT,area TEXT NOT NULL,checklist_type TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL,technician_signature_path TEXT,responsible_signature_path TEXT)',
   'CREATE TABLE answers(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,question_id TEXT NOT NULL,status TEXT NOT NULL)',
   'CREATE TABLE non_conformities(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,code TEXT NOT NULL,description TEXT NOT NULL,created_at TEXT NOT NULL)',
   'CREATE TABLE action_plans(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,nc_id TEXT,non_conformity TEXT NOT NULL,corrective_action TEXT NOT NULL,priority TEXT NOT NULL,status TEXT NOT NULL)'
  ]){await db.execute(sql);}
 return db;
}
Future<void> main()async{
 sqfliteFfiInit();
 var subject='qa1',denied=false,network=0;
 var serverVersion=0;
 final remote=<Map<String,dynamic>>[];
 final auth=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
 sender:(method,uri,bearer,body)async{
  if(denied)return const CentralResponse(403,'');
  final token='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':subject,'exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')}.qa';
  return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,
   'profile':{'ok':true,'account':subject,'name':'QA','role':'tecnico','requiresCompanyAssignment':false,
    'companies':[{'id':company,'name':'QA','role':'technician'}]}}));
 });
 await auth.login('qa@example.com','password');
 final db=await makeDb(),legacy=await makeDb();
 try{
  Future<NeonPilotBinding> attach(Database d)=>NeonPilotBinding.attach(db:d,auth:auth,
   companyId:company,deviceId:'qa-device',platform:'windows',newOperationId:op,
   sender:(method,uri,bearer,body)async{
    network++;
    Map<String,dynamic> response;
    if(uri.path.endsWith('/capabilities')){
     response={'ok':true,'protocol':'sst-sync-v1','epoch':epoch};
    }else if(uri.path.endsWith('/push')){
     final changes=(jsonDecode(body!)['changes'] as List).cast<Map<String,dynamic>>();
     final accepted=<Map<String,dynamic>>[];
     for(final row in changes){
      final version=++serverVersion;
      accepted.add({'table':row['table'],'id':row['id'],'localVersion':row['localVersion'],'serverVersion':version});
      remote.add({'table':row['table'],'id':row['id'],'companyId':company,'deleted':false,
       'serverVersion':version,'payload':row['payload']});
     }
     response={'ok':true,'processed':changes.length,'accepted':changes.length,'version':serverVersion,
       'acceptedChanges':accepted,'conflicts':[]};
    }else if(uri.path.endsWith('/pull')){
     final since=int.parse(uri.queryParameters['sinceVersion']!);
     response={'ok':true,'version':serverVersion,'nextSinceVersion':serverVersion,'hasMore':false,
      'changes':remote.where((row)=>(row['serverVersion'] as int)>since).toList()};
    }else{throw StateError('unexpected route');}
    return CentralResponse(200,jsonEncode(response));
   });
  await legacy.insert('companies',{'id':company,'name':'historical'});
  await fails(()async{await attach(legacy);},'pilot_database_not_empty');
  check((await legacy.query('companies')).single['name']=='historical','legacy preserved');
  final malformed=await makeDb();
  try{
   await malformed.execute('DROP TABLE answers');
   await malformed.execute('CREATE TABLE answers(id TEXT PRIMARY KEY,name TEXT)');
   await fails(()async{await attach(malformed);},'schema_mismatch');
  }finally{await malformed.close();}
  final binding=await attach(db);
  await fails(()async{await attach(db);},'pilot_already_attached');
  await binding.recordEdit({'table':'companies','id':company,'companyId':company,'deleted':false,
    'localVersion':1,'baseServerVersion':0,'payload':{'name':'New QA'}});
  check((await db.query('companies')).single['name']=='New QA','new edit');
  check((await db.query('neon_pending_v1')).length==1,'atomic queue');
  denied=true;
  await fails(()async{await binding.synchronize();},'forbidden');
  check(network==0,'revoked membership blocked before network sync');
  await fails(()async{await binding.recordEdit({});},'session_closed');
  denied=false;
  subject='qa2';await auth.login('qa@example.com','password');
  await fails(()async{await attach(db);},'scope_mismatch');
  subject='qa1';await auth.login('qa@example.com','password');
  final reopened=await attach(db);
  check((await db.query('neon_pending_v1')).length==1,'reopen preserves pending');
  final first=await reopened.synchronize();
  check(first['sentBatches']==1&&first['cursor']==1,'company roundtrip');
  check((await db.query('neon_pending_v1')).isEmpty,'confirmed queue removed');
  await reopened.recordEdit({'table':'inspections','id':'qa-inspection','companyId':company,
   'deleted':false,'localVersion':1,'baseServerVersion':0,'payload':{
    'company_id':company,'area':'QA','checklist_type':'QA','date':'2026-12-07','status':'Rascunho'}});
  final second=await reopened.synchronize();
  check(second['cursor']==2&&(await db.query('inspections')).length==1,'inspection roundtrip');
  remote.add({'table':'answers','id':'remote-answer','companyId':company,'deleted':false,
   'serverVersion':++serverVersion,'payload':{'inspection_id':'qa-inspection','question_id':'q1','status':'Conforme'}});
  final third=await reopened.synchronize();
  check(third['cursor']==3&&(await db.query('answers')).single['id']=='remote-answer','remote child applied');
  auth.logout();
  await auth.login('qa@example.com','password');
  await fails(()async{await reopened.recordEdit({});},'authentication_required');
  await reopened.close();
 }finally{auth.logout();await db.close();await legacy.close();}
 print('NEON_PILOT_BINDING_TEST_OK');
}
