// Auditar SST: candidate adapter based on the verified original SQLite DDL.
// Use only in a private, empty, new-epoch database. The assembled Android
// and Windows schema and actual screens still require integration tests.
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_original_ronda_codec_v1.dart';

const _direct=<String>{'worksites','sectors','workers','inspections'};
const _children=<String>{'answers','non_conformities','action_plans'};
const _localOnly=<String,Set<String>>{
 'companies':{'logo_path'},
 'workers':{'aso_path'},
 'inspections':{'technician_signature_path','responsible_signature_path'},
};
const _required=<String,Set<String>>{
 'companies':{'name'},
 'worksites':{'company_id','name','type'},
 'sectors':{'company_id','name'},
 'workers':{'company_id','name'},
 'inspections':{'company_id','area','checklist_type','date','status'},
 'answers':{'inspection_id','question_id','status'},
 'non_conformities':{'inspection_id','answer_id','code','description','created_at'},
 'action_plans':{'inspection_id','answer_id','non_conformity','corrective_action','priority','status'},
};
Never _fail(String code)=>throw CentralSyncException(code);

class NeonCoreSqliteAdapter {
 final String companyId;
 final String localCompanyId;
 final bool allowRonda;
 static const _rondaRequired={'company_id','type','title','date','status','priority','payload'};
 Map<String,Set<String>> get _reviewed=>{..._required,if(allowRonda)'sst_records':_rondaRequired};
 NeonCoreSqliteAdapter(this.companyId,{String? originalCompanyId,this.allowRonda=false}):localCompanyId=originalCompanyId??companyId {
  if(localCompanyId.trim().isEmpty||localCompanyId.length>200)_fail('invalid_company');
  if(!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',caseSensitive:false).hasMatch(companyId)) _fail('invalid_company');
 }
 /// Verify the reviewed minimum schema before enabling a pilot binding.
 Future<void> validateSchema(Transaction tx) async {
  for(final entry in _reviewed.entries){
   final info=await tx.rawQuery('PRAGMA table_info(${entry.key})');
   final columns=info.map((r)=>r['name'] as String).toSet();
   if(!columns.containsAll({'id',...entry.value}))_fail('schema_mismatch');
   if(!info.any((r)=>r['name']=='id'&&r['pk']==1))_fail('schema_mismatch');
  }
 }
 Future<Map<String,Object?>?> _find(Transaction tx,String table,Object? id) async {
  if(id is! String||id.trim().isEmpty||id.length>200)_fail('invalid_parent');
  final rows=await tx.query(table,where:'id=?',whereArgs:[id],limit:1);
  return rows.isEmpty?null:rows.single;
 }
 Future<void> _directParent(Transaction tx,String table,Object? id)async{
  final parent=await _find(tx,table,id);
  if(parent==null)_fail('missing_parent');
  if(parent['company_id']!=localCompanyId)_fail('scope_mismatch');
 }
 Future<void> _scope(Transaction tx,String table,Map<String,Object?> row)async{
  if(table=='companies'){
   if(row['id']!=localCompanyId)_fail('scope_mismatch');
   return;
  }
  if(_direct.contains(table)||(allowRonda&&table=='sst_records')){
   if(row['company_id']!=localCompanyId)_fail('scope_mismatch');
   if(await _find(tx,'companies',localCompanyId)==null)_fail('missing_parent');
   if(table=='workers'||table=='inspections'||table=='sst_records'){
    if(row['sector_id']!=null && row['sector_id']!='')await _directParent(tx,'sectors',row['sector_id']);
   }
   if(table=='sst_records'&&row['type']!='OBSERVACAO_SEGURANCA')_fail('unsupported_table');
   if(table=='inspections'&&row['worksite_id']!=null&&row['worksite_id']!='')await _directParent(tx,'worksites',row['worksite_id']);
   return;
  }
  if(!_children.contains(table))_fail('unsupported_table');
  final inspectionId=row['inspection_id'];
  await _directParent(tx,'inspections',inspectionId);
  if(table!='answers'){
   final answer=await _find(tx,'answers',row['answer_id']);
   if(answer==null)_fail('missing_parent');
   if(answer['inspection_id']!=inspectionId)_fail('scope_mismatch');
  }
  if(table=='action_plans'&&row['nc_id']!=null&&row['nc_id']!=''){
   final nc=await _find(tx,'non_conformities',row['nc_id']);
   if(nc==null)_fail('missing_parent');
   if(nc['inspection_id']!=inspectionId||nc['answer_id']!=row['answer_id'])_fail('scope_mismatch');
  }
 }

 /// Read one explicitly selected original row, verifying its complete parent scope.
 /// Does not enumerate old records or mutate the business tables.
 Future<Map<String,Object?>?> readForSync(Transaction tx,String table,String id)async{
  if(!_reviewed.containsKey(table))_fail('unsupported_table');
  final row=await _find(tx,table,id);
  if(row!=null)await _scope(tx,table,row);
  return row;
 }

 /// Non-null local paths never enter this adapter's cloud payload.
 /// All unknown fields are rejected instead of silently losing data.
 /// Remote deletions and dependent modules outside the eight reviewed tables
 /// are blocked for later explicit handling. No production table is scanned.
 Future<void> write(Transaction tx,Map<String,dynamic> envelope)async{
  final table=envelope['table'],id=envelope['id'],payload=envelope['payload'];
  if(table is! String||!_reviewed.containsKey(table))_fail('unsupported_table');
  if(id is! String||id.trim().isEmpty||id.length>200||envelope['companyId']!=localCompanyId)_fail('scope_mismatch');
  if(envelope['deleted']==true)_fail('delete_requires_review');
  if(envelope['deleted']!=false||payload is! Map<String,dynamic>)_fail('invalid_payload');
  final info=await tx.rawQuery('PRAGMA table_info($table)');
  final columns=info.map((r)=>r['name'] as String).toSet();
  if(!columns.containsAll({'id',..._reviewed[table]!}))_fail('schema_mismatch');
  final values=<String,Object?>{'id':id};
  for(final entry in payload.entries){
   final key=entry.key,v=entry.value;
   if(key=='id'){if(v!=id)_fail('scope_mismatch');continue;}
   if(key=='companyId'){if(v!=localCompanyId)_fail('scope_mismatch');continue;}
   if((_localOnly[table]??const <String>{}).contains(key)){
    if(v!=null&&v!='')_fail('private_file_requires_upload');
    continue;
   }
   if(!columns.contains(key))_fail('schema_mismatch');
   if(v!=null&&v is! String&&v is! int&&v is! double)_fail('invalid_payload');
   values[key]=v;
  }
  // A direct company field cannot be reassigned by an incoming edit.
  final old=await _find(tx,table,id);
  if(old!=null)await _scope(tx,table,old);
  if(table=='sst_records'){
   if(values['type']!='OBSERVACAO_SEGURANCA'||!values.containsKey('payload'))_fail('unsupported_table');
   values['payload']=NeonOriginalRondaCodec.mergeRemote(values['payload'],old?['payload']);
  }
  // Required data must be present on inserts; updates keep untouched fields.
  final combined=<String,Object?>{...?old,...values};
  for(final key in _reviewed[table]!){
   if(combined[key]==null||combined[key]=='')_fail('required_field');
  }
  await _scope(tx,table,combined);
  if(old==null){
   await tx.insert(table,values);
  }else{
   // Never use REPLACE: retain local photos, signatures and unrelated fields.
   final count=await tx.update(table,values,where:'id=?',whereArgs:[id]);
   if(count!=1)_fail('record_conflict');
  }
 }
}
