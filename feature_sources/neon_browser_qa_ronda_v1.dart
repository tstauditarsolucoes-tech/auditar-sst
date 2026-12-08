// Browser-only synthetic QA binding for the original two-photo Ronda.
// Separate database, no legacy scan, no public links, no automatic uploads.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'neon_device_auth_v1.dart';
import 'neon_browser_transport_v1.dart';
import 'neon_media_queue_v1.dart';
import 'neon_original_ronda_photos_v1.dart';
import 'neon_sync_transport_v1.dart';

class NeonBrowserQaRonda {
  final Database _db;
  final NeonMediaQueue _queue;
  final String companyId;
  bool _closed=false;
  NeonBrowserQaRonda._(this._db,this._queue,this.companyId);
  static Future<NeonBrowserQaRonda> open({
    required NeonDeviceAuth auth, required NeonBrowserTransport browser,
    required String companyId,required String deviceId,required bool syntheticOnly,
  })async{
    final p=auth.profile;
    if(!syntheticOnly||p==null||!p.account.startsWith('qa-')||
       !auth.epoch.startsWith('sst-qa-')||auth.origin.origin!=browser.origin.origin||
       deviceId.isEmpty||deviceId.length>200||
       !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(companyId)||
       !p.companies.any((c)=>c.id==companyId)){
      throw const CentralSyncException('qa_scope_required');
    }
    final key=sha256.convert(utf8.encode(jsonEncode([p.account,companyId,auth.epoch,deviceId]))).toString();
    final db=await databaseFactoryFfiWeb.openDatabase('auditar-sst-web-ronda-qa-$key.db',options:OpenDatabaseOptions(singleInstance:false));
    try{
      final queue=await NeonMediaQueue.attach(db:db,auth:auth,companyId:companyId,
        sender:(origin,token,item)async{
          if(origin.origin!=browser.origin.origin||item.companyId!=companyId||
             item.kind!='photo'||!item.recordId.startsWith('ronda-')){
            throw const CentralSyncException('scope_mismatch');
          }
          return browser.uploadRondaPhoto(token,companyId:companyId,
            recordId:item.recordId.substring(6),assetId:item.assetId,epoch:auth.epoch,
            mime:item.mime,checksum:item.checksum,bytes:item.bytes);
        });
      return NeonBrowserQaRonda._(db,queue,companyId);
    }catch(_){await db.close();rethrow;}
  }
  void _check(){if(_closed)throw const CentralSyncException('session_closed');}
  Future<List<Map<String,dynamic>>> stage({required String recordId,required Map<int,Uint8List> selected})async{
    _check();
    final photos=NeonOriginalRondaPhotos(companyId:companyId,recordId:recordId,selected:selected);
    await photos.enqueue(_queue);
    _check();
    return photos.manifest;
  }
  Future<int> pendingCount(){_check();return _queue.pendingCount();}
  // Explicit QA action only. Server must have accepted the corresponding
  // Ronda manifest first; the API independently verifies its exact metadata.
  Future<bool> sendOnce(){_check();return _queue.sendOnce();}
  Future<void> close()async{
    if(_closed)return;
    _closed=true;
    try{await _queue.close();}finally{await _db.close();}
  }
}
