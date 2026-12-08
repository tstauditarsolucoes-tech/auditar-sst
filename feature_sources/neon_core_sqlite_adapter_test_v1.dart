import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_core_sqlite_adapter_v1.dart';
import 'neon_sync_transport_v1.dart';

const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() run,String code)async{
 try{await run();}on CentralSyncException catch(e){check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected $code');
}
Map<String,dynamic> record(String table,String id,Map<String,dynamic> p)=> {
 'table':table,'id':id,'companyId':c,'deleted':false,'payload':p
};
Future<void> main()async{
 sqfliteFfiInit();
 final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
 try{
  // Columns and required fields from the verified original database.dart.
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
  final adapter=NeonCoreSqliteAdapter(c);
  Future<void> write(String t,String id,Map<String,dynamic> p)=>db.transaction((tx)=>adapter.write(tx,record(t,id,p)));
  await write('companies',c,{'name':'QA'});
  await db.insert('companies',{'id':other,'name':'other'});
  await db.insert('sectors',{'id':'foreign','company_id':other,'name':'foreign'});
  await write('sectors','sector',{'company_id':c,'name':'QA'});
  await write('worksites','site',{'company_id':c,'name':'QA','type':'obra'});
  await write('workers','w',{'company_id':c,'sector_id':'sector','name':'QA'});
  await fails(()=>write('workers','bad',{'company_id':c,'sector_id':'foreign','name':'QA'}),'scope_mismatch');
  final inspection={'company_id':c,'sector_id':'sector','worksite_id':'site','area':'QA','checklist_type':'QA','date':'2026-12-07','status':'Rascunho'};
  await write('inspections','i',inspection);
  await db.update('inspections',{'technician_signature_path':'local-only'},where:'id=?',whereArgs:['i']);
  await write('inspections','i',{'status':'Concluída'});
  check((await db.query('inspections')).single['technician_signature_path']=='local-only','preserve signature');
  await fails(()=>write('inspections','i',{'technician_signature_path':'not allowed'}),'private_file_requires_upload');
  await fails(()=>write('inspections','i',{'unknown_column':'bad'}),'schema_mismatch');
  await fails(()=>write('inspections','i',{'company_id':other}),'scope_mismatch');
  await write('answers','a',{'inspection_id':'i','question_id':'q','status':'Não Conforme'});
  await write('non_conformities','nc',{'inspection_id':'i','answer_id':'a','code':'QA','description':'QA','created_at':'2026-12-07'});
  await write('action_plans','ap',{'inspection_id':'i','answer_id':'a','nc_id':'nc','non_conformity':'QA','corrective_action':'QA','priority':'Média','status':'Pendente'});
  await fails(()=>write('answers','bad',{'inspection_id':'missing','question_id':'q','status':'QA'}),'missing_parent');
  await db.insert('inspections',{'id':'foreign-i','company_id':other,'area':'QA','checklist_type':'QA','date':'QA','status':'QA'});
  await fails(()=>write('answers','bad',{'inspection_id':'foreign-i','question_id':'q','status':'QA'}),'scope_mismatch');
  await fails(()=>db.transaction((tx)=>adapter.write(tx,{...record('inspections','i',{}),'deleted':true})),'delete_requires_review');
  check((await db.query('action_plans')).length==1&&(await db.query('answers')).length==1,'dependent tables');
  print('NEON_CORE_SQLITE_ADAPTER_TEST_OK');
 }finally{await db.close();}
}
