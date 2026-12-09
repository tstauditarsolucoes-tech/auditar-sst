// Isolated SQLite outbox candidate. Never seed from the old Apps Script queue.
// The calling app must provide a private database and a session bound to the
// account and tenant. No tokens, keys, or physical paths are stored here.
import 'dart:convert';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_sync_transport_v1.dart';

class NeonOutbox {
  final Database db;
  final String account;
  final String companyId;
  final String epoch;
  final String deviceId;
  final String platform;
  final String Function() newOperationId;
  final String scope;

  NeonOutbox(this.db,{required this.account,required this.companyId,
    required this.epoch,required this.deviceId,required this.platform,
    required this.newOperationId}) : scope=jsonEncode([account,companyId,epoch]) {
    if(account.trim().isEmpty || account.length>512) {
      throw const CentralSyncException('invalid_account');
    }
  }

  Future<void> initialize() async {
    await db.transaction((tx) async {
      await tx.execute('''
CREATE TABLE IF NOT EXISTS neon_pending_v1(
 scope TEXT NOT NULL, table_name TEXT NOT NULL, record_id TEXT NOT NULL,
 local_version INTEGER NOT NULL, base_version INTEGER NOT NULL,
 change_json TEXT NOT NULL, conflict_json TEXT,
 PRIMARY KEY(scope,table_name,record_id))
''');
      await tx.execute('''
CREATE TABLE IF NOT EXISTS neon_batch_v1(
 scope TEXT PRIMARY KEY, body TEXT NOT NULL)
''');
      await tx.execute('''
CREATE TABLE IF NOT EXISTS neon_known_v1(
 scope TEXT NOT NULL, table_name TEXT NOT NULL, record_id TEXT NOT NULL,
 server_version INTEGER NOT NULL,
 PRIMARY KEY(scope,table_name,record_id))
''');
    });
  }

  CentralBatch _make(String op,List<Map<String,dynamic>> changes) =>
    CentralBatch(companyId:companyId,epoch:epoch,operationId:op,
      deviceId:deviceId,platform:platform,changes:changes);

  CentralBatch _restore(String body) {
    final m=jsonDecode(body) as Map<String,dynamic>;
    // Reconstruct exactly; never generate a new operation on a retry.
    final restored=CentralBatch(companyId:companyId,epoch:epoch,
      operationId:m['operation_id'] as String,
      deviceId:m['deviceId'] as String,platform:m['platform'] as String,
      changes:(m['changes'] as List).cast<Map<String,dynamic>>());
    if(restored.body!=body || m['deviceId']!=deviceId ||
        m['platform']!=platform) {
      throw const CentralSyncException('stored_batch_mismatch');
    }
    return restored;
  }

  Future<List<Map<String,Object?>>> _record(DatabaseExecutor tx,String table,String id) =>
    tx.query('neon_pending_v1',where:'scope=? AND table_name=? AND record_id=?',
      whereArgs:[scope,table,id]);

  /// Only call for an explicit new edit in the new environment. Never scan
  /// legacy tables or enroll old records during migration.
  /// The first edit uses a known version, or zero for a genuinely new record.
  Future<void> enqueue(Map<String,dynamic> change) =>
    db.transaction((tx)=>enqueueInTransaction(tx,change));

  /// Use the same transaction as the application's local business write.
  /// If either write fails, neither the local edit nor the outbox commits.
  /// Only call with a transaction from this outbox's private database.
  Future<void> enqueueInTransaction(Transaction tx, Map<String,dynamic> change) async {
    // Validate shape and size with the same contract as the transport.
    final frozen=_make(newOperationId(),[change]);
    final row=(jsonDecode(frozen.body)['changes'] as List).single as Map<String,dynamic>;
    final table=row['table'] as String, id=row['id'] as String;
    final lv=row['localVersion'] as int, base=row['baseServerVersion'] as int;
      final old=await _record(tx,table,id);
      if(old.isNotEmpty) {
        final p=old.single;
        if(lv==(p['local_version'] as int) && jsonEncode(row)==p['change_json']) return;
        if(lv<=(p['local_version'] as int) || base!=p['base_version']) {
          throw const CentralSyncException('local_version_conflict');
        }
        await tx.update('neon_pending_v1',{'local_version':lv,'change_json':jsonEncode(row)},
          where:'scope=? AND table_name=? AND record_id=?',whereArgs:[scope,table,id]);
      } else {
        final known=await tx.query('neon_known_v1',where:'scope=? AND table_name=? AND record_id=?',
          whereArgs:[scope,table,id]);
        if(base!=(known.isEmpty?0:known.single['server_version'])) {
          throw const CentralSyncException('unknown_base_version');
        }
        await tx.insert('neon_pending_v1',{'scope':scope,'table_name':table,'record_id':id,
          'local_version':lv,'base_version':base,'change_json':jsonEncode(row)});
      }
  }

