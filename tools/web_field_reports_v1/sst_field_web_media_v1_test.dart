import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:auditar_sst/services/sst_field_web_media_v1.dart';

void main(){
 sqfliteFfiInit();
 const scope=SstFieldWebMediaStore('user-a','company-a','incident');
 late Database db;
 late Uint8List photo;
 setUp(()async{
  db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  final source=img.Image(width:32,height:32,numChannels:3);
  for(var y=0;y<32;y++){for(var x=0;x<32;x++){source.setPixelRgb(x,y,x*7,y*7,(x+y)*3);}}
  photo=img.encodeJpg(source);
 });
 tearDown(()=>db.close());
 test('browser evidence has opaque keys and immutable bytes',()async{
  final key=await scope.save(db,photo);
  expect(key,startsWith('sst-field-local-v1:'));
  expect(await scope.read(db,key),orderedEquals(photo));
  expect(await scope.save(db,photo),isNot(key));
 });
 test('owner, company and report type must match exactly',()async{
  final key=await scope.save(db,photo);
  for(final other in [const SstFieldWebMediaStore('user-b','company-a','incident'),const SstFieldWebMediaStore('user-a','company-b','incident'),const SstFieldWebMediaStore('user-a','company-a','nr12')]){
   await expectLater(other.read(db,key),throwsStateError);
  }
 });
 test('rejects client URLs, file paths and corrupt evidence',()async{
  final key=await scope.save(db,photo);
  await expectLater(scope.read(db,'https://example.invalid/image'),throwsStateError);
  await expectLater(scope.read(db,'/tmp/photo.jpg'),throwsStateError);
  await db.update('sst_field_web_media_v1',{'checksum':'bad'});
  await expectLater(scope.read(db,key),throwsStateError);
 });
 test('rejects invalid and oversized objects',()async{
  await expectLater(scope.save(db,Uint8List(50)),throwsStateError);
  await expectLater(scope.save(db,Uint8List(maxFieldWebBytes+1)),throwsStateError);
 });
 test('account switch aborts write and does not leave an accessible row',()async{
  var calls=0;
  await expectLater(scope.save(db,photo,check:(){if(++calls==4)throw StateError('session changed');}),throwsStateError);
  // Schema may have rolled back as well; valid writes remain possible.
  final key=await scope.save(db,photo);
  expect(await scope.read(db,key),orderedEquals(photo));
  final rs=await db.rawQuery('SELECT count(*) AS total FROM sst_field_web_media_v1');
  expect(rs.single['total'],1);
 });
}
