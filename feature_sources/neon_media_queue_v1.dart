// Auditar SST — isolated durable media queue for homologation.
// Caller must supply a dedicated private database (not the legacy database),
// protect the file at rest, and implement an authenticated server adapter.
// No automatic scan, legacy import, public URLs, or background scheduler.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';

const maxMediaBytes=3*1024*1024;
const maxPendingMediaBytes=30*1024*1024;
const _types=<String,Set<String>>{
 'photo':{'image/jpeg','image/png','image/webp'},
 'signature':{'image/png','image/jpeg'},
 'pdf':{'application/pdf'},
};
final _uuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
final _id=RegExp(r'^[A-Za-z0-9_-]{1,120}$');
Never _fail(String code)=>throw CentralSyncException(code);

class NeonMediaItem {
 final String companyId,recordId,assetId,kind,mime,checksum;
 final Uint8List _bytes;
 NeonMediaItem._(this.companyId,this.recordId,this.assetId,this.kind,this.mime,this.checksum,this._bytes);
 factory NeonMediaItem.inspectionSignature({required String companyId,required String recordId,
  required String assetId,required String mime,required Uint8List bytes}){
  if(!_uuid.hasMatch(companyId)||!_id.hasMatch(recordId)||recordId.startsWith('ronda-')||!_uuid.hasMatch(assetId))_fail('invalid_scope');
  final copy=Uint8List.fromList(bytes);
  if(copy.length<4||copy.length>maxMediaBytes)_fail('invalid_size');
  final png=copy.length>=8&&[137,80,78,71,13,10,26,10].asMap().entries.every((e)=>copy[e.key]==e.value);
  final jpeg=copy[0]==255&&copy[1]==216&&copy[2]==255&&copy[copy.length-2]==255&&copy.last==217;
  if(!((mime=='image/png'&&png)||(mime=='image/jpeg'&&jpeg)))_fail('invalid_media');
  return NeonMediaItem._(companyId,recordId,assetId,'signature',mime,sha256.convert(copy).toString(),copy);
 }
 Uint8List get bytes=>Uint8List.fromList(_bytes);
 Map<String,Object> get metadata=>{'companyId':companyId,'recordId':recordId,
  'assetId':assetId,'kind':kind,'mime':mime,'size':_bytes.length,'sha256':checksum};
}
/// Must send only to the trusted Central origin using the supplied bearer.
/// The server must independently authorize the record and return the private
/// media contract's asset metadata. No actual HTTP endpoint is assumed here.
typedef NeonMediaSender=Future<CentralResponse> Function(Uri origin,String token,NeonMediaItem item);

class NeonMediaQueue {
 static final _attached=<Database>{};
 final Database _db;
 final NeonDeviceAuth _auth;
 final NeonSyncTransport _transport;
 final NeonMediaSender _sender;
 final String companyId;
 bool _closed=false;
 Future<void>? _active;
 NeonMediaQueue._(this._db,this._auth,this._transport,this._sender,this.companyId);

