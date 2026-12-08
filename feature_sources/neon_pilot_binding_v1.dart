// Auditar SST: pilot-only scoped operational database binding.
// The caller creates a private database with the reviewed schema and owns it.
// This does not open, copy, or migrate the installed application's database.
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_operational_sync_v1.dart';
import 'neon_core_sqlite_adapter_v1.dart';

const _business = <String>{
  'companies','worksites','sectors','workers','inspections','answers',
  'non_conformities','action_plans',
};
const _aux = <String>{
  'neon_binding_v1','neon_operational_scope_v1','neon_cursor_v1',
  'neon_remote_v1','neon_pending_v1','neon_batch_v1','neon_known_v1',
};
Never _fail(String code) => throw CentralSyncException(code);

class NeonPilotBinding {
  static final _attached = <Database>{};
  final NeonDeviceAuth _auth;
  final NeonOperationalSync _sync;
  final DeviceProfile _profile;
  final String companyId;
  bool _closed = false;
  bool _refreshing = false;
  NeonPilotBinding._(this._auth,this._sync,this._profile,this.companyId);

  /// A new database must contain only the eight reviewed, empty tables.
  /// A previously bound database may be reopened by the same identity only.
  /// No automatic history enrollment; database ownership remains with caller.
  static Future<NeonPilotBinding> attach({
    required Database db, required NeonDeviceAuth auth,
    required String companyId, required String deviceId,
    required String platform, required String Function() newOperationId,
    CentralSender? sender,
  }) async {
    if (!_attached.add(db)) _fail('pilot_already_attached');
    try {
    final profile = auth.profile;
    if (profile == null) _fail('authentication_required');
    final transport = auth.transportFor(companyId,sender:sender);
    final outbox = NeonOutbox(db,account:profile.account,companyId:companyId,
      epoch:auth.epoch,deviceId:deviceId,platform:platform,newOperationId:newOperationId);
    final adapter = NeonCoreSqliteAdapter(companyId);
    // No business writes or network calls are made while binding.
    await db.transaction((tx) async {
      final names = (await tx.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"
      )).map((r)=>r['name'] as String).toSet();
      if (!names.containsAll(_business) || names.difference({..._business,..._aux}).isNotEmpty) {
        _fail('pilot_schema_required');
      }
      await adapter.validateSchema(tx);
      if (names.contains('neon_binding_v1')) {
        final rows = await tx.query('neon_binding_v1');
        if (rows.length != 1 || rows.single['scope'] != outbox.scope ||
            rows.single['device_id'] != deviceId || rows.single['platform'] != platform) {
          _fail('scope_mismatch');
        }
      } else {
        if (names.intersection(_aux).isNotEmpty) _fail('pilot_database_not_empty');
        for (final table in _business) {
          if ((await tx.query(table,limit:1)).isNotEmpty) _fail('pilot_database_not_empty');
        }
        await tx.execute('CREATE TABLE neon_binding_v1(scope TEXT PRIMARY KEY, device_id TEXT NOT NULL, platform TEXT NOT NULL)');
        await tx.insert('neon_binding_v1',{'scope':outbox.scope,'device_id':deviceId,'platform':platform});
      }
    });
    if (!identical(auth.profile,profile)) _fail('session_changed');
    final sync = NeonOperationalSync(outbox:outbox,transport:transport,
      writeLocal:adapter.write,writeRemote:adapter.write);
    await sync.initialize();
    final result = NeonPilotBinding._(auth,sync,profile,companyId);
    try { await result._verifySession(); } catch (_) { await sync.close(); rethrow; }
    return result;
    } catch (_) { _attached.remove(db); rethrow; }
  }

  void _check() {
    if (_closed) _fail('session_closed');
    final current = _auth.profile;
    if (current == null || current.account != _profile.account ||
        !current.companies.any((c)=>c.id==companyId)) _fail('forbidden');
    // Check the original transport session's generation and token via its
    // provider before each edit (below). No automatic offline login.
  }

  Future<void> _verifySession() async {
    _check();
    if (await _sync.transport.token() == null) _fail('authentication_required');
    _check();
  }

  Future<void> recordEdit(Map<String,dynamic> change) async {
    await _verifySession();
    await _sync.recordEdit(change);
  }

  /// Save a complete explicit inspection form in one SQLite transaction.
  Future<void> recordEdits(List<Map<String,dynamic>> changes) async {
    await _verifySession();
    await _sync.recordEdits(changes);
  }

  /// Revalidate membership before each bounded network synchronization.
  /// An authentication failure closes this binding; connection errors may be retried.
  Future<Map<String,int>> synchronize() async {
    if (_refreshing) _fail('authentication_busy');
    _refreshing = true;
    try {
      await _verifySession();
      await _auth.refreshProfile();
      await _verifySession();
      return await _sync.synchronize();
    } on CentralSyncException catch (e) {
      if (const ['authentication_required','forbidden','epoch_mismatch','invalid_profile',
          'invalid_token','session_closed','session_changed'].contains(e.code)) {
        await close();
      }
      rethrow;
    } finally { _refreshing = false; }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try { await _sync.close(); } finally { _attached.remove(_sync.outbox.db); }
  }
}
