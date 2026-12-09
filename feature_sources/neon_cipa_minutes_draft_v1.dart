import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Explicit private draft, not a published/signed record.
class NeonCipaMinutesDraft {
 const NeonCipaMinutesDraft(this.revision,this.content);
 final int revision;
 final String content;
 String encode(){
  if(revision<0||revision>9007199254740990||content.length>20000)throw StateError('Rascunho inválido.');
  return jsonEncode({'schema':1,'revision':revision,'content':content});
 }
 static NeonCipaMinutesDraft decode(String raw){
  if(raw.length>130000)throw StateError('Rascunho inválido.');
  final value=jsonDecode(raw);
  if(value is! Map||value['schema']!=1||value['revision'] is! int||value['content'] is! String)throw StateError('Rascunho inválido.');
  final draft=NeonCipaMinutesDraft(value['revision'] as int,value['content'] as String);
  draft.encode();
  return draft;
 }
 bool matches(int serverRevision)=>revision==serverRevision;
}
class NeonCipaMinutesDraftStore {
 const NeonCipaMinutesDraftStore();
 static const _storage=FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences:true));
 static bool get supported=>!kIsWeb&&(defaultTargetPlatform==TargetPlatform.android||defaultTargetPlatform==TargetPlatform.windows);
 void _check(String key){
  if(!supported)throw StateError('Rascunho protegido indisponível neste dispositivo.');
  if(!RegExp(r'^cipa\.(minutes|inspection|progress)\.v1\.[a-f0-9]{64}).hasMatch(key))throw StateError('Escopo inválido.');
 }
 Future<NeonCipaMinutesDraft?> read(String key)async{
  _check(key);
  final raw=await _storage.read(key:key);
  return raw==null?null:NeonCipaMinutesDraft.decode(raw);
 }
 Future<void> write(String key,NeonCipaMinutesDraft draft)async{
  _check(key);await _storage.write(key:key,value:draft.encode());
 }
 Future<void> remove(String key)async{
  _check(key);await _storage.delete(key:key);
 }
}
).hasMatch(key))throw StateError('Escopo inválido.');
 }
 Future<NeonCipaMinutesDraft?> read(String key)async{
  _check(key);
  final raw=await _storage.read(key:key);
  return raw==null?null:NeonCipaMinutesDraft.decode(raw);
 }
 Future<void> write(String key,NeonCipaMinutesDraft draft)async{
  _check(key);await _storage.write(key:key,value:draft.encode());
 }
 Future<void> remove(String key)async{
  _check(key);await _storage.delete(key:key);
 }
}
