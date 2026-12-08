// Transactional seam for the existing forms, not a replacement UI.
// QA database copies only until all original form call sites are reviewed.
// Old Apps Script queue and historical records are never scanned or drained.
import 'dart:convert';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_original_ronda_codec_v1.dart';
import 'neon_original_company_map_v1.dart';
import 'neon_core_sqlite_adapter_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';

typedef OriginalFormWrite=Future<void> Function(Transaction tx);
Never _fail(String code)=>throw CentralSyncException(code);
class NeonOriginalSaveBridge {
 final NeonOriginalCompanyMap mapping;
 final NeonOutbox outbox;
 final bool Function() authorized;
 final NeonCoreSqliteAdapter _adapter;
 bool _ready=false,_closed=false;
 NeonOriginalSaveBridge({required this.mapping,required this.outbox,required this.authorized,required bool isolatedQaCopy,bool allowRonda=false})
 :_adapter=NeonCoreSqliteAdapter(mapping.centralCompanyId,originalCompanyId:mapping.localCompanyId,allowRonda:allowRonda){
  if(!isolatedQaCopy||outbox.account!=mapping.account||outbox.companyId!=mapping.centralCompanyId)_fail('qa_scope_required');
 }
 void _check(){if(_closed||!authorized())_fail('session_closed');}
 Future<void> initialize()async{
  _check();
  await outbox.initialize();
  await outbox.db.transaction(_adapter.validateSchema);
  _check();_ready=true;
 }
 /// Existing form's SQLite save is supplied as a transaction-only callback.
 /// A new edit and its outbox record commit together. An existing historical
 /// record without a verified server version is never silently enrolled.
 Future<void> save({required String table,required String id,required OriginalFormWrite write})async{
  _check();if(!_ready)_fail('not_initialized');
  await outbox.db.transaction((tx)async{
   _check();
   final before=await _adapter.readForSync(tx,table,id);
   final centralId=table=='companies'?mapping.centralCompanyId:id;
   const where='scope=? AND table_name=? AND record_id=?';
   final args=[outbox.scope,table,centralId];
   final pending=await tx.query('neon_pending_v1',where:where,whereArgs:args,limit:1);
   final known=await tx.query('neon_known_v1',where:where,whereArgs:args,limit:1);
   if(before!=null&&pending.isEmpty&&known.isEmpty)_fail('historical_record_requires_review');
   if(before==null&&(pending.isNotEmpty||known.isNotEmpty))_fail('record_conflict');
   if(pending.isNotEmpty&&pending.single['conflict_json']!=null)_fail('sync_conflict');
   final base=pending.isNotEmpty?pending.single['base_version'] as int:known.isEmpty?0:known.single['server_version'] as int;
   final version=pending.isNotEmpty?(pending.single['local_version'] as int)+1:base+1;
   _check();
   await write(tx);
   _check();
   final after=await _adapter.readForSync(tx,table,id);
   if(after==null)_fail('missing_saved_record');
   final row=mapping.toCentral({'table':table,'id':id,'companyId':mapping.localCompanyId,'deleted':false,
    'baseServerVersion':base,'localVersion':version,'payload':Map<String,dynamic>.from(after)});
   await outbox.enqueueInTransaction(tx,row);
   _check();
  });
 }
 /// Bind a newly created original Ronda record to its already staged photo
 /// manifest. The caller's staging service must persist private bytes before
 /// returning the manifest, and must not send them until the server accepts
 /// the record. No filesystem paths or photo bytes enter the structured queue.
 /// On rollback keep staged bytes available for retry; never delete evidence.
 Future<void> saveNewRonda({
  required String id,required Map<String,Object?> originalRow,
  Future<List<Map<String,dynamic>>> Function()? stagePhotos,
 })async{
  _check();if(!_ready)_fail('not_initialized');
  if(!_adapter.allowRonda||!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(id)||
     originalRow['id']!=id||originalRow['company_id']!=mapping.localCompanyId||
     originalRow['type']!='OBSERVACAO_SEGURANCA')_fail('scope_mismatch');
  // Freeze original form fields before staging.
  final row=Map<String,Object?>.of(originalRow);
  final raw=row['payload'];
  final sanitized=NeonOriginalRondaCodec.outbound(raw);
  final payload=jsonDecode(sanitized) as Map<String,dynamic>;
  final localPayload=jsonDecode(raw as String) as Map<String,dynamic>;
  for(final key in const ['photoPath','photoPath2']){
   final value=localPayload[key];
   if(value!=null&&value is! String)_fail('invalid_ronda_payload');
  }
  if(payload.containsKey('photoAssets'))_fail('invalid_ronda_payload');
  await save(table:'sst_records',id:id,write:(tx)async{
   // This seam is for new records only. Existing edits need a separate
   // manifest replacement policy; do not enroll historical photos.
   if((await tx.query('sst_records',where:'id=?',whereArgs:[id],limit:1)).isNotEmpty)_fail('record_conflict');
   _check();
   final manifest=stagePhotos==null?<Map<String,dynamic>>[]:await stagePhotos();
   _check();
   if(manifest.length>2||(stagePhotos!=null&&manifest.isEmpty))_fail('invalid_ronda_payload');
   final encoded=NeonOriginalRondaCodec.outbound(jsonEncode({...payload,'photoAssets':manifest}));
   // A text-only record is legitimate, but a local photo must never be
   // silently discarded. Every populated original photo slot needs a manifest.
   for(final entry in const {1:'photoPath',2:'photoPath2'}.entries){
    final path=localPayload[entry.value];
    if(path is String&&path.trim().isNotEmpty&&!manifest.any((m)=>m['slot']==entry.key)){
     _fail('private_file_requires_upload');
    }
   }
   // The original schema remains authoritative; save and outbox share
   // the same SQLite transaction, retaining all original non-media fields.
   final local=jsonDecode(encoded) as Map<String,dynamic>;
   // Existing device-local references remain local. Mapping strips them
   // from the outgoing record; browser capture does not need paths.
   for(final key in const ['photoPath','photoPath2']){
    if(localPayload[key] is String)local[key]=localPayload[key];
   }
   await tx.insert('sst_records',{...row,'payload':jsonEncode(local)});
  });
 }
 /// Permit media upload only after the exact parent row has a confirmed
 /// server version and no unacknowledged edit. No historical enrolment.
 Future<bool> rondaAssetAccepted(Map<String,Object> asset)async{
  _check();if(!_ready||!_adapter.allowRonda)_fail('not_initialized');
  final record=asset['recordId'];
  if(asset['companyId']!=mapping.centralCompanyId||asset['kind']!='photo'||
     record is! String||!record.startsWith('ronda-'))return false;
  final id=record.substring(6);
  if(!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(id))return false;
  final result=await outbox.db.transaction((tx)async{
   const where='scope=? AND table_name=? AND record_id=?';
   final args=[outbox.scope,'sst_records',id];
   final known=await tx.query('neon_known_v1',where:where,whereArgs:args,limit:1);
   if(known.isEmpty||(known.single['server_version'] as int)<=0)return false;
   if((await tx.query('neon_pending_v1',where:where,whereArgs:args,limit:1)).isNotEmpty)return false;
   final row=await _adapter.readForSync(tx,'sst_records',id);
   if(row==null)return false;
   final payload=jsonDecode(NeonOriginalRondaCodec.outbound(row['payload'])) as Map;
   final manifest=payload['photoAssets'];
   return manifest is List&&manifest.any((m)=>m is Map&&
      const ['assetId','mime','sha256','size'].every((k)=>m[k]==asset[k]));
  });
  _check();return result;
 }
 void close(){_closed=true;}
}
