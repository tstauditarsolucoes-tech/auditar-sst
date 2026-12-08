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
  bool _closed=false;

  NeonOperationalSync({required this.outbox,required this.transport,
    required this.writeLocal,required this.writeRemote}) : inbox=NeonInbox(outbox) {
    if(transport.expectedAccount!=outbox.account ||
        transport.expectedEpoch!=outbox.epoch) {
      throw const CentralSyncException('scope_mismatch');
    }
  }
  Future<void> initialize()=>inbox.initialize();

  void _checkOpen(){
    if(_closed) throw const CentralSyncException('session_closed');
  }

  /// The reviewed business adapter writes a new/edited record and its outbox
  /// row atomically. No legacy queue or automatic enrollment is used.
  Future<void> recordEdit(Map<String,dynamic> change) async {
    _checkOpen();
    final frozen=jsonDecode(jsonEncode(change)) as Map<String,dynamic>;
    await outbox.db.transaction((tx) async {
      _checkOpen();
      await outbox.enqueueInTransaction(tx,frozen);
      await writeLocal(tx,Map.unmodifiable(frozen));
      _checkOpen();
    });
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
  }
}
