// Browser QA storage boundary. Reuses the original transactional sync layer.
// Only synthetic records on an isolated test origin until privacy, offline
// authorization, retention and browser eviction recovery are validated.
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_inbox_v1.dart';
import 'neon_sync_transport_v1.dart';

class NeonBrowserQaStore {
  final Database db;
  final NeonOutbox outbox;
  final NeonInbox inbox;
  bool _closed=false;
  NeonBrowserQaStore._(this.db,this.outbox):inbox=NeonInbox(outbox);
  static Future<NeonBrowserQaStore> open({
    required String account,required String companyId,required String epoch,
    required String deviceId,required String Function() newOperationId,
    required bool syntheticOnly,DatabaseFactory? factory,
  })async{
    if(!syntheticOnly||!account.startsWith('qa-')||!epoch.startsWith('sst-qa-')||
       account.length>100||!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(companyId)||
       !RegExp(r'^[A-Za-z0-9_-]{16,100}$').hasMatch(epoch)||
       deviceId.isEmpty||deviceId.length>200)throw const CentralSyncException('qa_scope_required');
    // Store identity/epoch in the database name, not tokens or email.
    final key=sha256.convert(utf8.encode(jsonEncode([account,companyId,epoch,deviceId]))).toString();
    final selected=factory??databaseFactoryFfiWeb;
    final db=await selected.openDatabase('auditar-sst-web-qa-$key.db',options:OpenDatabaseOptions(singleInstance:false));
    try{
      final outbox=NeonOutbox(db,account:account,companyId:companyId,epoch:epoch,
        deviceId:deviceId,platform:'web',newOperationId:newOperationId);
      final result=NeonBrowserQaStore._(db,outbox);
      await result.inbox.initialize();
      return result;
    }catch(_){await db.close();rethrow;}
  }
  void _check(){if(_closed)throw const CentralSyncException('session_closed');}
  Future<int> cursor(){_check();return inbox.cursor();}
  Future<void> saveSynthetic(Map<String,dynamic> row){_check();return outbox.enqueue(row);}
  Future<List<Map<String,Object?>>> remoteRecords(){_check();return inbox.remoteRecords();}
  Future<void> close()async{if(_closed)return;_closed=true;await db.close();}
}
