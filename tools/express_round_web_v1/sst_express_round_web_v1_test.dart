import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/express_round_web_photos_v1.dart';

void main(){
 const ref='sst-field-local-v1:0f8fad5b-d9cb-469f-a165-70867728950e';
 const other='sst-field-local-v1:11111111-2222-4333-8444-555555555555';

 test('Web photos are recognized only by their local reference',(){
  expect(expressRoundIsWebPhoto(ref),isTrue);
  expect(expressRoundPhotoExists(ref,web:true),isTrue);
  expect(expressRoundPhotoUsable(' $ref ',web:true),isTrue);
  for(final path in ['','  ','/data/user/0/app/foto.jpg','C:/fotos/a.jpg','sst-field-local-v1:../x',
   'sst-field-local-v1:0F8FAD5B-D9CB-469F-A165-70867728950E','blob:https://auditar-sst-qa.fly.dev/1']){
   expect(expressRoundPhotoExists(path,web:true),isFalse,reason:path);
   expect(expressRoundPhotoUsable(path,web:true),isFalse,reason:path);
  }
 });

 test('native photos keep the file checks of the original screen',()async{
  final dir=await Directory.systemTemp.createTemp('ronda');
  final empty=File('${dir.path}/vazia.jpg')..writeAsBytesSync([]);
  final full=File('${dir.path}/cheia.jpg')..writeAsBytesSync([1,2,3]);
  expect(expressRoundPhotoExists(empty.path,web:false),isTrue);
  expect(expressRoundPhotoUsable(empty.path,web:false),isFalse);
  expect(expressRoundPhotoExists(full.path,web:false),isTrue);
  expect(expressRoundPhotoUsable(full.path,web:false),isTrue);
  expect(expressRoundPhotoExists('${dir.path}/nao-existe.jpg',web:false),isFalse);
  expect(expressRoundPhotoExists(ref,web:false),isFalse);
  expect(expressRoundPhotoExists('',web:false),isFalse);
  await dir.delete(recursive:true);
 });

 test('the PDF reads Web photos once, only by reference, and forgets them on clear',()async{
  final reads=<String>[];
  final count=await preloadExpressRoundWebPhotos([
   {'photoPath':ref,'photoPath2':''},
   {'photoPath':'/data/user/0/app/foto.jpg','photoPath2':ref},
   {'photoPath':other},
  ],'empresa',read:(path)async{reads.add(path);return path==other?null:Uint8List.fromList([9,9,9]);});
  expect(count,1);
  expect(reads,[ref,other]);
  expect(expressRoundCachedPhoto(ref),[9,9,9]);
  expect(expressRoundCachedPhoto(' $ref '),[9,9,9]);
  expect(expressRoundCachedPhoto(other),isNull);
  expect(expressRoundCachedPhoto('/data/user/0/app/foto.jpg'),isNull);
  clearExpressRoundWebPhotos();
  expect(expressRoundCachedPhoto(ref),isNull);
  final limited=await preloadExpressRoundWebPhotos([{'photoPath':ref,'photoPath2':other}],'empresa',
   read:(path)async=>Uint8List.fromList([1]),limit:1);
  expect(limited,1);
  clearExpressRoundWebPhotos();
 });

 test('the Web draft keeps the same document and refuses another company or round',()async{
  final settings=<String,String>{};
  final store=ExpressRoundWebDraftStore((k)async=>settings[k]??'',(k,v)async{settings[k]=v;});
  await store.save('empresa/1','ronda 1',{'description':'Extintor obstruído','photoPath':ref});
  expect(settings.keys.single,'express_round_draft_web_v1_empresa_1_ronda_1');
  final draft=await store.load('empresa/1','ronda 1');
  expect(draft!['description'],'Extintor obstruído');
  expect(draft['photoPath'],ref);
  expect(draft['draftSchema'],1);
  expect(draft['companyId'],'empresa/1');
  expect(await store.load('empresa/2','ronda 1'),isNull);
  settings['express_round_draft_web_v1_empresa_1_ronda_1']='{"draftSchema":1,"companyId":"empresa_1","roundId":"ronda 1"}';
  expect(await store.load('empresa/1','ronda 1'),isNull);
  settings['express_round_draft_web_v1_empresa_1_ronda_1']='{quebrado';
  expect(await store.load('empresa/1','ronda 1'),isNull);
  await store.save('empresa/1','ronda 1',{'description':'x'});
  await store.clear('empresa/1','ronda 1');
  expect(await store.load('empresa/1','ronda 1'),isNull);
  await expectLater(store.save('','ronda',{}),throwsArgumentError);
  await expectLater(store.load('empresa',' '),throwsArgumentError);
 });
}