  /// Return a frozen batch already persisted, even after process restart.
  /// A maximum of 18 records bounds the request below the API limit.
  Future<CentralBatch?> prepare() => db.transaction((tx) async {
    final existing=await tx.query('neon_batch_v1',where:'scope=?',whereArgs:[scope]);
    if(existing.isNotEmpty) return _restore(existing.single['body'] as String);
    final rows=await tx.query('neon_pending_v1',
      where:'scope=? AND conflict_json IS NULL',whereArgs:[scope],
      orderBy:"CASE table_name WHEN 'companies' THEN 0 WHEN 'company_units' THEN 1 WHEN 'worksites' THEN 2 WHEN 'sectors' THEN 3 WHEN 'workers' THEN 4 WHEN 'checklist_templates' THEN 5 WHEN 'checklist_items' THEN 6 WHEN 'inspections' THEN 7 WHEN 'answers' THEN 8 WHEN 'non_conformities' THEN 9 WHEN 'action_plans' THEN 10 ELSE 11 END,table_name,record_id",limit:18);
    if(rows.isEmpty) return null;
    final changes=rows.map((r)=>jsonDecode(r['change_json'] as String) as Map<String,dynamic>).toList();
    final op=newOperationId();
    // Escaping overhead can still exceed the byte cap. Reduce until valid.
    CentralBatch? batch;
    while(changes.isNotEmpty) {
      try {batch=_make(op,changes);break;}
      on CentralSyncException catch(e) {
        if(e.code!='batch_too_large' || changes.length==1) rethrow;
        changes.removeLast();
      }
    }
    if(batch==null) throw const CentralSyncException('invalid_batch');
    await tx.insert('neon_batch_v1',{'scope':scope,'body':batch.body});
    return batch;
  });

  /// Call only with the validated response of NeonSyncTransport.push.
  /// Acknowledgements and removal of the frozen batch commit atomically.
  Future<void> complete(CentralBatch batch,Map<String,dynamic> result) async {
    if(batch.companyId!=companyId || batch.epoch!=epoch) {
      throw const CentralSyncException('scope_mismatch');
    }
    final accepted=result['acceptedChanges'], conflicts=result['conflicts'];
    if(result['ok']!=true || accepted is! List || conflicts is! List ||
        result['processed']!=batch.localVersions.length || result['accepted']!=accepted.length) {
      throw const CentralSyncException('invalid_response');
    }
    final seen=<String>{};
    final high=result['version'];
    if(high is! int || high<0 || high>9007199254740991) {
      throw const CentralSyncException('invalid_response');
    }
    for(final raw in [...accepted,...conflicts]) {
      if(raw is! Map) throw const CentralSyncException('invalid_response');
      final key=jsonEncode([raw['table'],raw['id']]);
      final v=raw['serverVersion'];
      if(!seen.add(key) || !batch.localVersions.containsKey(key) ||
          raw['localVersion']!=batch.localVersions[key] || v is! int || v<0 || v>high) {
        throw const CentralSyncException('invalid_response');
      }
    }
    if(seen.length!=batch.localVersions.length) throw const CentralSyncException('invalid_response');
    await db.transaction((tx) async {
      final saved=await tx.query('neon_batch_v1',where:'scope=?',whereArgs:[scope]);
      if(saved.isEmpty || saved.single['body']!=batch.body) {
        throw const CentralSyncException('stale_batch');
      }
      for(final raw in accepted) {
        final r=Map<String,dynamic>.from(raw as Map);
        final table=r['table'] as String,id=r['id'] as String;
        final rows=await _record(tx,table,id);
        if(rows.isEmpty) throw const CentralSyncException('missing_pending_record');
        final pending=rows.single;
        final base=r['serverVersion'] as int, lv=r['localVersion'] as int;
        if(base<=(pending['base_version'] as int)) throw const CentralSyncException('invalid_response');
        await tx.insert('neon_known_v1',{'scope':scope,'table_name':table,'record_id':id,
          'server_version':base},conflictAlgorithm:ConflictAlgorithm.replace);
        final args=[scope,table,id];
        if(pending['local_version']==lv) {
          await tx.delete('neon_pending_v1',where:'scope=? AND table_name=? AND record_id=?',whereArgs:args);
        } else {
          // Preserve the newer edit; only advance its base after accepted write.
          final updated=jsonDecode(pending['change_json'] as String) as Map<String,dynamic>;
          updated['baseServerVersion']=base;
          await tx.update('neon_pending_v1',{'base_version':base,'change_json':jsonEncode(updated)},
            where:'scope=? AND table_name=? AND record_id=?',whereArgs:args);
        }
      }
      for(final raw in conflicts) {
        final r=Map<String,dynamic>.from(raw as Map);
        final count=await tx.update('neon_pending_v1',{'conflict_json':jsonEncode(r)},
          where:'scope=? AND table_name=? AND record_id=?',whereArgs:[scope,r['table'],r['id']]);
        if(count!=1) throw const CentralSyncException('missing_pending_record');
      }
      await tx.delete('neon_batch_v1',where:'scope=?',whereArgs:[scope]);
    });
  }

  Future<List<Map<String,Object?>>> pending() => db.query('neon_pending_v1',
    where:'scope=?',whereArgs:[scope],orderBy:'table_name,record_id');

  /// No automatic resolution, cursor advancement, account migration or legacy
  /// fallback. Conflict resolution and remote application are separate work.
  Future<bool> sendOnce(NeonSyncTransport transport) async {
    if(transport.expectedAccount!=account || transport.expectedEpoch!=epoch ||
        (transport.expectedCompany!=null && transport.expectedCompany!=companyId)) {
      throw const CentralSyncException('scope_mismatch');
    }
    final batch=await prepare();
    if(batch==null) return false;
    final reply=await transport.push(batch);
    await complete(batch,reply);
    return true;
  }
}
