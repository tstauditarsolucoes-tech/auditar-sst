import 'dart:convert';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_device_auth_v1.dart';
import 'neon_original_company_map_v1.dart';
import 'neon_core_sqlite_adapter_v1.dart';
import 'neon_sync_transport_v1.dart';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const old='empresa-original-42';
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() f,String code)async{
 try{await f();}on CentralSyncException catch(e){check(e.code==code,'expected '+code+', got '+e.code);return;}
 throw StateError('expected '+code);
}
Future<void> main()async{
 final profile=DeviceProfile('qa-subject','QA','tecnico',[const DeviceCompany(c,'QA','technician',old)],legacyUserId:'original-user');
 final mapping=NeonOriginalCompanyMap.fromProfile(profile,'original-user',old);
 check(mapping.matches(profile),'verified scope');
 await fails(()async{NeonOriginalCompanyMap.fromProfile(profile,'other',old);},'scope_mismatch');
 final company={'table':'companies','id':old,'companyId':old,'deleted':false,'payload':<String,dynamic>{'id':old,'name':'QA','logo_path':'private-local-file'}};
 final cloud=mapping.toCentral(company);
 check(cloud['id']==c&&cloud['companyId']==c&&cloud['payload']['id']==c&&!cloud['payload'].containsKey('logo_path'),'company conversion');
 check(company['payload'] is Map&&(company['payload'] as Map)['logo_path']=='private-local-file','original unmodified');
 final row={'table':'inspections','id':'original-inspection','companyId':old,'deleted':false,'payload':<String,dynamic>{'id':'original-inspection','company_id':old,'area':'QA','checklist_type':'QA','date':'2026-12-08','status':'Rascunho','technician_signature_path':'private-local-file'}};
 final remote=mapping.toCentral(row);
 check(remote['id']=='original-inspection'&&remote['payload']['company_id']==c&&!remote['payload'].containsKey('technician_signature_path'),'preserve business ID, strip private path');
 await fails(()async{mapping.toCentral({...row,'companyId':'other'});},'unsupported_original_record');
 await fails(()async{mapping.toCentral({...row,'payload':{...row['payload'] as Map<String,dynamic>,'company_id':'other'}});},'scope_mismatch');
 sqfliteFfiInit();
 final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
 try{
  await db.execute('CREATE TABLE companies(id TEXT PRIMARY KEY,name TEXT NOT NULL,logo_path TEXT)');
  await db.execute('CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,area TEXT NOT NULL,checklist_type TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL,technician_signature_path TEXT)');
  await db.insert('companies',{'id':old,'name':'Original','logo_path':'keep-logo'});
  final adapter=NeonCoreSqliteAdapter(c,originalCompanyId:old);
  await db.transaction((tx)=>adapter.write(tx,mapping.toOriginal(cloud)));
  await db.transaction((tx)=>adapter.write(tx,mapping.toOriginal(remote)));
  await db.update('inspections',{'technician_signature_path':'keep-signature'});
  final changed={...remote,'payload':{...remote['payload'] as Map<String,dynamic>,'status':'Finalizada'}};
  await db.transaction((tx)=>adapter.write(tx,mapping.toOriginal(changed)));
  final companies=await db.query('companies'),inspections=await db.query('inspections');
  check(companies.length==1&&companies.single['id']==old&&companies.single['logo_path']=='keep-logo','no duplicate company');
  check(inspections.length==1&&inspections.single['company_id']==old&&inspections.single['status']=='Finalizada'&&inspections.single['technician_signature_path']=='keep-signature','preserve original inspection and signature');
  await db.execute('CREATE TABLE sst_records(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,sector_id TEXT,type TEXT,title TEXT,date TEXT,status TEXT,priority TEXT,payload TEXT)');
  final ronda={'table':'sst_records','id':'round-record','companyId':old,'deleted':false,
   'payload':<String,dynamic>{'id':'round-record','company_id':old,'type':'OBSERVACAO_SEGURANCA','title':'QA Ronda','date':'2026-12-08','status':'Aberta','priority':'Média','payload':jsonEncode({'roundType':'RONDA_EXPRESSA','roundId':'original-round','photoPath':'local1.jpg','photoPath2':'local2.jpg','description':'QA'})}};
  final rondaCloud=mapping.toCentral(ronda);
  final data=jsonDecode(rondaCloud['payload']['payload'] as String) as Map;
  check(!data.containsKey('photoPath')&&!data.containsKey('photoPath2')&&data['roundId']=='original-round','Ronda photo paths stripped');
  await db.insert('sst_records',Map<String,Object?>.from(ronda['payload'] as Map));
  final rondaAdapter=NeonCoreSqliteAdapter(c,originalCompanyId:old,allowRonda:true);
  await db.transaction((tx)=>rondaAdapter.write(tx,mapping.toOriginal(rondaCloud)));
  final saved=jsonDecode((await db.query('sst_records')).single['payload'] as String) as Map;
  check(saved['photoPath']=='local1.jpg'&&saved['photoPath2']=='local2.jpg','both Ronda photos preserved');
  await fails(()=>db.transaction((tx)=>adapter.write(tx,mapping.toOriginal(rondaCloud))),'unsupported_table');
  await fails(()async{mapping.toCentral({...ronda,'payload':{...ronda['payload'] as Map<String,dynamic>,'payload':jsonEncode({'roundType':'RONDA_EXPRESSA','extra':{'token':'x'}})}});},'private_file_requires_upload');
  print('ORIGINAL_COMPANY_MAP_QA_OK');
 }finally{await db.close();}
}