 static Future<NeonMediaQueue> attach({required Database db,required NeonDeviceAuth auth,
  required String companyId,required NeonMediaSender sender})async{
  if(!_attached.add(db))_fail('media_already_attached');
  try{
   if(!_uuid.hasMatch(companyId))_fail('invalid_scope');
   final transport=auth.transportFor(companyId);
   final scope=jsonEncode([transport.expectedAccount,companyId,transport.expectedEpoch]);
   final q=NeonMediaQueue._(db,auth,transport,sender,companyId);
   await q._token();
   await db.transaction((tx)async{
    final names=(await tx.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"))
     .map((r)=>r['name'] as String).toSet();
    if(names.isEmpty){
     await tx.execute('CREATE TABLE neon_media_scope_v1(scope TEXT PRIMARY KEY)');
     await tx.insert('neon_media_scope_v1',{'scope':scope});
     await tx.execute('''CREATE TABLE neon_media_queue_v1(
      asset_id TEXT PRIMARY KEY, record_id TEXT NOT NULL, kind TEXT NOT NULL,
      mime TEXT NOT NULL, checksum TEXT NOT NULL, size INTEGER NOT NULL,
      data BLOB, state TEXT NOT NULL CHECK(state IN ('pending','confirmed')),
      CHECK((state='pending' AND data IS NOT NULL) OR (state='confirmed' AND data IS NULL))
     )''');
    }else{
     if(names.length!=2||!names.containsAll({'neon_media_scope_v1','neon_media_queue_v1'}))_fail('media_private_database_required');
     final rows=await tx.query('neon_media_scope_v1');
     if(rows.length!=1||rows.single['scope']!=scope)_fail('scope_mismatch');
    }
   });
   await q._token();
   return q;
  }catch(_){_attached.remove(db);rethrow;}
 }

 Future<String> _token()async{
  if(_closed)_fail('session_closed');
  final token=await _transport.token();
  if(_closed)_fail('session_closed');
  if(token==null)_fail('authentication_required');
  return token;
 }
 Future<T> _run<T>(Future<T> Function() operation){
  if(_closed)_fail('session_closed');
  if(_active!=null)_fail('media_busy');
  late final Future<T> run;
  run=Future<T>.sync(operation);
  final done=run.then<void>((_) {},onError:(Object _,StackTrace __){});
  _active=done;
  return run.whenComplete((){if(identical(_active,done))_active=null;});
 }
 bool _magic(String mime,Uint8List bytes){
  bool prefix(List<int> p)=>bytes.length>=p.length&&List.generate(p.length,(i)=>bytes[i]==p[i]).every((v)=>v);
  if(mime=='image/jpeg')return bytes.length>=4&&prefix([255,216,255]);
  if(mime=='image/png')return prefix([137,80,78,71,13,10,26,10]);
  if(mime=='application/pdf')return prefix([37,80,68,70,45]);
  return mime=='image/webp'&&bytes.length>=12&&prefix([82,73,70,70])&&
   bytes[8]==87&&bytes[9]==69&&bytes[10]==66&&bytes[11]==80;
 }
 Future<void> enqueue({required String recordId,required String assetId,
  required String kind,required String mime,required Uint8List bytes}) {
  if(!_id.hasMatch(recordId)||!_uuid.hasMatch(assetId))_fail('invalid_scope');
  if(bytes.isEmpty||bytes.length>maxMediaBytes)_fail('invalid_size');
  final copy=Uint8List.fromList(bytes);
  if(!(_types[kind]?.contains(mime)??false)||!_magic(mime,copy))_fail('invalid_media');
  final checksum=sha256.convert(copy).toString();
  return _run(()async{
   await _token();
   await _db.transaction((tx)async{
    final old=await tx.query('neon_media_queue_v1',where:'asset_id=?',whereArgs:[assetId]);
    if(old.isNotEmpty){
     final r=old.single;
     if(r['record_id']!=recordId||r['kind']!=kind||r['mime']!=mime||r['checksum']!=checksum||r['size']!=copy.length)_fail('asset_conflict');
     return;
    }
    final size=(await tx.rawQuery("SELECT COALESCE(SUM(size),0) AS total FROM neon_media_queue_v1 WHERE state='pending'")).single['total'] as int;
    if(size+copy.length>maxPendingMediaBytes)_fail('media_queue_full');
    await tx.insert('neon_media_queue_v1',{'asset_id':assetId,'record_id':recordId,
     'kind':kind,'mime':mime,'checksum':checksum,'size':copy.length,'data':copy,'state':'pending'});
    await _token();
   });
  });
 }
 /// Retrieve a single explicitly selected pending evidence copy. Never scan
 /// other records or release the queued bytes before server confirmation.
 Future<Uint8List?> pendingEvidence({required String recordId,required String assetId,
  required String mime,required String checksum,required int size})=>_run(()async{
  await _token();
  if(!_id.hasMatch(recordId)||!_uuid.hasMatch(assetId)||size<4||size>maxMediaBytes||
     !RegExp(r'^[0-9a-f]{64}$').hasMatch(checksum))_fail('invalid_scope');
  final rows=await _db.query('neon_media_queue_v1',where:'asset_id=?',whereArgs:[assetId],limit:1);
  await _token();
  if(rows.isEmpty)return null;
  final row=rows.single;
  if(row['record_id']!=recordId||row['kind']!='photo'||row['mime']!=mime||
     row['checksum']!=checksum||row['size']!=size)_fail('media_integrity_error');
  if(row['state']=='confirmed')return null;
  final bytes=row['data'];
  if(bytes is! Uint8List||bytes.length!=size||sha256.convert(bytes).toString()!=checksum)_fail('media_integrity_error');
  return Uint8List.fromList(bytes);
 });
 Future<int> pendingCount()=>_run(()async{
  await _token();
  return (await _db.rawQuery("SELECT COUNT(*) AS total FROM neon_media_queue_v1 WHERE state='pending'")).single['total'] as int;
 });
 Future<bool> sendOnce({Future<bool> Function(NeonMediaItem)? parentAccepted})=>_run(()async{
  await _token();
  await _auth.refreshProfile();
  final token=await _token();
  final rows=await _db.query('neon_media_queue_v1',where:"state='pending'",orderBy:'rowid',limit:1);
  if(rows.isEmpty)return false;
  final row=rows.single;
  final bytes=row['data'];
  if(bytes is! Uint8List||bytes.length!=row['size']||sha256.convert(bytes).toString()!=row['checksum'])_fail('media_integrity_error');
  final item=NeonMediaItem._(companyId,row['record_id'] as String,row['asset_id'] as String,
   row['kind'] as String,row['mime'] as String,row['checksum'] as String,bytes);
  // For Ronda only, callers may bind the structured outbox acknowledgement.
  // The server independently verifies the exact parent and asset manifest.
  if(parentAccepted!=null&&!await parentAccepted(item))return false;
  await _token();
  final CentralResponse response;
  try{response=await _sender(_transport.origin,token,item).timeout(const Duration(seconds:45));}
  on CentralSyncException{rethrow;}catch(_){_fail('connection_unavailable');}
  if(response.status!=200&&response.status!=201)_fail(switch(response.status){
   401=>'authentication_required',403=>'forbidden',409=>'asset_conflict',_=>'media_send_failed'});
  try{
   final decoded=jsonDecode(response.body);
   if(decoded is! Map||decoded['ok']!=true||decoded['asset'] is! Map)_fail('invalid_media_ack');
   final receipt=decoded['asset'] as Map;
   for(final e in item.metadata.entries){if(receipt[e.key]!=e.value)_fail('invalid_media_ack');}
  }on CentralSyncException{rethrow;}catch(_){_fail('invalid_media_ack');}
  await _token();
  await _db.transaction((tx)async{
   await _token();
   final count=await tx.update('neon_media_queue_v1',{'state':'confirmed','data':null},
    where:"asset_id=? AND checksum=? AND state='pending'",whereArgs:[item.assetId,item.checksum]);
   if(count!=1)_fail('media_ack_conflict');
   await _token();
  });
  return true;
 });
 Future<void> close()async{
  if(_closed)return;
  _closed=true;
  try{await _active;}finally{_attached.remove(_db);}
 }
}
