import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'neon_external_photo_prepare_v1.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
void main(){
 test('photo compression creates a fresh bounded raster',(){
  final input=img.Image(width:1800,height:900);
  img.fill(input,color:img.ColorRgb8(30,70,150));
  final bytes=prepareExternalPhoto(img.encodePng(input));
  expect(bytes.length,lessThanOrEqualTo(524288));
  final out=img.decodeJpg(bytes)!;expect(out.width,1600);expect(out.height,800);expect(out.exif.isEmpty,true);
  expect(()=>prepareExternalPhoto(Uint8List(32)),throwsStateError);
 });
 test('technical session routes and stale response rejection',()async{
  const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',f='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',asset='cccccccc-cccc-4ccc-cccc-cccccccccccc',epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';final methods=<String>[];
  late NeonDeviceAuth auth;var revoked=false;
  auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   methods.add(method);
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA','role':'technician'}]}}));
   expect(bearer,token);expect(uri.host,'qa.example');
   if(revoked)auth.logout();
   if(uri.path.endsWith('/findings'))return CentralResponse(200,jsonEncode({'ok':true,'reportId':f,'items':[{'id':f}]}));
   if(uri.path.endsWith('/external-photos'))return CentralResponse(200,jsonEncode({'ok':true,'findingId':f,'items':[],'canManage':true}));
   return CentralResponse(200,jsonEncode({'ok':true,'findingId':f,'assetId':asset,'sha256':'a'*64,'shared':method=='POST'}));
  });
  await auth.login('qa@example.com','qa');
  await expectLater(auth.externalPhotos(f,'list',recordId:f),throwsA(isA<CentralSyncException>()));
  await auth.externalPhotos(c,'findings',recordId:f);
  await auth.externalPhotos(c,'list',recordId:f);
  await auth.externalPhotos(c,'upload',recordId:f,assetId:asset,data:{'base64':'QA'});
  await auth.externalPhotos(c,'share',recordId:f,assetId:asset,data:{'confirmed':true,'reviewedForPrivacy':true});
  await auth.externalPhotos(c,'unshare',recordId:f,assetId:asset);
  expect(methods,['POST','GET','GET','PUT','POST','DELETE']);
  revoked=true;
  await expectLater(auth.externalPhotos(c,'list',recordId:f),throwsA(isA<CentralSyncException>()));
  expect(auth.profile,isNull);
 });
}
