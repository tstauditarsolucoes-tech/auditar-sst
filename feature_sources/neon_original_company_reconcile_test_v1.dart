import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_device_auth_v1.dart';
import 'neon_original_session_v1.dart';
import 'neon_original_company_bootstrap_v1.dart';

void check(bool valid,String message){if(!valid)throw StateError(message);}
Future<void> main()async{
 sqfliteFfiInit();
 final folder=await Directory.systemTemp.createTemp('sst-cadastro-qa-');
 const epoch='sst-homologacao-20261209',id='qa-company',central='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 DeviceProfile profile(String name,String city,{String account='qa-user',String? cnpj='11222333000181'})=>DeviceProfile(account,'QA','tecnico',[DeviceCompany(central,name,'technician',id,cnpj:cnpj,city:city,uf:'PI')],legacyUserId:'qa-original-user');
 final first=profile('Original','Teresina');
 final db=await databaseFactoryFfi.openDatabase(folder.path+Platform.pathSeparator+originalQaDatabaseName(first,epoch));
 Future<Map<String,Object?>> row()async=>(await db.query('companies',where:'id=?',whereArgs:[id])).single;
 Future<void> seed(DeviceProfile p,{bool allowed=true})=>seedOriginalQaCompanies(db,p,epoch,authorized:()=>allowed);
 try{
  await db.execute('CREATE TABLE companies(id TEXT PRIMARY KEY,name TEXT NOT NULL,cnpj TEXT,city TEXT,uf TEXT,active INTEGER DEFAULT 1)');
  await db.execute('CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT,draft TEXT)');
  await seed(first);
  await db.insert('inspections',{'id':'draft1','company_id':id,'draft':'keep'});
  await seed(profile('Alterada','Parnaíba'));
  check((await row())['name']=='Alterada'&&(await row())['city']=='Parnaíba','confirmed remote metadata applied');
  await db.update('companies',{'name':'Local'},where:'id=?',whereArgs:[id]);
  await seed(profile('Central nova','Teresina'));
  check((await row())['name']=='Local'&&(await row())['city']=='Teresina','local edit preserved; independent field reconciled');
  await seed(profile('Central nova','Teresina',cnpj:null));
  check((await row())['cnpj']=='11222333000181','absent central field does not clear local value');
  await db.update('companies',{'name':'Central nova'},where:'id=?',whereArgs:[id]);
  await seed(profile('Confirmada','Teresina'));
  check((await row())['name']=='Central nova','divergent field preserved until confirmed');
  await seed(profile('Central nova','Teresina'));
  await seed(profile('Confirmada','Teresina'));
  check((await row())['name']=='Confirmada','confirmed matching baseline advances');
  for(final p in [profile('Unauthorized','Teresina',account:'another'),DeviceProfile('qa-user','QA','admin',[],globalAdmin:true,legacyUserId:'qa-original-user')]){
    var rejected=false;
    try{await seed(p);}on StateError{rejected=true;}
    check(rejected,'foreign account or revoked scope rejected');
  }
  // Same legacy id with a new central UUID must never inherit local reports.
  final changedIdentity=DeviceProfile('qa-user','QA','tecnico',
    const [DeviceCompany('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Confirmada','technician',id)],legacyUserId:'qa-original-user');
  final elevatedMembership=DeviceProfile('qa-user','QA','tecnico',
    const [DeviceCompany(central,'Confirmada','auditar_admin',id)],legacyUserId:'qa-original-user');
  final renamedLegacy=DeviceProfile('qa-user','QA','tecnico',
    const [DeviceCompany(central,'Confirmada','technician','another-company')],legacyUserId:'qa-original-user');
  for(final invalid in [changedIdentity,elevatedMembership,renamedLegacy]){
    var rejected=false;
    try{await seed(invalid);}on StateError{rejected=true;}
    check(rejected,'identity or role mismatch rejected');
  }
  check((await db.query('neon_company_identity_binding_v1')).single['central_id']==central,'original identity preserved');
  check((await row())['name']=='Confirmada','failed reconciliation did not mutate company');
  var denied=false;try{await seed(first,allowed:false);}on StateError{denied=true;}
  check(denied,'expired session denied');
  check((await db.query('inspections')).single['draft']=='keep','draft untouched');
  print('ORIGINAL_COMPANY_RECONCILIATION_OK');
 }finally{await db.close();await folder.delete(recursive:true);}
}
