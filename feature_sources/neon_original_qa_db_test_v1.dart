import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../lib/neon_pilot/neon_original_company_bootstrap_v1.dart';
import '../lib/neon_pilot/neon_device_auth_v1.dart';
import '../lib/neon_pilot/neon_original_session_v1.dart';

DeviceProfile profile(String account,String? user)=>DeviceProfile(
  account,'QA','tecnico',const [],legacyUserId:user);

void main(){
  const epoch='sst-homologacao-20261208-v1';
  final a=profile('test-account-a','user-A');
  final b=profile('test-account-b','user-A');
  final c=profile('test-account-a','user-a');
  test('QA database names stable and separate for account, user and epoch',(){
    final n=originalQaDatabaseName(a,epoch);
    expect(n, matches(RegExp(r'^sst-neon-qa-v1-user-[0-9a-f]{64}\.db$')));
    expect(originalQaDatabaseName(a,epoch),n);
    expect(originalQaDatabaseName(b,epoch),isNot(n));
    expect(originalQaDatabaseName(c,epoch),isNot(n));
    expect(originalQaDatabaseName(a,'another-epoch'),isNot(n));
    expect(()=>originalQaDatabaseName(profile('a',null),epoch),throwsStateError);
  });
  test('save gate permits only exact database for verified profile',(){
    final n=originalQaDatabaseName(a,epoch);
    for(final platform in ['android','windows','web']){
      expect(originalQaDatabaseAllowed('/lab/$n',a,epoch,'per-user-v1',platform),isTrue);
      expect(originalQaDatabaseAllowed('C:\\lab\\$n',a,epoch,'per-user-v1',platform),isTrue);
      expect(originalQaDatabaseAllowed(n,a,epoch,n,platform),isTrue);
      for(final bad in ['auditar_sst.db','auditar_sst_user-A.db','sst-neon-qa-v1-bootstrap.db',originalQaDatabaseName(b,epoch),n.toUpperCase()]){
        expect(originalQaDatabaseAllowed(bad,a,epoch,'per-user-v1',platform),isFalse);
      }
      expect(originalQaDatabaseAllowed(n,a,epoch,'',platform),isFalse);
      expect(originalQaDatabaseAllowed(n,a,epoch,'wrong',platform),isFalse);
    }
    expect(originalQaDatabaseAllowed(n,a,epoch,'per-user-v1','unknown'),isFalse);
  });

  test('original QA company selector uses authenticated profile only',() async{
    sqfliteFfiInit();
    final folder=await Directory.systemTemp.createTemp('auditar-qa-');
    const company=DeviceCompany('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Empresa QA','technician','original-company',
      cnpj:'11222333000181',city:'Parnaíba',uf:'PI');
    final p=DeviceProfile('qa-account','QA','tecnico',[company],legacyUserId:'qa-user');
    final name=originalQaDatabaseName(p,epoch);
    final db=await databaseFactoryFfi.openDatabase(folder.path+Platform.pathSeparator+name);
    try{
      await db.execute('CREATE TABLE companies(id TEXT PRIMARY KEY,name TEXT NOT NULL,cnpj TEXT,notes TEXT DEFAULT "")');
      // Incomplete schema must fail closed without inserting any company.
      await expectLater(seedOriginalQaCompanies(db,p,epoch,authorized:()=>true),throwsStateError);
      expect(await db.query('companies'),isEmpty);
      await db.execute('ALTER TABLE companies ADD COLUMN city TEXT');
      await expectLater(seedOriginalQaCompanies(db,p,epoch,authorized:()=>true),throwsStateError);
      expect(await db.query('companies'),isEmpty);
      await db.execute('ALTER TABLE companies ADD COLUMN uf TEXT');
      // The complete fixture must match the required original schema columns.
      await seedOriginalQaCompanies(db,p,epoch,authorized:()=>true);
      final first=await db.query('companies');
      expect(first.single['id'],'original-company');
      expect(first.single['name'],'Empresa QA');
      expect(first.single['cnpj'],'11222333000181');
      expect(first.single['city'],'Parnaíba');
      expect(first.single['uf'],'PI');
      await db.update('companies',{'notes':'preserved'});
      await seedOriginalQaCompanies(db,p,epoch,authorized:()=>true);
      expect((await db.query('companies')).single['notes'],'preserved');
      await expectLater(seedOriginalQaCompanies(db,p,epoch,authorized:()=>false),throwsStateError);
      await expectLater(seedOriginalQaCompanies(db,a,epoch,authorized:()=>true),throwsStateError);
      await db.insert('companies',{'id':'foreign','name':'Foreign'});
      await expectLater(seedOriginalQaCompanies(db,p,epoch,authorized:()=>true),throwsStateError);
      expect((await db.query('companies')).length,2);
    }finally{
      await db.close();
      await folder.delete(recursive:true);
    }
  });
}
