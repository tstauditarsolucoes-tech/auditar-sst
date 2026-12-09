import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' as sqlite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../lib/database.dart';
import '../lib/neon_pilot/neon_core_sqlite_adapter_v1.dart';
import '../lib/neon_pilot/neon_device_auth_v1.dart';
import '../lib/neon_pilot/neon_original_company_bootstrap_v1.dart';
import '../lib/neon_pilot/neon_original_session_v1.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('actual original schema opens separate bootstrap and accepts authorized company',() async{
    sqfliteFfiInit();
    sqlite.databaseFactory=databaseFactoryFfi;
    final folder=await Directory.systemTemp.createTemp('auditar-original-qa-');
    await databaseFactoryFfi.setDatabasesPath(folder.path);
    Database? copy;
    try{
      expect(neonOriginalQa,isTrue);
      final db=await AppDatabase.instance.database;
      final original=db.path;
      final expected=folder.path+Platform.pathSeparator+'sst-neon-qa-v1-bootstrap.db';
      expect(File(original).absolute.path,File(expected).absolute.path);
      const central='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      const legacy='qa-original-company';
      final profile=DeviceProfile('qa-original-account','QA','tecnico',
        const [DeviceCompany(central,'QA Empresa', 'technician',legacy,cnpj:'11222333000181',city:'Parnaíba',uf:'PI')],legacyUserId:'qa-original-user');
      const epoch='sst-homologacao-20261208-v1';
      final candidate=folder.path+Platform.pathSeparator+originalQaDatabaseName(profile,epoch);
      await AppDatabase.instance.closeForFileOperation();
      await File(original).copy(candidate);
      final isolated=await databaseFactoryFfi.openDatabase(candidate);
      copy=isolated;
      await seedOriginalQaCompanies(isolated,profile,epoch,authorized:()=>true);
      final rows=await isolated.query('companies',where:'id=?',whereArgs:[legacy]);
      expect(rows.single['name'],'QA Empresa');
      expect(rows.single['cnpj'],'11222333000181');
      expect(rows.single['city'],'Parnaíba');
      expect(rows.single['uf'],'PI');
      // Never overwrite locally edited fields when re-opening the authorized selector.
      await isolated.update('companies',{'name':'QA Empresa local'},where:'id=?',whereArgs:[legacy]);
      await seedOriginalQaCompanies(isolated,profile,epoch,authorized:()=>true);
      expect((await isolated.query('companies',where:'id=?',whereArgs:[legacy])).single['name'],'QA Empresa local');
      final adapter=NeonCoreSqliteAdapter(central,originalCompanyId:legacy);
      await isolated.transaction(adapter.validateSchema);
      expect(await File(folder.path+Platform.pathSeparator+'auditar_sst.db').exists(),isFalse);
    }finally{
      await AppDatabase.instance.closeForFileOperation();
      await copy?.close();
      await folder.delete(recursive:true);
    }
  },skip:!neonOriginalQa);
}
