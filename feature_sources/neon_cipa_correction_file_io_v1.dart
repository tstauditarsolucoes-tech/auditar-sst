import 'dart:io';
import 'package:path_provider/path_provider.dart';

Future<File> _file(String key)async{
 if(!RegExp(r'^cipa\.correction\.v1\.[a-f0-9]{64}$').hasMatch(key))throw StateError('Escopo inválido.');
 final root=await getApplicationSupportDirectory();
 final dir=Directory(root.path+Platform.pathSeparator+'cipa-private-drafts-v1');
 await dir.create(recursive:true);
 return File(dir.path+Platform.pathSeparator+key+'.enc');
}
Future<List<int>?> readDraftFile(String key)async{
 final f=await _file(key);
 if(!await f.exists())return null;
 if(await f.length()>2900000)throw StateError('Rascunho inválido.');
 return f.readAsBytes();
}
Future<void> writeDraftFile(String key,List<int> bytes)async{
 final f=await _file(key);
 final tmp=File(f.path+'.tmp');
 try{await tmp.writeAsBytes(bytes,flush:true);await tmp.rename(f.path);}
 finally{if(await tmp.exists())await tmp.delete();}
}
Future<void> removeDraftFile(String key)async{
 final f=await _file(key),tmp=File(f.path+'.tmp');
 if(await f.exists())await f.delete();
 if(await tmp.exists())await tmp.delete();
}
