// Original Ronda two-photo adapter, explicit selected record only.
// No filesystem scan, public URL, old queue import, or photo deletion.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'neon_media_queue_v1.dart';
import 'neon_sync_transport_v1.dart';

final _uuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
Never _fail(String code)=>throw CentralSyncException(code);
class RondaPhoto {
 final int slot;
 final String assetId,mime,checksum;
 final Uint8List _bytes;
 RondaPhoto._(this.slot,this.assetId,this.mime,this.checksum,this._bytes);
 Uint8List get bytes=>Uint8List.fromList(_bytes);
 Map<String,dynamic> get reference=>{'slot':slot,'assetId':assetId,'sha256':checksum,'mime':mime,'size':_bytes.length};
}
class NeonOriginalRondaPhotos {
 final String companyId,recordId;
 final List<RondaPhoto> photos;
 NeonOriginalRondaPhotos._(this.companyId,this.recordId,List<RondaPhoto> p):photos=List.unmodifiable(p);
 // Reserve a media record namespace distinct from conventional inspection IDs.
 String get mediaRecordId=>'ronda-'+recordId;
 factory NeonOriginalRondaPhotos({required String companyId,required String recordId,required Map<int,Uint8List> selected}){
  if(!_uuid.hasMatch(companyId)||!_uuid.hasMatch(recordId)||selected.isEmpty||selected.length>2||selected.keys.any((s)=>s!=1&&s!=2))_fail('invalid_scope');
  final photos=<RondaPhoto>[];
  for(final slot in selected.keys.toList()..sort()){
   final b=Uint8List.fromList(selected[slot]!);
   if(b.length<4||b.length>maxMediaBytes)_fail('invalid_size');
   final String mime;
   if(b[0]==255&&b[1]==216&&b[2]==255&&b[b.length-2]==255&&b.last==217){mime='image/jpeg';}
   else if(b.length>=8&&[137,80,78,71,13,10,26,10].asMap().entries.every((e)=>b[e.key]==e.value)){mime='image/png';}
   else{_fail('invalid_media');}
   final checksum=sha256.convert(b).toString();
   // Deterministic RFC 9562 custom UUIDv8. Same bytes in same slot retry same ID;
   // changed photo gets a new ID and cannot overwrite the immutable asset.
   final h=sha256.convert(utf8.encode(jsonEncode(['auditar-ronda-photo-v1',companyId,recordId,slot,checksum]))).bytes.take(16).toList();
   h[6]=(h[6]&15)|128;h[8]=(h[8]&63)|128;
   final x=h.map((n)=>n.toRadixString(16).padLeft(2,'0')).join();
   final asset=[x.substring(0,8),x.substring(8,12),x.substring(12,16),x.substring(16,20),x.substring(20)].join('-');
   photos.add(RondaPhoto._(slot,asset,mime,checksum,b));
  }
  return NeonOriginalRondaPhotos._(companyId,recordId,photos);
 }
 List<Map<String,dynamic>> get manifest=>photos.map((p)=>p.reference).toList(growable:false);
 // Store images first in the isolated queue. If the second enqueue fails,
 // retry with the same photo IDs. Never delete either local source photo.
 // Caller publishes the reviewed record manifest before sending queue bytes.
 Future<void> enqueue(NeonMediaQueue queue)async{
  if(queue.companyId!=companyId)_fail('scope_mismatch');
  for(final p in photos){
   await queue.enqueue(recordId:mediaRecordId,assetId:p.assetId,kind:'photo',mime:p.mime,bytes:p.bytes);
  }
 }
}
