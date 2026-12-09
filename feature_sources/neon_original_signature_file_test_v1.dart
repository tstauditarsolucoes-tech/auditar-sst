import 'dart:io';
import 'dart:typed_data';
import 'neon_original_signature_file_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_media_queue_v1.dart';
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() f,String code)async{
 try{await f();}on CentralSyncException catch(e){check(e.code==code,'expected '+code);return;}
 throw StateError('expected '+code);
}
Future<void> main()async{
 final tmp=await Directory.systemTemp.createTemp('sst-signature-reader-');
 try{
  final root=await Directory('${tmp.path}/allowed').create();
  final outside=await Directory('${tmp.path}/allowed-other').create();
  final png=Uint8List.fromList([137,80,78,71,13,10,26,10,1]);
  final good=await File('${root.path}/sig.png').writeAsBytes(png);
  final other=await File('${outside.path}/sig.png').writeAsBytes(png);
  check((await readOriginalSignatureFile(good.path,[root])).last==1,'selected signature');
  await fails(()async{await readOriginalSignatureFile(other.path,[root]);},'invalid_scope');
  await fails(()async{await readOriginalSignatureFile('relative.png',[root]);},'invalid_scope');
  if(!Platform.isWindows){
   final link=await Link('${root.path}/link.png').create(other.path);
   await fails(()async{await readOriginalSignatureFile(link.path,[root]);},'invalid_scope');
  }
  final large=await File('${root.path}/large.png').writeAsBytes(Uint8List(maxMediaBytes+1));
  await fails(()async{await readOriginalSignatureFile(large.path,[root]);},'invalid_size');
 }finally{await tmp.delete(recursive:true);}
 print('NEON_ORIGINAL_SIGNATURE_FILE_QA_OK');
}
