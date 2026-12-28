// Foreground-only QA outbox: created atomically by the explicit finalization
// transaction, never by scanning historical/synchronized inspections.
import 'dart:convert';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_original_publication_v1.dart';
import 'neon_sync_transport_v1.dart';

const _tableName='neon_original_auto_publication_v1';
const _scopeRecord='scope=? AND record_id=?';
Future<void> _table(DatabaseExecutor tx)=>tx.execute('''
CREATE TABLE IF NOT EXISTS neon_original_auto_publication_v1(
 scope TEXT NOT NULL, record_id TEXT NOT NULL,
 queued_at INTEGER NOT NULL, retry_after INTEGER NOT NULL DEFAULT 0,
 state TEXT NOT NULL CHECK(state IN ('pending','published','review_required')),
 PRIMARY KEY(scope,record_id))''');

class OriginalAutoPublicationQueue {
 final OriginalPublicationCoordinator coordinator;
 final int Function() now;
 OriginalAutoPublicationQueue(this.coordinator,{int Function()? now}):now=now??_clock;
 static int _clock()=>DateTime.now().millisecondsSinceEpoch;
 Database get db=>coordinator.db;
 String get scope=>coordinator.scope;

 void _check(){
  final t=coordinator.transport;
  if(!coordinator.authorized()||t.expectedCompany!=coordinator.companyId||
      jsonEncode([t.expectedAccount,t.expectedCompany,t.expectedEpoch])!=scope){
   throw const CentralSyncException('session_closed');
  }
 }

 /// Must run inside the original save/outbox transaction, AFTER the original
 /// row changed to Finalizada. The caller has already verified the old row.
 static Future<void> enqueueFinalization(Transaction tx,{required String scope,
   required String record,required String localCompany,required bool selected,
   required String? previousStatus,required bool Function() authorized})async{
  if(!selected||previousStatus==null||previousStatus=='Finalizada')return;
  if(!authorized())throw const CentralSyncException('session_closed');
  final rows=await tx.query('inspections',columns:['id','company_id','status'],
   where:'id=?',whereArgs:[record],limit:1);
  if(rows.length!=1||rows.single['company_id']!=localCompany||
      rows.single['status']!='Finalizada')throw const CentralSyncException('inspection_not_finalized');
  await _table(tx);
  await tx.insert(_tableName,{'scope':scope,'record_id':record,'queued_at':_clock(),'state':'pending'},
   conflictAlgorithm:ConflictAlgorithm.ignore);
  if(!authorized())throw const CentralSyncException('session_closed');
 }

 /// Local status only. It never creates an intent or contacts the server.
 Future<String?> status(String record)async{
  _check();
  final result=await db.transaction((tx)async{
   await _table(tx);
   final rows=await tx.query(_tableName,columns:['state'],where:_scopeRecord,whereArgs:[scope,record],limit:1);
   if(rows.isEmpty)return null;
   // A later explicit manual review may have confirmed a stopped intent.
   final tables=await tx.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='neon_original_publication_v1'");
   if(tables.isNotEmpty){
    final receipts=await tx.query('neon_original_publication_v1',columns:['receipt_id'],
     where:'$_scopeRecord AND receipt_id IS NOT NULL',whereArgs:[scope,record],limit:1);
    if(receipts.isNotEmpty)return 'published';
   }
   return rows.single['state'] as String;
  });
  _check();return result;
 }

 Future<void> _state(String record,String state,{int retryAfter=0})async{
  _check();
  await db.transaction((tx)async{
   _check();
   // Do not downgrade a confirmed operation if another foreground round
   // completed it while an earlier retry was in flight.
   await tx.update(_tableName,{'state':state,'retry_after':retryAfter},
    where:'$_scopeRecord AND state=?',whereArgs:[scope,record,'pending']);
   _check();
  });
 }

 /// At most one explicitly queued inspection per fully caught-up sync round.
 /// No background service, media changes, publication of drafts, or scans.
 Future<bool> runOne({required bool caughtUp})async{
  _check();
  if(!caughtUp)return false;
  final record=await db.transaction<String?>((tx)async{
   _check();await _table(tx);
   for(final table in ['neon_pending_v1','neon_batch_v1']){
    if((await tx.query(table,columns:['scope'],where:'scope=?',whereArgs:[scope],limit:1)).isNotEmpty)return null;
   }
   final rows=await tx.query(_tableName,columns:['record_id'],where:'scope=? AND state=? AND retry_after<=?',
    whereArgs:[scope,'pending',now()],orderBy:'queued_at,record_id',limit:1);
   return rows.isEmpty?null:rows.single['record_id'] as String;
  });
  _check();if(record==null)return false;
  try{
   // Use the same version-bound review and frozen operation ID used by
   // manual publication. An unknown response is replayed, not recreated.
   final review=await coordinator.review(record);
   if(review.receiptId==null)await coordinator.publish(review,confirmed:true);
   await _state(record,'published');
   return true;
  }on CentralSyncException catch(e){
   if(!coordinator.authorized())rethrow;
   if(e.code=='publication_pending_sync')return false;
   if(const ['authentication_required','session_closed','session_account_mismatch'].contains(e.code))rethrow;
   if(const ['connection_unavailable','central_not_ready'].contains(e.code)){
    await _state(record,'pending',retryAfter:now()+60000);
   }else{
    // A definitive conflict, invalid response or permission failure needs
    // conscious review. Do not silently overwrite an already published row.
    await _state(record,'review_required');
   }
   return false;
  }
 }
}
