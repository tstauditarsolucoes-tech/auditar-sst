// Original app QA only: establish the company selector from the authenticated
// central profile, without guessing company identities or importing history.
import 'dart:convert';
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
        company.role!=(profile.globalAdmin?'auditar_admin':'technician')||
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
    final existing=await tx.query('companies',columns:['id','name','cnpj','city','uf']);
    if(existing.any((row)=>!companies.containsKey(row['id']))){
      throw StateError('O banco de homologação contém vínculo não autorizado.');
    }
    // Baseline is private to the account/epoch database. A locally modified
    // field is preserved unless it equals the last confirmed central value.
    // No report, draft, queue or company identity is removed by reconciliation.
    await tx.execute('CREATE TABLE IF NOT EXISTS neon_company_profile_baseline_v1 (company_id TEXT PRIMARY KEY, snapshot TEXT NOT NULL)');
    // A legacy identifier must never be silently reassigned to another
    // central company, even when its display name or CNPJ is identical.
    await tx.execute('CREATE TABLE IF NOT EXISTS neon_company_identity_binding_v1 (company_id TEXT PRIMARY KEY, central_id TEXT NOT NULL UNIQUE)');
    final bindings=await tx.query('neon_company_identity_binding_v1');
    final bound={for(final row in bindings)row['company_id']:row['central_id']};
    for(final entry in companies.entries){
      final previous=bound[entry.key];
      if(previous!=null&&previous!=entry.value.id.toLowerCase()){
        throw StateError('Identidade central da empresa alterada.');
      }
      if(bound.entries.any((b)=>b.key!=entry.key&&b.value==entry.value.id.toLowerCase())){
        throw StateError('Identidade central da empresa duplicada.');
      }
    }
    final present={for(final row in existing)row['id']:row};
    for(final entry in companies.entries){
      verify();
      final central=<String,Object?>{'name':entry.value.name,'cnpj':entry.value.cnpj,
        'city':entry.value.city,'uf':entry.value.uf};
      if(!bound.containsKey(entry.key)){
        await tx.insert('neon_company_identity_binding_v1',{'company_id':entry.key,'central_id':entry.value.id.toLowerCase()});
      }
      final local=present[entry.key];
      final next=<String,Object?>{};
      if(local==null){
        await tx.insert('companies',{'id':entry.key,'name':entry.value.name,
          if(entry.value.cnpj!=null)'cnpj':entry.value.cnpj,
          if(entry.value.city!=null)'city':entry.value.city,if(entry.value.uf!=null)'uf':entry.value.uf});
        final inserted=(await tx.query('companies',columns:['name','cnpj','city','uf'],where:'id=?',whereArgs:[entry.key])).single;
        for(final key in central.keys){if(inserted[key]==central[key])next[key]=central[key];}
      }else{
        final baselines=await tx.query('neon_company_profile_baseline_v1',columns:['snapshot'],where:'company_id=?',whereArgs:[entry.key]);
        final previous=baselines.isEmpty?<String,dynamic>{}:Map<String,dynamic>.from(jsonDecode(baselines.single['snapshot'] as String) as Map);
        if(previous.keys.any((key)=>!central.containsKey(key))||previous.values.any((value)=>value!=null&&value is! String)){
          throw StateError('Referência cadastral inválida.');
        }
        final updates=<String,Object?>{};
        for(final key in central.keys){
          final value=central[key],current=local[key];
          if(current==value){next[key]=value;}
          else if(previous.containsKey(key)&&current==previous[key]&&value!=null){
            // Do not clear a local optional value based on an absent server field.
            updates[key]=value;next[key]=value;
          }else if(previous.containsKey(key)){next[key]=previous[key];}
        }
        if(updates.isNotEmpty){
          final count=await tx.update('companies',updates,where:'id=?',whereArgs:[entry.key]);
          if(count!=1)throw StateError('Cadastro local alterado.');
        }
      }
      await tx.insert('neon_company_profile_baseline_v1',{'company_id':entry.key,'snapshot':jsonEncode(next)},conflictAlgorithm:ConflictAlgorithm.replace);
    }
    verify();
  });
}
