import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'neon_original_signature_file_v1.dart';
Future<Map<String,Uint8List>> readOriginalInspectionSignatures(Map<String,Object?> row)async{
 final paths=<String,String>{};
 for(final role in const ['technician','responsible']){
  final value=row[role+'_signature_path'];
  if(value is String&&value.trim().isNotEmpty)paths[role]=value;
 }
 if(paths.isEmpty)return {};
 final roots=[await getApplicationDocumentsDirectory(),await getApplicationSupportDirectory()];
 final result=<String,Uint8List>{};
 for(final entry in paths.entries){
  result[entry.key]=await readOriginalSignatureFile(entry.value,roots);
 }
 return result;
}
