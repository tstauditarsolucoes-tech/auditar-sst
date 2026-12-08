// Transactional seam for the existing forms, not a replacement UI.
// QA database copies only until all original form call sites are reviewed.
// Old Apps Script queue and historical records are never scanned or drained.
import 'package:sqflite_common/sqlite_api.dart';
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
 void close(){_closed=true;}
}
