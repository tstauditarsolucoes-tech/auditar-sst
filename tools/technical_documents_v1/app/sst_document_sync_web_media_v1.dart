// Web: fotos e assinatura dos relatórios de campo ficam no armazenamento do
// navegador (mesma tabela e limites dos relatórios Web originais).
import 'dart:typed_data';
import '../database.dart';
import 'sst_field_web_media_v1.dart';

Future<Uint8List?> sstDocWebMediaRead(String user,String company,String kind,String ref)async{
  try{
    final db=await AppDatabase.instance.database;
    return await SstFieldWebMediaStore(user,company,kind).read(db,ref);
  }catch(_){return null;}
}
Future<String?> sstDocWebMediaStore(String user,String company,String kind,Uint8List bytes)async{
  final db=await AppDatabase.instance.database;
  return SstFieldWebMediaStore(user,company,kind).save(db,bytes);
}
Future<bool> sstDocWebMediaExists(String user,String company,String kind,String ref)async=>
  await sstDocWebMediaRead(user,company,kind,ref)!=null;
