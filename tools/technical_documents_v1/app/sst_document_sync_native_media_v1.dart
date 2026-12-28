// Android e Windows: as fotos usam arquivos; não há armazenamento do navegador.
import 'dart:typed_data';

Future<Uint8List?> sstDocWebMediaRead(String user,String company,String kind,String ref)async=>null;
Future<String?> sstDocWebMediaStore(String user,String company,String kind,Uint8List bytes)async=>null;
Future<bool> sstDocWebMediaExists(String user,String company,String kind,String ref)async=>false;
