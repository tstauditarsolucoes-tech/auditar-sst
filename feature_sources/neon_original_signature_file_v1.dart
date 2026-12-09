// Explicit local signature selection only; never enumerate directories.
import 'dart:io';
import 'dart:typed_data';
import 'neon_media_queue_v1.dart';
import 'neon_sync_transport_v1.dart';
Future<Uint8List> readOriginalSignatureFile(String path,List<Directory> allowedRoots)async{
 if(path.trim().isEmpty||path.contains('\u0000')||!File(path).isAbsolute)throw const CentralSyncException('invalid_scope');
 final file=File(path);
 final canonical=await file.resolveSymbolicLinks();
 String compare(String s)=>Platform.isWindows?s.toLowerCase():s;
 final target=compare(canonical);
 var allowed=false;
 for(final root in allowedRoots){
  if(!await root.exists())continue;
  final resolved=compare(await root.resolveSymbolicLinks());
  final prefix=resolved.endsWith(Platform.pathSeparator)?resolved:resolved+Platform.pathSeparator;
  if(target.startsWith(prefix)){allowed=true;break;}
 }
 if(!allowed||!RegExp(r'\.(png|jpe?g)$',caseSensitive:false).hasMatch(canonical))throw const CentralSyncException('invalid_scope');
 final source=File(canonical);
 final length=await source.length();
 if(length<4||length>maxMediaBytes)throw const CentralSyncException('invalid_size');
 final bytes=BytesBuilder(copy:false);
 await for(final chunk in source.openRead()){
  if(bytes.length+chunk.length>maxMediaBytes)throw const CentralSyncException('invalid_size');
  bytes.add(chunk);
 }
 final result=bytes.takeBytes();
 if(result.length!=length)throw const CentralSyncException('media_integrity_error');
 return result;
}
