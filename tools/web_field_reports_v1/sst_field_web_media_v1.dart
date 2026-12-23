// Web-only local evidence for the original field-report forms. This is not
// a published inspection or a server receipt. Keep native file paths intact.
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';
import '../database.dart';
import 'auth_service.dart';

const _table='sst_field_web_media_v1';
const _prefix='sst-field-local-v1:';
const maxFieldWebBytes=3*1024*1024;
const _quota=30*1024*1024;
final _idPattern=RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$');

class SstFieldWebMediaStore {
 const SstFieldWebMediaStore(this.user,this.company,this.kind);
 final String user,company,kind;
 void _validate(){
  if(user.isEmpty||company.isEmpty||!const ['nr12','nr18','nr10','nr35','incident'].contains(kind))throw StateError('Escopo de relatório inválido.');
 }
 Future<void> _schema(Transaction tx)=>tx.execute('''CREATE TABLE IF NOT EXISTS $_table(
 owner TEXT NOT NULL, company TEXT NOT NULL, kind TEXT NOT NULL,
 asset_id TEXT NOT NULL, size INTEGER NOT NULL, checksum TEXT NOT NULL,
 data BLOB NOT NULL, PRIMARY KEY(owner,company,kind,asset_id))''');
 bool _image(Uint8List b)=>b.length>100&&(b[0]==255&&b[1]==216&&b[2]==255||b[0]==137&&b[1]==80&&b[2]==78&&b[3]==71&&b[4]==13&&b[5]==10&&b[6]==26&&b[7]==10);
 Future<String> save(Database db,Uint8List bytes,{void Function()? check})async{
  _validate();check?.call();
  final frozen=Uint8List.fromList(bytes);
  if(frozen.length>maxFieldWebBytes||!_image(frozen))throw StateError('Imagem inválida ou maior que 3 MiB.');
  final id=const Uuid().v4();
  await db.transaction((tx)async{
   check?.call(); await _schema(tx);
   final rows=await tx.rawQuery('SELECT COALESCE(SUM(size),0) AS total FROM $_table WHERE owner=? AND company=?',[user,company]);
   final total=rows.single['total'] as int;
   if(total+frozen.length>_quota)throw StateError('Limite local de 30 MiB desta empresa. Nenhuma evidência foi removida.');
   check?.call();
   await tx.insert(_table,{'owner':user,'company':company,'kind':kind,'asset_id':id,'size':frozen.length,'checksum':sha256.convert(frozen).toString(),'data':frozen});
   check?.call();
  });
  check?.call();return '$_prefix$id';
 }
 Future<Uint8List> read(Database db,String ref,{void Function()? check})async{
  _validate();check?.call();
  if(!ref.startsWith(_prefix)||!_idPattern.hasMatch(ref.substring(_prefix.length)))throw StateError('Referência local inválida.');
  final id=ref.substring(_prefix.length);
  final result=await db.transaction((tx)async{
   check?.call();await _schema(tx);
   final rows=await tx.query(_table,where:'owner=? AND company=? AND kind=? AND asset_id=?',whereArgs:[user,company,kind,id],limit:1);
   if(rows.length!=1)throw StateError('Imagem indisponível neste acesso.');
   final row=rows.single,data=row['data'];
   if(data is! Uint8List||data.length!=row['size']||data.length>maxFieldWebBytes||!_image(data)||sha256.convert(data).toString()!=row['checksum'])throw StateError('Imagem local corrompida.');
   check?.call();return Uint8List.fromList(data);
  });
  check?.call();return result;
 }
}
class SstFieldWebMedia {
 const SstFieldWebMedia(this.user,this.company,this.kind);
 final String user,company,kind;
 bool get authorized=>kIsWeb&&AuthService.isSignedIn
  &&(AuthService.isAdmin||AuthService.currentUser?.role.toLowerCase()=='tecnico')
  &&user.isNotEmpty&&AppDatabase.activeUserId==user&&AuthService.canAccessCompany(company);
 void _check(){if(!authorized)throw StateError('Conta ou empresa não autorizada.');}
 Future<String> save(Uint8List bytes)async{
  _check();final db=await AppDatabase.instance.database;_check();
  return SstFieldWebMediaStore(user,company,kind).save(db,bytes,check:_check);
 }
 Future<Uint8List> read(String ref)async{
  _check();final db=await AppDatabase.instance.database;_check();
  return SstFieldWebMediaStore(user,company,kind).read(db,ref,check:_check);
 }
 Widget preview(String ref,{BoxFit fit=BoxFit.cover})=>FutureBuilder<Uint8List>(
  key:ValueKey('$user/$company/$kind/$ref'),future:read(ref),builder:(context,snapshot){
   if(!authorized||snapshot.hasError)return const Center(child:Text('Imagem local indisponível'));
   if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());
   return Image.memory(snapshot.data!,fit:fit,errorBuilder:(_,__,___)=>const Center(child:Text('Imagem inválida')));
  });
}
