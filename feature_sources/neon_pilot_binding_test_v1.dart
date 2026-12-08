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
 final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
 for(final table in ['companies','worksites','sectors','workers','inspections','answers','non_conformities','action_plans']){
  await db.execute('CREATE TABLE $table(id TEXT PRIMARY KEY,name TEXT)');
 }
 return db;
}
Future<void> main()async{
 sqfliteFfiInit();
 var subject='qa1',denied=false,network=0;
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
   sender:(_,__,___,____)async{network++;throw StateError('unexpected network');});
  await legacy.insert('companies',{'id':company,'name':'historical'});
  await fails(()async{await attach(legacy);},'pilot_database_not_empty');
  check((await legacy.query('companies')).single['name']=='historical','legacy preserved');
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
  auth.logout();
  await auth.login('qa@example.com','password');
  await fails(()async{await reopened.recordEdit({});},'authentication_required');
  await reopened.close();
 }finally{auth.logout();await db.close();await legacy.close();}
 print('NEON_PILOT_BINDING_TEST_OK');
}
