// Transactional seam for the existing forms, not a replacement UI.
// QA database copies only until all original form call sites are reviewed.
// Old Apps Script queue and historical records are never scanned or drained.
import 'dart:convert';
import 'dart:typed_data';
import 'neon_media_queue_v1.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_original_ronda_codec_v1.dart';
import 'neon_original_inspection_signatures_v1.dart';
import 'neon_original_company_map_v1.dart';
import 'neon_core_sqlite_adapter_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_inbox_v1.dart';
import 'neon_sync_transport_v1.dart';

typedef OriginalFormWrite=Future<void> Function(Transaction tx);
typedef OriginalSignatureReader=Future<Uint8List> Function(Uri origin,String token,String companyId,String recordId,Map<String,dynamic> reference);
Never _fail(String code)=>throw CentralSyncException(code);
class NeonOriginalSaveBridge {
 final NeonOriginalCompanyMap mapping;
 final NeonOutbox outbox;
 final bool Function() authorized;
 final NeonCoreSqliteAdapter _adapter;
 bool _ready=false,_closed=false,_sending=false;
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
  await outbox.db.transaction((tx)=>_saveInTransaction(tx,table,id,write));
 }
 Future<void> _saveInTransaction(Transaction tx,String table,String id,OriginalFormWrite write)async{
   final versions=await _versions(tx,table,id);
   await write(tx);
   await _enqueueSaved(tx,table,id,versions);
 }
 Future<(int,int)> _versions(Transaction tx,String table,String id)async{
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
   return (base,version);
 }
 Future<void> _signatureManifestTable(Transaction tx)=>tx.execute('''CREATE TABLE IF NOT EXISTS neon_original_signature_manifest_v1(
  scope TEXT NOT NULL, record_id TEXT NOT NULL, manifest_json TEXT NOT NULL, PRIMARY KEY(scope,record_id))''');
 Future<void> _storeSignatureManifest(Transaction tx,String id,Object? value)async{
  final manifest=decodeInspectionSignatureManifest(mapping.centralCompanyId,id,value);
  await _signatureManifestTable(tx);
  await tx.insert('neon_original_signature_manifest_v1',{'scope':outbox.scope,'record_id':id,
   'manifest_json':jsonEncode(manifest)},conflictAlgorithm:ConflictAlgorithm.replace);
 }
 Future<String?> _signatureManifest(Transaction tx,String id)async{
  await _signatureManifestTable(tx);
  final rows=await tx.query('neon_original_signature_manifest_v1',where:'scope=? AND record_id=?',
   whereArgs:[outbox.scope,id],limit:1);
  return rows.isEmpty?null:rows.single['manifest_json'] as String;
 }
 Future<List<Map<String,dynamic>>> inspectionSignatureManifest(String id)async{
  _check();if(!_ready)_fail('not_initialized');
  final result=await outbox.db.transaction((tx)async{
   if(await _adapter.readForSync(tx,'inspections',id)==null)_fail('missing_saved_record');
   final encoded=await _signatureManifest(tx,id);
   return encoded==null?<Map<String,dynamic>>[]:decodeInspectionSignatureManifest(mapping.centralCompanyId,id,encoded);
  });
  _check();return result;
 }
 /// Resolve exactly the selected inspection's current signature references.
 /// Local staged copies remain available offline; cloud bytes are never trusted
 /// without recomputing the deterministic reference. No original path is replaced.
 Future<Map<String,Uint8List>> readInspectionSignatures(String id,NeonSyncTransport transport,{required OriginalSignatureReader reader})async{
  _check();if(!_ready)_fail('not_initialized');
  if(transport.expectedAccount!=mapping.account||transport.expectedCompany!=mapping.centralCompanyId||
     transport.expectedEpoch!=outbox.epoch)_fail('scope_mismatch');
  final manifest=await inspectionSignatureManifest(id);
  final result=<String,Uint8List>{};
  for(final reference in manifest){
   _check();
   final role=reference['role'] as String;
   final asset=reference['assetId'] as String;
   final local=await outbox.db.transaction((tx)async{
    final tables=await tx.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='neon_original_signature_stage_v1'");
    if(tables.isEmpty)return null;
    final rows=await tx.query('neon_original_signature_stage_v1',where:'scope=? AND record_id=? AND asset_id=?',whereArgs:[outbox.scope,id,asset],limit:1);
    return rows.isEmpty?null:rows.single['data'];
   });
   final Uint8List bytes;
   if(local!=null){
    if(local is! Uint8List)_fail('media_integrity_error');
    bytes=local;
   }else{
    await transport.verifyEpoch();_check();
    final token=await transport.token();
    if(token==null)_fail('authentication_required');
    bytes=await reader(transport.origin,token,mapping.centralCompanyId,id,Map.unmodifiable(reference)).timeout(const Duration(seconds:45));
    _check();if(await transport.token()!=token)_fail('session_closed');
   }
   final verified=NeonOriginalInspectionSignatures(companyId:mapping.centralCompanyId,recordId:id,selected:{role:bytes}).signatures.single;
   if(!verified.reference.entries.every((e)=>reference[e.key]==e.value))_fail('media_integrity_error');
   result[role]=verified.bytes;
  }
  _check();
  // A simultaneous edit must not return a signature belonging to an older manifest.
  if(jsonEncode(await inspectionSignatureManifest(id))!=jsonEncode(manifest))_fail('media_ack_conflict');
  _check();return result;
 }
 Future<void> _enqueueSaved(Transaction tx,String table,String id,(int,int) versions)async{
   _check();
   final (base,version)=versions;
   final after=await _adapter.readForSync(tx,table,id);
   if(after==null)_fail('missing_saved_record');
   final payload=Map<String,dynamic>.from(after);
   if(table=='inspections'){
    final manifest=await _signatureManifest(tx,id);
    if(manifest!=null)payload['signature_assets_v1']=manifest;
   }
   final row=mapping.toCentral({'table':table,'id':id,'companyId':mapping.localCompanyId,'deleted':false,
    'baseServerVersion':base,'localVersion':version,'payload':payload});
   await outbox.enqueueInTransaction(tx,row);
   _check();
 }
 /// Preserve selected original signature bytes atomically with the original
 /// inspection and its structured outbox. This is a private QA staging table,
 /// not a server receipt. No automatic scan or deletion of original files.
 Future<void> saveSignedInspection({required String id,required NeonOriginalInspectionSignatures signatures,
  required OriginalFormWrite write})async{
  _check();if(!_ready)_fail('not_initialized');
  if(signatures.companyId!=mapping.centralCompanyId||signatures.recordId!=id)_fail('scope_mismatch');
  await outbox.db.transaction((tx)async{
   final versions=await _versions(tx,'inspections',id);
   await write(tx);
   final saved=await _adapter.readForSync(tx,'inspections',id);
   if(saved==null)_fail('missing_saved_record');
   for(final role in const ['technician','responsible']){
    final path=saved[role+'_signature_path'];
    if(path is String&&path.trim().isNotEmpty&&!signatures.signatures.any((s)=>s.role==role)){
     _fail('private_file_requires_upload');
    }
   }
   await _storeSignatureManifest(tx,id,jsonEncode(signatures.manifest));
   await _enqueueSaved(tx,'inspections',id,versions);
   await tx.execute('''CREATE TABLE IF NOT EXISTS neon_original_signature_stage_v1(
    scope TEXT NOT NULL, record_id TEXT NOT NULL, asset_id TEXT NOT NULL,
    role TEXT NOT NULL CHECK(role IN ('technician','responsible')),
    mime TEXT NOT NULL, checksum TEXT NOT NULL, size INTEGER NOT NULL,
    data BLOB NOT NULL, PRIMARY KEY(scope,record_id,asset_id))''');
   for(final s in signatures.signatures){
    _check();
    final bytes=s.bytes;
    await tx.insert('neon_original_signature_stage_v1',{
     'scope':outbox.scope,'record_id':id,'asset_id':s.assetId,'role':s.role,
     'mime':s.mime,'checksum':s.checksum,'size':bytes.length,'data':bytes
    },conflictAlgorithm:ConflictAlgorithm.ignore);
   }
   _check();
  });
 }
 /// Send one already staged signature after the original record is confirmed.
 /// Keep the private local copy and a durable receipt. No production route is
 /// activated by this method; the caller must supply the verified QA sender.
 Future<bool> sendStagedSignatureOnce(NeonSyncTransport transport,{required NeonMediaSender sender})async{
  _check();if(!_ready)_fail('not_initialized');
  if(transport.expectedAccount!=mapping.account||transport.expectedCompany!=mapping.centralCompanyId||
     transport.expectedEpoch!=outbox.epoch)_fail('scope_mismatch');
  if(_sending)_fail('sync_busy');
  _sending=true;
  try{
   final selected=await outbox.db.transaction((tx)async{
    _check();
    final tables=await tx.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='neon_original_signature_stage_v1'");
    if(tables.isEmpty)return null;
    await tx.execute('''CREATE TABLE IF NOT EXISTS neon_original_signature_receipt_v1(
     scope TEXT NOT NULL, record_id TEXT NOT NULL, asset_id TEXT NOT NULL,
     receipt_json TEXT NOT NULL, PRIMARY KEY(scope,record_id,asset_id))''');
    final rows=await tx.rawQuery("""SELECT s.* FROM neon_original_signature_stage_v1 s
     WHERE s.scope=? AND EXISTS(SELECT 1 FROM neon_known_v1 k WHERE k.scope=s.scope AND
      k.table_name='inspections' AND k.record_id=s.record_id AND k.server_version>0)
     AND NOT EXISTS(SELECT 1 FROM neon_pending_v1 p WHERE p.scope=s.scope AND p.table_name='inspections' AND p.record_id=s.record_id)
     AND NOT EXISTS(SELECT 1 FROM neon_original_signature_receipt_v1 r WHERE r.scope=s.scope AND r.record_id=s.record_id AND r.asset_id=s.asset_id)
     ORDER BY s.rowid""",[outbox.scope]);
    for(final row in rows){
     final encoded=await _signatureManifest(tx,row['record_id'] as String);
     if(encoded==null)continue;
     final manifest=decodeInspectionSignatureManifest(mapping.centralCompanyId,row['record_id'] as String,encoded);
     if(manifest.any((m)=>m['assetId']==row['asset_id']))return row;
    }
    return null;
   });
   if(selected==null)return false;
   final id=selected['record_id'],role=selected['role'],bytes=selected['data'];
   if(id is! String||role is! String||bytes is! Uint8List)_fail('media_integrity_error');
   final signature=NeonOriginalInspectionSignatures(companyId:mapping.centralCompanyId,recordId:id,selected:{role:bytes}).signatures.single;
   if(signature.assetId!=selected['asset_id']||signature.mime!=selected['mime']||signature.checksum!=selected['checksum']||bytes.length!=selected['size'])_fail('media_integrity_error');
   final item=NeonMediaItem.inspectionSignature(companyId:mapping.centralCompanyId,recordId:id,
    assetId:signature.assetId,mime:signature.mime,bytes:bytes);
   _check();await transport.verifyEpoch();_check();
   final token=await transport.token();
   if(token==null)_fail('authentication_required');
   final CentralResponse response;
   try{response=await sender(transport.origin,token,item).timeout(const Duration(seconds:45));}
   on CentralSyncException{rethrow;}catch(_){_fail('connection_unavailable');}
   if(response.status!=200&&response.status!=201)_fail(switch(response.status){
    401=>'authentication_required',403=>'forbidden',409=>'asset_conflict',_=>'media_send_failed'});
   try{
    final decoded=jsonDecode(response.body);
    if(decoded is! Map||decoded['ok']!=true||decoded['asset'] is! Map)_fail('invalid_media_ack');
    for(final e in item.metadata.entries){if(decoded['asset'][e.key]!=e.value)_fail('invalid_media_ack');}
   }on CentralSyncException{rethrow;}catch(_){_fail('invalid_media_ack');}
   _check();if(await transport.token()!=token)_fail('session_closed');
   await outbox.db.transaction((tx)async{
    _check();
    final current=await tx.query('neon_original_signature_stage_v1',where:'scope=? AND record_id=? AND asset_id=?',
     whereArgs:[outbox.scope,id,item.assetId],limit:1);
    if(current.length!=1||current.single['checksum']!=item.checksum)_fail('media_ack_conflict');
    await tx.insert('neon_original_signature_receipt_v1',{'scope':outbox.scope,'record_id':id,
     'asset_id':item.assetId,'receipt_json':jsonEncode(item.metadata)},conflictAlgorithm:ConflictAlgorithm.ignore);
    _check();
   });
   return true;
  }finally{_sending=false;}
 }
 /// Keep the original SQL writer. The reviewed caller declares the affected
 /// row IDs and must use only the supplied transaction. Never scan history.
 Future<void> saveInspectionWithOriginalWriter({
  required String inspectionId,
  List<String> answerIds=const [],
  List<String> findingIds=const [],
  List<String> planIds=const [],
  required OriginalFormWrite write,
 })async{
  _check();if(!_ready)_fail('not_initialized');
  final groups=<String,List<String>>{
   'inspections':[inspectionId],'answers':List.of(answerIds),
   'non_conformities':List.of(findingIds),'action_plans':List.of(planIds),
  };
  if(groups.values.fold<int>(0,(n,ids)=>n+ids.length)>250)_fail('invalid_edit_group');
  for(final ids in groups.values){
   if(ids.toSet().length!=ids.length||ids.any((id)=>id.trim().isEmpty||id.length>200))_fail('invalid_edit_group');
  }
  await outbox.db.transaction((tx)async{
   final versions=<(String,String),(int,int)>{};
   for(final group in groups.entries){
    for(final id in group.value){
     final previous=await _adapter.readForSync(tx,group.key,id);
     if(previous!=null&&group.key!='inspections'&&previous['inspection_id']!=inspectionId)_fail('scope_mismatch');
     versions[(group.key,id)]=await _versions(tx,group.key,id);
    }
   }
   _check();await write(tx);_check();
   for(final item in versions.entries){
    final (table,id)=item.key;
    final current=await _adapter.readForSync(tx,table,id);
    if(current==null)_fail('missing_saved_record');
    if(table!='inspections'&&current['inspection_id']!=inspectionId)_fail('scope_mismatch');
    await _enqueueSaved(tx,table,id,item.value);
   }
   _check();
  });
 }
 /// One explicit original inspection submission: parent and selected children
 /// commit together locally with their outbox entries. No scan, no deletion,
 /// no historical enrollment. Server acknowledgement remains per batch/row.
 Future<void> saveInspectionGroup({
  required Map<String,Object?> inspection,
  List<Map<String,Object?>> answers=const [],
  List<Map<String,Object?>> findings=const [],
  List<Map<String,Object?>> plans=const [],
 })async{
  _check();if(!_ready)_fail('not_initialized');
  final id=inspection['id'];
  if(id is! String||id.trim().isEmpty||inspection['company_id']!=mapping.localCompanyId)_fail('scope_mismatch');
  if(1+answers.length+findings.length+plans.length>250)_fail('invalid_edit_group');
  final groups=<String,List<Map<String,Object?>>>{
   'inspections':[inspection],'answers':answers,'non_conformities':findings,'action_plans':plans,
  };
  final rows=<String,List<Map<String,Object?>>>{};
  for(final group in groups.entries){
   final seen=<String>{};
   rows[group.key]=group.value.map((raw){
    final copy=Map<String,Object?>.of(raw),rid=raw['id'];
    if(rid is! String||rid.trim().isEmpty||rid.length>200||!seen.add(rid))_fail('invalid_edit_group');
    if(group.key!='inspections'&&copy['inspection_id']!=id)_fail('scope_mismatch');
    if(copy.values.any((v)=>v!=null&&v is! String&&v is! num))_fail('invalid_payload');
    return copy;
   }).toList();
  }
  await outbox.db.transaction((tx)async{
   for(final group in rows.entries){
    final table=group.key;
    for(final row in group.value){
     final rid=row['id'] as String;
     await _saveInTransaction(tx,table,rid,(transaction)async{
      final previous=await _adapter.readForSync(transaction,table,rid);
      if(previous!=null&&table!='inspections'&&previous['inspection_id']!=id)_fail('scope_mismatch');
      if(previous==null){
       await transaction.insert(table,row);
      }else{
       final count=await transaction.update(table,row,where:'id=?',whereArgs:[rid]);
       if(count!=1)_fail('record_conflict');
      }
     });
    }
   }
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
 /// Read only conflicts in the authorized account/company/epoch. The exact
 /// two snapshots are review tokens: a later change invalidates the decision.
 Future<List<Map<String,Object?>>> listConflicts()async{
  _check();if(!_ready)_fail('not_initialized');
  final rows=await outbox.db.query('neon_pending_v1',
   where:'scope=? AND conflict_json IS NOT NULL',whereArgs:[outbox.scope],
   orderBy:'table_name,record_id');
  _check();return rows.map((r)=>Map<String,Object?>.unmodifiable(r)).toList(growable:false);
 }
 /// Explicit text-record resolution only. Never auto-select a winner.
 /// Preserve both snapshots in the private audit log, atomically with the
 /// decision. The existing original DB stays the local source of truth.
 /// Tombstones, media/signatures and company administration need review.
 Future<void> resolveTextConflict({required String table,required String id,
  required String expectedLocal,required String expectedRemote,
  required bool keepLocal})async{
  _check();if(!_ready)_fail('not_initialized');
  if(_sending)_fail('sync_busy');
  if(!const {'worksites','sectors','workers','inspections','answers',
   'non_conformities','action_plans'}.contains(table))_fail('conflict_requires_review');
  await outbox.db.transaction((tx)async{
   _check();
   // A request already frozen on any bridge for this scope must settle first.
   if((await tx.query('neon_batch_v1',where:'scope=?',whereArgs:[outbox.scope],limit:1)).isNotEmpty)
    _fail('pending_batch');
   const where='scope=? AND table_name=? AND record_id=?';
   final args=[outbox.scope,table,id];
   final rows=await tx.query('neon_pending_v1',where:where,whereArgs:args,limit:1);
   if(rows.length!=1||rows.single['conflict_json']==null)_fail('stale_conflict');
   final pending=rows.single;
   if(pending['change_json']!=expectedLocal||pending['conflict_json']!=expectedRemote)
    _fail('stale_conflict');
   final local=jsonDecode(expectedLocal) as Map<String,dynamic>;
   final remote=jsonDecode(expectedRemote) as Map<String,dynamic>;
   final version=remote['serverVersion'];
   if(local['table']!=table||local['id']!=id||local['companyId']!=mapping.centralCompanyId||
      local['localVersion']!=pending['local_version']||local['baseServerVersion']!=pending['base_version']||
      local['deleted']!=false||remote['table']!=table||remote['id']!=id||
      (remote.containsKey('companyId')&&remote['companyId']!=mapping.centralCompanyId)||
      remote['deleted']!=false||version is! int||version<=0||version>=9007199254740991||
      version==(pending['base_version'] as int)||local['payload'] is! Map<String,dynamic>||
      remote['payload'] is! Map<String,dynamic>)_fail('conflict_requires_review');
   final known=await tx.query('neon_known_v1',where:where,whereArgs:args,limit:1);
   if(known.isNotEmpty&&(known.single['server_version'] as int)>version)_fail('stale_conflict');
   final original=await _adapter.readForSync(tx,table,id);
   if(original==null)_fail('missing_saved_record');
   if(original.entries.any((e)=>RegExp(r'(?:_path|_file|_base64) This does
 /// not scan historical records or pull over the original database.
 /// A failed or interrupted request retains the frozen operation for retry.
 Future<Map<String,int>> pushPending(NeonSyncTransport transport,{int maxBatches=4})async{
  _check();if(!_ready)_fail('not_initialized');
  if(transport.expectedAccount!=mapping.account||transport.expectedCompany!=mapping.centralCompanyId||
     transport.expectedEpoch!=outbox.epoch)_fail('scope_mismatch');
  if(maxBatches<1||maxBatches>10)_fail('invalid_round_limit');
  if(_sending)_fail('sync_busy');
  _sending=true;
  var batches=0,accepted=0,conflicts=0;
  try{
   for(var n=0;n<maxBatches;n++){
    _check();
    final batch=await outbox.prepare();
    if(batch==null)break;
    _check();
    final reply=await transport.push(batch);
    // Do not acknowledge after a logout or membership change. The server
    // may have accepted the request; replay its exact operation on reopen.
    _check();
    await outbox.complete(batch,reply);
    batches++;accepted+=reply['accepted'] as int;
    conflicts+=(reply['conflicts'] as List).length;
   }
   _check();
   return {'sentBatches':batches,'accepted':accepted,'conflicts':conflicts};
  }finally{_sending=false;}
 }
 /// One foreground cycle: replay durable writes first, then optionally
 /// receive one bounded page even when there were no local edits.
 /// A failed push must never advance the receive cursor.
 Future<bool> synchronizeOnce(NeonSyncTransport transport,{required bool receive,NeonMediaSender? signatureSender})async{
  _check();if(!_ready)_fail('not_initialized');
  var didWork=false;
  if((await outbox.pending()).isNotEmpty){
   final pushed=await pushPending(transport,maxBatches:2);
   didWork=pushed['accepted']!>0;
  }
  // One staged signature per cycle, after a confirmed structured push.
  if(signatureSender!=null){
   final sent=await sendStagedSignatureOnce(transport,sender:signatureSender);
   didWork=didWork||sent;
  }
  if(receive){
   final received=await receivePending(transport,limit:100);
   didWork=didWork||received['applied']!>0;
  }
  return didWork;
 }
 /// Receive reviewed records into the same original SQLite schema. Never
 /// overwrite a pre-migration local row without an acknowledged base version.
 /// An unsupported table or tombstone aborts the whole page and its cursor.
 Future<Map<String,int>> receivePending(NeonSyncTransport transport,{int limit=100})async{
  _check();if(!_ready)_fail('not_initialized');
  if(transport.expectedAccount!=mapping.account||transport.expectedCompany!=mapping.centralCompanyId||
     transport.expectedEpoch!=outbox.epoch)_fail('scope_mismatch');
  if(limit<1||limit>500)_fail('invalid_round_limit');
  if(_sending)_fail('sync_busy');
  _sending=true;
  try{
   final inbox=NeonInbox(outbox);
   await inbox.initialize();
   await outbox.db.transaction((tx)async{
    _check();
    await tx.execute('CREATE TABLE IF NOT EXISTS neon_original_receive_scope_v1(scope TEXT PRIMARY KEY)');
    final marker=await tx.query('neon_original_receive_scope_v1',where:'scope=?',whereArgs:[outbox.scope]);
    if(marker.isEmpty){
     // An earlier mirror-only preview may have advanced the cursor without
     // applying records to the original tables. Require explicit review.
     for(final table in ['neon_cursor_v1','neon_remote_v1']){
      if((await tx.query(table,where:'scope=?',whereArgs:[outbox.scope],limit:1)).isNotEmpty)_fail('operational_bootstrap_required');
     }
     await tx.insert('neon_original_receive_scope_v1',{'scope':outbox.scope});
    }
   });
   _check();
   final since=await inbox.cursor();
   final page=await transport.pull(mapping.centralCompanyId,since,limit:limit);
   _check();
   return await inbox.applyPage(since,page,limit:limit,applyOperational:(tx,remote)async{
    _check();
    final original=mapping.toOriginal(remote);
    final table=original['table'] as String,id=original['id'] as String;
    final existing=await _adapter.readForSync(tx,table,id);
    if(existing!=null){
     final known=await tx.query('neon_known_v1',where:'scope=? AND table_name=? AND record_id=?',
      whereArgs:[outbox.scope,table,remote['id']],limit:1);
     if(known.isEmpty)_fail('historical_record_requires_review');
    }
    if(table=='inspections'){
     final payload=Map<String,dynamic>.from(original['payload'] as Map);
     if(payload.containsKey('signature_assets_v1')){
      await _storeSignatureManifest(tx,id,payload.remove('signature_assets_v1'));
     }
     original['payload']=payload;
    }
    await _adapter.write(tx,original);
    _check();
   });
  }finally{_sending=false;}
 }
 void close(){_closed=true;}
}
,caseSensitive:false)
     .hasMatch(e.key)&&e.value!=null&&e.value!=''))_fail('conflict_requires_review');
   final localPayload=local['payload'] as Map<String,dynamic>;
   final remotePayload=remote['payload'] as Map<String,dynamic>;
   if(localPayload.containsKey('signature_assets_v1')||remotePayload.containsKey('signature_assets_v1'))
    _fail('conflict_requires_review');
   if(table=='inspections'&&await _signatureManifest(tx,id)!=null)_fail('conflict_requires_review');
   final actual=mapping.toCentral({'table':table,'id':id,'companyId':mapping.localCompanyId,
    'deleted':false,'payload':Map<String,dynamic>.from(original)})['payload'] as Map;
   if(actual.length!=localPayload.length||actual.entries.any((e)=>!localPayload.containsKey(e.key)||
    localPayload[e.key]!=e.value))_fail('stale_conflict');
   final remoteOriginal=mapping.toOriginal({...remote,'companyId':mapping.centralCompanyId});
   // Never interpret a partial response as an explicit replacement.
   if(!keepLocal&&!remotePayload.keys.toSet().containsAll(localPayload.keys))
    _fail('conflict_requires_review');
   await tx.execute('''CREATE TABLE IF NOT EXISTS neon_conflict_decisions_v1(
    decision_id INTEGER PRIMARY KEY AUTOINCREMENT,scope TEXT NOT NULL,
    table_name TEXT NOT NULL,record_id TEXT NOT NULL,choice TEXT NOT NULL,
    local_json TEXT NOT NULL,remote_json TEXT NOT NULL,server_version INTEGER NOT NULL,
    decided_at TEXT NOT NULL)''');
   if(keepLocal){
    final lv=pending['local_version'] as int;
    final next=lv>=version?lv+1:version+1;
    final change={...local,'baseServerVersion':version,'localVersion':next};
    // Validate the rebased edit with the same wire contract. The real
    // operation ID is allocated later when prepare freezes the new batch.
    CentralBatch(companyId:outbox.companyId,epoch:outbox.epoch,deviceId:outbox.deviceId,
     platform:outbox.platform,operationId:outbox.newOperationId(),changes:[change]);
    await tx.update('neon_pending_v1',{'base_version':version,'local_version':next,
     'change_json':jsonEncode(change),'conflict_json':null},where:where,whereArgs:args);
   }else{
    await _adapter.write(tx,remoteOriginal);
    await tx.delete('neon_pending_v1',where:where,whereArgs:args);
   }
   await tx.insert('neon_known_v1',{'scope':outbox.scope,'table_name':table,
    'record_id':id,'server_version':version},conflictAlgorithm:ConflictAlgorithm.replace);
   await tx.insert('neon_conflict_decisions_v1',{'scope':outbox.scope,'table_name':table,
    'record_id':id,'choice':keepLocal?'local':'remote','local_json':expectedLocal,
    'remote_json':expectedRemote,'server_version':version,
    'decided_at':DateTime.now().toUtc().toIso8601String()});
   _check();
  });
 }
 /// Send only explicitly queued edits from the original writer. This does
 /// not scan historical records or pull over the original database.
 /// A failed or interrupted request retains the frozen operation for retry.
 Future<Map<String,int>> pushPending(NeonSyncTransport transport,{int maxBatches=4})async{
  _check();if(!_ready)_fail('not_initialized');
  if(transport.expectedAccount!=mapping.account||transport.expectedCompany!=mapping.centralCompanyId||
     transport.expectedEpoch!=outbox.epoch)_fail('scope_mismatch');
  if(maxBatches<1||maxBatches>10)_fail('invalid_round_limit');
  if(_sending)_fail('sync_busy');
  _sending=true;
  var batches=0,accepted=0,conflicts=0;
  try{
   for(var n=0;n<maxBatches;n++){
    _check();
    final batch=await outbox.prepare();
    if(batch==null)break;
    _check();
    final reply=await transport.push(batch);
    // Do not acknowledge after a logout or membership change. The server
    // may have accepted the request; replay its exact operation on reopen.
    _check();
    await outbox.complete(batch,reply);
    batches++;accepted+=reply['accepted'] as int;
    conflicts+=(reply['conflicts'] as List).length;
   }
   _check();
   return {'sentBatches':batches,'accepted':accepted,'conflicts':conflicts};
  }finally{_sending=false;}
 }
 /// One foreground cycle: replay durable writes first, then optionally
 /// receive one bounded page even when there were no local edits.
 /// A failed push must never advance the receive cursor.
 Future<bool> synchronizeOnce(NeonSyncTransport transport,{required bool receive,NeonMediaSender? signatureSender})async{
  _check();if(!_ready)_fail('not_initialized');
  var didWork=false;
  if((await outbox.pending()).isNotEmpty){
   final pushed=await pushPending(transport,maxBatches:2);
   didWork=pushed['accepted']!>0;
  }
  // One staged signature per cycle, after a confirmed structured push.
  if(signatureSender!=null){
   final sent=await sendStagedSignatureOnce(transport,sender:signatureSender);
   didWork=didWork||sent;
  }
  if(receive){
   final received=await receivePending(transport,limit:100);
   didWork=didWork||received['applied']!>0;
  }
  return didWork;
 }
 /// Receive reviewed records into the same original SQLite schema. Never
 /// overwrite a pre-migration local row without an acknowledged base version.
 /// An unsupported table or tombstone aborts the whole page and its cursor.
 Future<Map<String,int>> receivePending(NeonSyncTransport transport,{int limit=100})async{
  _check();if(!_ready)_fail('not_initialized');
  if(transport.expectedAccount!=mapping.account||transport.expectedCompany!=mapping.centralCompanyId||
     transport.expectedEpoch!=outbox.epoch)_fail('scope_mismatch');
  if(limit<1||limit>500)_fail('invalid_round_limit');
  if(_sending)_fail('sync_busy');
  _sending=true;
  try{
   final inbox=NeonInbox(outbox);
   await inbox.initialize();
   await outbox.db.transaction((tx)async{
    _check();
    await tx.execute('CREATE TABLE IF NOT EXISTS neon_original_receive_scope_v1(scope TEXT PRIMARY KEY)');
    final marker=await tx.query('neon_original_receive_scope_v1',where:'scope=?',whereArgs:[outbox.scope]);
    if(marker.isEmpty){
     // An earlier mirror-only preview may have advanced the cursor without
     // applying records to the original tables. Require explicit review.
     for(final table in ['neon_cursor_v1','neon_remote_v1']){
      if((await tx.query(table,where:'scope=?',whereArgs:[outbox.scope],limit:1)).isNotEmpty)_fail('operational_bootstrap_required');
     }
     await tx.insert('neon_original_receive_scope_v1',{'scope':outbox.scope});
    }
   });
   _check();
   final since=await inbox.cursor();
   final page=await transport.pull(mapping.centralCompanyId,since,limit:limit);
   _check();
   return await inbox.applyPage(since,page,limit:limit,applyOperational:(tx,remote)async{
    _check();
    final original=mapping.toOriginal(remote);
    final table=original['table'] as String,id=original['id'] as String;
    final existing=await _adapter.readForSync(tx,table,id);
    if(existing!=null){
     final known=await tx.query('neon_known_v1',where:'scope=? AND table_name=? AND record_id=?',
      whereArgs:[outbox.scope,table,remote['id']],limit:1);
     if(known.isEmpty)_fail('historical_record_requires_review');
    }
    if(table=='inspections'){
     final payload=Map<String,dynamic>.from(original['payload'] as Map);
     if(payload.containsKey('signature_assets_v1')){
      await _storeSignatureManifest(tx,id,payload.remove('signature_assets_v1'));
     }
     original['payload']=payload;
    }
    await _adapter.write(tx,original);
    _check();
   });
  }finally{_sending=false;}
 }
 void close(){_closed=true;}
}
