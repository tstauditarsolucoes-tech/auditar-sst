// Auditar SST: transaction bridge for reviewed operational adapters.
// This service must be instantiated only for a verified account and company.
// It never starts legacy sync, scans historical records or modifies schemas.
import 'dart:async';
import 'dart:convert';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_inbox_v1.dart';

typedef LocalRecordWriter = Future<void> Function(
  Transaction tx, Map<String,dynamic> change);

class NeonOperationalSync {
  final NeonOutbox outbox;
  final NeonSyncTransport transport;
  final LocalRecordWriter writeLocal;
  final RemoteRecordWriter writeRemote;
  final NeonInbox inbox;
  Future<Map<String,int>>? _active;
  bool _closed=false, _ready=false;
  final _edits=<Future<void>>{};

  NeonOperationalSync({required this.outbox,required this.transport,
    required this.writeLocal,required this.writeRemote}) : inbox=NeonInbox(outbox) {
    if(transport.expectedAccount!=outbox.account ||
        transport.expectedEpoch!=outbox.epoch ||
        (transport.expectedCompany!=null && transport.expectedCompany!=outbox.companyId)) {
      throw const CentralSyncException('scope_mismatch');
    }
  }
  Future<void> initialize() async {
    if(_closed) throw const CentralSyncException('session_closed');
    await inbox.initialize();
    await outbox.db.transaction((tx) async {
      await tx.execute('CREATE TABLE IF NOT EXISTS neon_operational_scope_v1(scope TEXT PRIMARY KEY)');
      final exists=await tx.query('neon_operational_scope_v1',where:'scope=?',whereArgs:[outbox.scope]);
      if(exists.isEmpty) {
        // An old mirror-only preview may have advanced its cursor without
        // writing business tables. Do not silently skip those records.
        for(final table in ['neon_cursor_v1','neon_remote_v1','neon_pending_v1','neon_batch_v1','neon_known_v1']) {
          if((await tx.query(table,where:'scope=?',whereArgs:[outbox.scope],limit:1)).isNotEmpty) {
            throw const CentralSyncException('operational_bootstrap_required');
          }
        }
        await tx.insert('neon_operational_scope_v1',{'scope':outbox.scope});
      }
    });
    if(_closed) throw const CentralSyncException('session_closed');
    _ready=true;
  }

  void _checkOpen(){
    if(_closed) throw const CentralSyncException('session_closed');
    if(!_ready) throw const CentralSyncException('not_initialized');
  }

  /// The reviewed business adapter writes a new/edited record and its outbox
  /// row atomically. No legacy queue or automatic enrollment is used.
  Future<void> recordEdit(Map<String,dynamic> change) {
    return recordEdits([change]);
  }

  /// One explicit form submission commits all reviewed records and queue rows.
  /// Callers provide parents before children. No scan of historical records.
  Future<void> recordEdits(List<Map<String,dynamic>> changes) {
    _checkOpen();
    if(changes.isEmpty||changes.length>250)throw const CentralSyncException('invalid_edit_group');
    final frozen=(jsonDecode(jsonEncode(changes)) as List).cast<Map<String,dynamic>>();
    final keys=<String>{};
    if(frozen.any((r)=>!keys.add(jsonEncode([r['table'],r['id']]))))throw const CentralSyncException('duplicate_edit');
    late final Future<void> edit;
    edit=outbox.db.transaction((tx) async {
      _checkOpen();
      for(final row in frozen){
        _checkOpen();
        await outbox.enqueueInTransaction(tx,row);
        await writeLocal(tx,Map.unmodifiable(row));
      }
      _checkOpen();
    }).whenComplete(()=>_edits.remove(edit));
    _edits.add(edit);
    return edit;
  }

  /// A bounded round. Replay the exact uncertain write before receiving.
  /// Concurrent callers of this instance share the same operation.
  Future<Map<String,int>> synchronize({int maxBatches=4,int maxPages=4}) {
    _checkOpen();
    if(maxBatches<1 || maxBatches>10 || maxPages<1 || maxPages>10) {
      throw const CentralSyncException('invalid_round_limit');
    }
    final existing=_active;
    if(existing!=null) return existing;
    late final Future<Map<String,int>> run;
    run=_round(maxBatches,maxPages).whenComplete((){
      if(identical(_active,run)) _active=null;
    });
    _active=run;
    return run;
  }

  Future<Map<String,int>> _round(int maxBatches,int maxPages) async {
    var sent=0,applied=0,conflicts=0,skipped=0;
    for(var n=0;n<maxBatches;n++){
      _checkOpen();
      if(!await outbox.sendOnce(transport)) break;
      sent++;
    }
    for(var n=0;n<maxPages;n++){
      _checkOpen();
      final before=await inbox.cursor();
      final result=await inbox.receiveOnce(transport,applyOperational:(tx,row)async{
        _checkOpen();
        await writeRemote(tx,row);
        _checkOpen();
      });
      applied+=result['applied']!;
      conflicts+=result['conflicts']!;
      skipped+=result['skipped']!;
      if(result['cursor']==before) break;
    }
    return {'sentBatches':sent,'applied':applied,'conflicts':conflicts,
      'skipped':skipped,'cursor':await inbox.cursor()};
  }

  /// Prevent new work; await the currently running operation before changing
  /// account, closing its private database or releasing its session.
  Future<void> close() async {
    _closed=true;
    try{await _active;}catch(_){/* caller receives the original failure */}
    await Future.wait(_edits.toList().map((edit) async {try{await edit;}catch(_){} }));
  }
}
