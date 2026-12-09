// Original inspection signature staging for isolated QA, explicit selection only.
// No legacy path scan, replacement of original signatures or production upload.
// Caller must persist the manifest and verify parent acknowledgement before sending.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'neon_media_queue_v1.dart';
import 'neon_sync_transport_v1.dart';
final _uuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
final _record=RegExp(r'^[A-Za-z0-9_-]{1,120}$');
Never _fail(String code)=>throw CentralSyncException(code);
String _assetId(String companyId,String recordId,String role,String checksum){
 final h=sha256.convert(utf8.encode(jsonEncode(['auditar-inspection-signature-v1',companyId,recordId,role,checksum]))).bytes.take(16).toList();
 h[6]=(h[6]&15)|128;h[8]=(h[8]&63)|128;
 final x=h.map((n)=>n.toRadixString(16).padLeft(2,'0')).join();
 return [x.substring(0,8),x.substring(8,12),x.substring(12,16),x.substring(16,20),x.substring(20)].join('-');
}
List<Map<String,dynamic>> decodeInspectionSignatureManifest(String companyId,String recordId,Object? encoded){
 if(!_uuid.hasMatch(companyId)||!_record.hasMatch(recordId)||recordId.startsWith('ronda-')||
    encoded is! String||encoded.length>2048)_fail('invalid_signature_manifest');
 dynamic raw;
 try{raw=jsonDecode(encoded);}catch(_){_fail('invalid_signature_manifest');}
 if(raw is! List||raw.length>2)_fail('invalid_signature_manifest');
 final roles=<String>{},result=<Map<String,dynamic>>[];
 for(final m in raw){
  if(m is! Map||m.length!=5)_fail('invalid_signature_manifest');
  final role=m['role'],id=m['assetId'],mime=m['mime'],hash=m['sha256'],size=m['size'];
  if(role is! String||!const ['technician','responsible'].contains(role)||!roles.add(role)||
     hash is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)||
     id!=_assetId(companyId,recordId,role,hash)||!const ['image/png','image/jpeg'].contains(mime)||
     size is! int||size<(mime=='image/png'?8:4)||size>maxMediaBytes)_fail('invalid_signature_manifest');
  result.add({'role':role,'assetId':id,'mime':mime,'sha256':hash,'size':size});
 }
 result.sort((a,b)=>(a['role']=='technician'?0:1).compareTo(b['role']=='technician'?0:1));
 return result;
}
class OriginalInspectionSignature {
 final String role,assetId,mime,checksum;
 final Uint8List _bytes;
 OriginalInspectionSignature._(this.role,this.assetId,this.mime,this.checksum,this._bytes);
 Uint8List get bytes=>Uint8List.fromList(_bytes);
 Map<String,dynamic> get reference=>{'role':role,'assetId':assetId,'mime':mime,'sha256':checksum,'size':_bytes.length};
}
class NeonOriginalInspectionSignatures {
 final String companyId,recordId;
 final List<OriginalInspectionSignature> signatures;
 NeonOriginalInspectionSignatures._(this.companyId,this.recordId,List<OriginalInspectionSignature> entries):signatures=List.unmodifiable(entries);
 factory NeonOriginalInspectionSignatures({required String companyId,required String recordId,required Map<String,Uint8List> selected}){
  if(!_uuid.hasMatch(companyId)||!_record.hasMatch(recordId)||recordId.startsWith('ronda-')||selected.isEmpty||
     selected.keys.any((role)=>!const ['technician','responsible'].contains(role)))_fail('invalid_scope');
  final entries=<OriginalInspectionSignature>[];
  for(final role in const ['technician','responsible']){
   if(!selected.containsKey(role))continue;
   final bytes=Uint8List.fromList(selected[role]!);
   if(bytes.length<4||bytes.length>maxMediaBytes)_fail('invalid_size');
   final String mime;
   if(bytes[0]==255&&bytes[1]==216&&bytes[2]==255&&bytes[bytes.length-2]==255&&bytes.last==217){mime='image/jpeg';}
   else if(bytes.length>=8&&[137,80,78,71,13,10,26,10].asMap().entries.every((e)=>bytes[e.key]==e.value)){mime='image/png';}
   else{_fail('invalid_media');}
   final checksum=sha256.convert(bytes).toString();
   final id=_assetId(companyId,recordId,role,checksum);
   entries.add(OriginalInspectionSignature._(role,id,mime,checksum,bytes));
  }
  return NeonOriginalInspectionSignatures._(companyId,recordId,entries);
 }
 List<Map<String,dynamic>> get manifest=>signatures.map((s)=>s.reference).toList(growable:false);
 Future<void> enqueue(NeonMediaQueue queue)async{
  if(queue.companyId!=companyId)_fail('scope_mismatch');
  for(final s in signatures){
   await queue.enqueue(recordId:recordId,assetId:s.assetId,kind:'signature',mime:s.mime,bytes:s.bytes);
  }
 }
}
).hasMatch(hash)||
     id!=_assetId(companyId,recordId,role,hash)||!const ['image/png','image/jpeg'].contains(mime)||
     size is! int||size<(mime=='image/png'?8:4)||size>maxMediaBytes)_fail('invalid_signature_manifest');
  result.add({'role':role,'assetId':id,'mime':mime,'sha256':hash,'size':size});
 }
 result.sort((a,b)=>(a['role']=='technician'?0:1).compareTo(b['role']=='technician'?0:1));
 return result;
}
class OriginalInspectionSignature {
 final String role,assetId,mime,checksum;
 final Uint8List _bytes;
 OriginalInspectionSignature._(this.role,this.assetId,this.mime,this.checksum,this._bytes);
 Uint8List get bytes=>Uint8List.fromList(_bytes);
 Map<String,dynamic> get reference=>{'role':role,'assetId':assetId,'mime':mime,'sha256':checksum,'size':_bytes.length};
}
class NeonOriginalInspectionSignatures {
 final String companyId,recordId;
 final List<OriginalInspectionSignature> signatures;
 NeonOriginalInspectionSignatures._(this.companyId,this.recordId,List<OriginalInspectionSignature> entries):signatures=List.unmodifiable(entries);
 factory NeonOriginalInspectionSignatures({required String companyId,required String recordId,required Map<String,Uint8List> selected}){
  if(!_uuid.hasMatch(companyId)||!_record.hasMatch(recordId)||recordId.startsWith('ronda-')||selected.isEmpty||
     selected.keys.any((role)=>!const ['technician','responsible'].contains(role)))_fail('invalid_scope');
  final entries=<OriginalInspectionSignature>[];
  for(final role in const ['technician','responsible']){
   if(!selected.containsKey(role))continue;
   final bytes=Uint8List.fromList(selected[role]!);
   if(bytes.length<4||bytes.length>maxMediaBytes)_fail('invalid_size');
   final String mime;
   if(bytes[0]==255&&bytes[1]==216&&bytes[2]==255&&bytes[bytes.length-2]==255&&bytes.last==217){mime='image/jpeg';}
   else if(bytes.length>=8&&[137,80,78,71,13,10,26,10].asMap().entries.every((e)=>bytes[e.key]==e.value)){mime='image/png';}
   else{_fail('invalid_media');}
   final checksum=sha256.convert(bytes).toString();
   final id=_assetId(companyId,recordId,role,checksum);
   entries.add(OriginalInspectionSignature._(role,id,mime,checksum,bytes));
  }
  return NeonOriginalInspectionSignatures._(companyId,recordId,entries);
 }
 List<Map<String,dynamic>> get manifest=>signatures.map((s)=>s.reference).toList(growable:false);
 Future<void> enqueue(NeonMediaQueue queue)async{
  if(queue.companyId!=companyId)_fail('scope_mismatch');
  for(final s in signatures){
   await queue.enqueue(recordId:recordId,assetId:s.assetId,kind:'signature',mime:s.mime,bytes:s.bytes);
  }
 }
}
