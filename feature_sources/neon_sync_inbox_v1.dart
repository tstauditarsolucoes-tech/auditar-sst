// Auditar SST: durable inbound mirror, isolated from operational tables.
// No legacy import. Cursor and incoming records commit in a single transaction.
import 'dart:convert';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';

const _tables=<String>{
 'companies','company_units','worksites','sectors','workers','training_controls',
 'training_requirements','pgr_documents','company_roles','checklist_templates',
 'checklist_items','cipa_elections','cipa_candidates','cipa_voters','inspections',
 'answers','non_conformities','action_plans','sst_records','evidence_photos',
 'completion_photos','media_assets'
};
bool _version(Object? n)=>n is int && n>=0 && n<=9007199254740991;
Never _fail(String code)=>throw CentralSyncException(code);

typedef RemoteRecordWriter = Future<void> Function(Transaction tx, Map<String,dynamic> row);

class NeonInbox {
  final NeonOutbox outbox;
  NeonInbox(this.outbox);
  Database get db=>outbox.db;
  String get scope=>outbox.scope;

  Future<void> initialize() async {
    await outbox.initialize();
    await db.transaction((tx) async {
      await tx.execute('''
CREATE TABLE IF NOT EXISTS neon_cursor_v1(
 scope TEXT PRIMARY KEY, cursor INTEGER NOT NULL CHECK(cursor>=0))
''');
      await tx.execute('''
CREATE TABLE IF NOT EXISTS neon_remote_v1(
 scope TEXT NOT NULL, table_name TEXT NOT NULL, record_id TEXT NOT NULL,
 server_version INTEGER NOT NULL, deleted INTEGER NOT NULL,
 remote_json TEXT NOT NULL,
 PRIMARY KEY(scope,table_name,record_id))
''');
    });
  }

  Future<int> _cursor(DatabaseExecutor tx) async {
    final rows=await tx.query('neon_cursor_v1',where:'scope=?',whereArgs:[scope]);
    return rows.isEmpty?0:rows.single['cursor'] as int;
  }
  Future<int> cursor()=>_cursor(db);

  /// The remote mirror is not the app's business tables. A caller must use a
  /// private, account-scoped database and a verified session.
  Future<List<Map<String,Object?>>> remoteRecords()=>db.query('neon_remote_v1',
    where:'scope=?',whereArgs:[scope],orderBy:'table_name,record_id');

  Future<Map<String,int>> applyPage(int since,Map<String,dynamic> page,
      {int limit=100, RemoteRecordWriter? applyOperational}) async {
    final next=page['nextSinceVersion'], high=page['version'], changes=page['changes'];
    if(page['ok']!=true || !_version(since) || !_version(next) || !_version(high) ||
        (next as int)<since || next>(high as int) || page['hasMore']!=(next<high) ||
        limit<1 || limit>500 || changes is! List || changes.length>limit) {
      _fail('invalid_response');
    }
    var last=since;
    final rows=<Map<String,dynamic>>[];
    for(final raw in changes) {
      if(raw is! Map || raw['companyId']!=outbox.companyId ||
          !_tables.contains(raw['table']) || raw['id'] is! String ||
          (raw['id'] as String).trim().isEmpty || (raw['id'] as String).length>200 ||
          !_version(raw['serverVersion']) || (raw['serverVersion'] as int)<=last ||
          raw['deleted'] is! bool) _fail('invalid_response');
      final row=Map<String,dynamic>.from(raw);
      final payload=row['payload'];
      if(row['deleted']==true) {
        if(payload!=null) _fail('invalid_tombstone');
      } else {
        if(payload is! Map<String,dynamic> ||
            utf8.encode(jsonEncode(payload)).length>45000) _fail('invalid_payload');
        for(final key in ['companyId','company_id']) {
          if(payload.containsKey(key) && payload[key]!=outbox.companyId) _fail('scope_mismatch');
        }
      }
      if(row['table']=='companies' && row['id']!=outbox.companyId) _fail('scope_mismatch');
      last=row['serverVersion'] as int;
      rows.add(row);
    }
    if(last!=next || (changes.isEmpty && page['hasMore']==true)) _fail('invalid_response');
    return db.transaction((tx) async {
      if(await _cursor(tx)!=since) _fail('stale_cursor');
      // Never pull through an uncertain in-flight write. First replay its
      // exact operation and record the authoritative acknowledgement.
      if((await tx.query('neon_batch_v1',where:'scope=?',whereArgs:[scope])).isNotEmpty) {
        _fail('pending_batch');
      }
      var applied=0,conflicts=0,skipped=0;
      for(final row in rows) {
        final table=row['table'] as String,id=row['id'] as String,v=row['serverVersion'] as int;
        final args=[scope,table,id];
        const where='scope=? AND table_name=? AND record_id=?';
        final known=await tx.query('neon_known_v1',where:where,whereArgs:args);
        final current=known.isEmpty?0:known.single['server_version'] as int;
        final mirrors=await tx.query('neon_remote_v1',where:where,whereArgs:args);
        final mirrored=mirrors.isEmpty?0:mirrors.single['server_version'] as int;
        // A pull may contain an older version than a confirmed push.
        if(v<current || v<=mirrored) {skipped++;continue;}
        final pending=await tx.query('neon_pending_v1',where:where,whereArgs:args);
        await tx.insert('neon_remote_v1',{
          'scope':scope,'table_name':table,'record_id':id,
          'server_version':v,'deleted':row['deleted']==true?1:0,
          'remote_json':jsonEncode(row)
        },conflictAlgorithm:ConflictAlgorithm.replace);
        if(pending.isNotEmpty) {
          final p=pending.single;
          if(v>(p['base_version'] as int)) {
            // Keep the local change intact. Only mark a conflict, and retain
            // the remote snapshot, including remote deletions.
            final previous=p['conflict_json'];
            final previousVersion=previous is String
                ? (jsonDecode(previous) as Map)['serverVersion'] : null;
            if(previousVersion is int && previousVersion>v) {
              skipped++;
            } else {
              await tx.update('neon_pending_v1',{'conflict_json':jsonEncode(row)},
                where:where,whereArgs:args);
              conflicts++;
            }
          } else {skipped++;}
          continue;
        }
        // A reviewed adapter may apply the clean row in the same transaction.
        // It must use only tx, never the outer Database or network.
        if(applyOperational!=null) await applyOperational(tx,Map.unmodifiable(row));
        await tx.insert('neon_known_v1',{
          'scope':scope,'table_name':table,'record_id':id,'server_version':v
        },conflictAlgorithm:ConflictAlgorithm.replace);
        applied++;
      }
      await tx.insert('neon_cursor_v1',{'scope':scope,'cursor':next},
        conflictAlgorithm:ConflictAlgorithm.replace);
      return {'applied':applied,'conflicts':conflicts,'skipped':skipped,'cursor':next};
    });
  }

  Future<Map<String,int>> receiveOnce(NeonSyncTransport transport,{int limit=100, RemoteRecordWriter? applyOperational}) async {
    if(transport.expectedAccount!=outbox.account ||
        transport.expectedEpoch!=outbox.epoch ||
        (transport.expectedCompany!=null && transport.expectedCompany!=outbox.companyId)) _fail('scope_mismatch');
    final since=await cursor();
    final page=await transport.pull(outbox.companyId,since,limit:limit);
    return applyPage(since,page,limit:limit,applyOperational:applyOperational);
  }
}
