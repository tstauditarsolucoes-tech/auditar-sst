import 'dart:typed_data';
import 'neon_sync_transport_v1.dart';
// Browser must supply the selected signature bytes explicitly; never fetch
// a local path or an untrusted URL from a stored inspection.
Future<Map<String,Uint8List>> readOriginalInspectionSignatures(Map<String,Object?> row)async{
 for(final role in const ['technician','responsible']){
  final value=row[role+'_signature_path'];
  if(value is String&&value.trim().isNotEmpty)throw const CentralSyncException('private_file_requires_upload');
 }
 return {};
}
