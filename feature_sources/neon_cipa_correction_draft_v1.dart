import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'neon_cipa_correction_file_stub.dart' if(dart.library.io) 'neon_cipa_correction_file_io.dart' as files;

class NeonCipaCorrectionDraft {
 const NeonCipaCorrectionDraft({required this.review,required this.beforeNote,required this.afterNote,this.before,this.after});
 final String review,beforeNote,afterNote;
 final Uint8List? before,after;
 static bool _validPhoto(Uint8List? bytes)=>bytes==null||(bytes.length>=16&&bytes.length<=1048576&&bytes[0]==255&&bytes[1]==216&&bytes[2]==255&&bytes[bytes.length-2]==255&&bytes.last==217);
 List<int> encode(){
  if(!RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$').hasMatch(review)||beforeNote.length>1600||afterNote.length>1600||!_validPhoto(before)||!_validPhoto(after))throw StateError('Rascunho de fotos inválido.');
  return utf8.encode(jsonEncode({'schema':1,'review':review,'beforeNote':beforeNote,'afterNote':afterNote,'before':before==null?null:base64Encode(before!),'after':after==null?null:base64Encode(after!)}));
 }
 static NeonCipaCorrectionDraft decode(List<int> bytes){
  if(bytes.length>2890000)throw StateError('Rascunho inválido.');
  final data=jsonDecode(utf8.decode(bytes));
  if(data is! Map||data['schema']!=1||data['review'] is! String||data['beforeNote'] is! String||data['afterNote'] is! String)throw StateError('Rascunho inválido.');
  Uint8List? photo(Object? v){if(v==null)return null;if(v is! String||v.length>1398104)throw StateError('Foto inválida.');return base64Decode(v);}
  final draft=NeonCipaCorrectionDraft(review:data['review'] as String,beforeNote:data['beforeNote'] as String,afterNote:data['afterNote'] as String,before:photo(data['before']),after:photo(data['after']));
  draft.encode();return draft;
 }
}
class NeonCipaCorrectionCipher {
 static final _algorithm=AesGcm.with256bits();
 static Future<SecretKey> newKey()=>_algorithm.newSecretKey();
 static Future<List<int>> seal(String scope,SecretKey key,NeonCipaCorrectionDraft draft)async{
  final box=await _algorithm.encrypt(draft.encode(),secretKey:key,aad:utf8.encode(scope));
  return box.concatenation();
 }
 static Future<NeonCipaCorrectionDraft> open(String scope,SecretKey key,List<int> bytes)async{
  if(bytes.length<28||bytes.length>2900000)throw StateError('Rascunho inválido.');
  final box=SecretBox.fromConcatenation(bytes,nonceLength:12,macLength:16);
  return NeonCipaCorrectionDraft.decode(await _algorithm.decrypt(box,secretKey:key,aad:utf8.encode(scope)));
 }
}
class NeonCipaCorrectionDraftStore {
 static const _storage=FlutterSecureStorage(aOptions:AndroidOptions(encryptedSharedPreferences:true));
 static bool get supported=>!kIsWeb&&(defaultTargetPlatform==TargetPlatform.android||defaultTargetPlatform==TargetPlatform.windows);
 void _check(String key){
  if(!supported||!RegExp(r'^cipa\.correction\.v1\.[a-f0-9]{64}$').hasMatch(key))throw StateError('Armazenamento protegido indisponível.');
 }
 Future<SecretKey?> _key(String key)async{
  final raw=await _storage.read(key:key);
  if(raw==null)return null;
  final bytes=base64Decode(raw);
  if(bytes.length!=32)throw StateError('Chave inválida.');
  return SecretKey(bytes);
 }
 Future<NeonCipaCorrectionDraft?> read(String key)async{
  _check(key);final bytes=await files.readDraftFile(key);
  if(bytes==null)return null;
  final secret=await _key(key);
  if(secret==null)throw StateError('Chave do rascunho indisponível.');
  return NeonCipaCorrectionCipher.open(key,secret,bytes);
 }
 Future<void> write(String key,NeonCipaCorrectionDraft draft)async{
  _check(key);var secret=await _key(key);
  if(secret==null){
   if(await files.readDraftFile(key)!=null)throw StateError('Rascunho sem chave. Confira antes de descartar.');
   secret=await NeonCipaCorrectionCipher.newKey();
   await _storage.write(key:key,value:base64Encode(await secret.extractBytes()));
  }
  await files.writeDraftFile(key,await NeonCipaCorrectionCipher.seal(key,secret,draft));
 }
 Future<void> remove(String key)async{
  _check(key);await files.removeDraftFile(key);await _storage.delete(key:key);
 }
}
