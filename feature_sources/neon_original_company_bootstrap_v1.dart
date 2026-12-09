// Original app QA only: establish the company selector from the authenticated
// central profile, without guessing company identities or importing history.
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_device_auth_v1.dart';
import 'neon_original_session_v1.dart';

Future<void> seedOriginalQaCompanies(Database db,DeviceProfile profile,
    String epoch,{required bool Function() authorized}) async {
  void verify(){
    if(!authorized()||!const ['admin','tecnico'].contains(profile.role)||
        !originalQaDatabaseAllowed(db.path,profile,epoch,'per-user-v1','windows')){
      throw StateError('Banco de empresas de homologação não autorizado.');
    }
  }
  verify();
  final companies=<String,DeviceCompany>{};
  final centralIds=<String>{};
  for(final company in profile.companies){
    final id=company.legacyId;
    if(id==null||id.trim().isEmpty||id.length>200||
        company.name.trim().isEmpty||
        !const ['technician','auditar_admin'].contains(company.role)||
        !RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(company.id)||
        !centralIds.add(company.id.toLowerCase())||companies.containsKey(id)){
      throw StateError('Vínculo de empresa inválido.');
    }
    companies[id]=company;
  }
  if(companies.isEmpty&&!profile.globalAdmin)throw StateError('Nenhuma empresa autorizada.');
  await db.transaction((tx)async{
    verify();
    final info=await tx.rawQuery('PRAGMA table_info(companies)');
    if(!info.any((r)=>r['name']=='id'&&r['pk']==1)||
        !info.any((r)=>r['name']=='name')||
        !info.any((r)=>r['name']=='cnpj')||
        !info.any((r)=>r['name']=='city')||!info.any((r)=>r['name']=='uf')){
      throw StateError('Cadastro original de empresas incompatível.');
    }
    final existing=await tx.query('companies',columns:['id','name']);
    if(existing.any((row)=>!companies.containsKey(row['id']))){
      throw StateError('O banco de homologação contém vínculo não autorizado.');
    }
    final present=existing.map((row)=>row['id']).toSet();
    for(final entry in companies.entries){
      verify();
      if(present.contains(entry.key))continue;
      // Keep schema defaults. No remote write or synthetic server version.
      await tx.insert('companies',{'id':entry.key,'name':entry.value.name,
        if(entry.value.cnpj!=null)'cnpj':entry.value.cnpj,
        if(entry.value.city!=null)'city':entry.value.city,if(entry.value.uf!=null)'uf':entry.value.uf});
    }
    verify();
  });
}
