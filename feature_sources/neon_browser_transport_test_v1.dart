import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'neon_browser_transport_v1.dart';
import 'neon_sync_transport_v1.dart';
const root='https://qa.example';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const epoch='sst-homologacao-20261208-v1';
String get token=>'qa.'+base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')+'.qa';
void main(){
 test('original auth and knowledge contract',()async{
  final jwt=token;var calls=0;
  final b=NeonBrowserTransport(documentUri:Uri.parse('$root/web/'),client:()=>MockClient((r)async{
   calls++;expect(r.url.origin,root);expect(r.followRedirects,false);
   if(r.url.path=='/api/v1/auth/device-login'){
    expect(r.headers['authorization'],isNull);
    expect(jsonDecode(r.body)['email'],'qa@example.com');
    return http.Response(jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':jwt,'profile':{'ok':true,'account':'qa','legacyUserId':'old-qa','name':'QA','role':'tecnico','companies':[{'id':company,'name':'QA','role':'technician','legacyId':'old-company'}],'requiresCompanyAssignment':false}}),200,headers:{'content-type':'application/json'});
   }
   expect(r.headers['authorization'],'Bearer $jwt');
   expect(r.url.path,'/api/v1/knowledge/models');
   return http.Response('{"ok":true,"data":{"ok":true,"items":[],"accepted":[],"conflicts":[],"nextCursor":null}}',200,headers:{'content-type':'application/json'});
  }));
  final auth=b.auth(epoch);final p=await auth.login('qa@example.com','qa-password');
  expect(p.legacyUserId,'old-qa');await auth.knowledgeModelsForLegacyUser('old-qa');
  expect(calls,2);expect(b.forCompany(auth,company).expectedCompany,company);auth.logout();
 });
 test('unsafe requests rejected before network',()async{
  var calls=0;final b=NeonBrowserTransport(documentUri:Uri.parse(root),client:(){calls++;return MockClient((_)async=>http.Response('',500));});
  for(final u in ['https://other.example/api/v1/device/session','$root/api/v1/device/session?token=x','$root/other']){
   await expectLater(b.request('GET',Uri.parse(u),token,null),throwsA(isA<CentralSyncException>()));
  }
  await expectLater(b.request('GET',Uri.parse('$root/api/v1/device/session'),null,null),throwsA(isA<CentralSyncException>()));
  expect(calls,0);
 });
 test('private JPEG integrity',()async{
  final photo=Uint8List.fromList([255,216,255,...List.filled(16,0),255,217]);var valid=true;
  final b=NeonBrowserTransport(documentUri:Uri.parse(root),client:()=>MockClient((r)async=>http.Response.bytes(photo,200,headers:{'content-type':'application/octet-stream','content-length':photo.length.toString(),'x-content-sha256':valid?sha256.convert(photo).toString():List.filled(64,'0').join()})));
  final uri=Uri.parse('$root/api/v1/companies/$company/photo');
  expect(await b.photo(uri,token),photo);valid=false;
  await expectLater(b.photo(uri,token),throwsA(isA<CentralSyncException>()));
 });
 test('provider rate limit not retried',()async{
  var calls=0;
  final b=NeonBrowserTransport(documentUri:Uri.parse(root),client:()=>MockClient((r)async{calls++;return http.Response('error',429);}));
  expect((await b.ai('POST',Uri.parse('$root/api/v1/companies/$company/ai/assistant'),token,'{}')).status,429);expect(calls,1);
 });

 test('Ronda media uses same origin, frozen binary and verified manifest',()async{
  const record='cccccccc-cccc-4ccc-8ccc-cccccccccccc',asset='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
  final bytes=Uint8List.fromList([255,216,255,1,2,255,217]);
  final checksum=sha256.convert(bytes).toString();
  var calls=0,valid=true;
  final b=NeonBrowserTransport(documentUri:Uri.parse(root),client:()=>MockClient((r)async{
   calls++;expect(r.url.origin,root);expect(r.url.path,'/api/v1/companies/$company/media/photo/ronda-$record/$asset');
   expect(r.url.queryParameters['epoch'],epoch);expect(r.followRedirects,false);
   if(r.method=='PUT'){
    expect(r.bodyBytes,bytes);expect(r.headers['x-content-sha256'],checksum);
    return http.Response('{"ok":true}',201,headers:{'content-type':'application/json'});
   }
   return http.Response.bytes(bytes,200,headers:{'content-type':'image/jpeg','content-length':bytes.length.toString(),'x-content-sha256':valid?checksum:List.filled(64,'0').join()});
  }));
  final uploaded=await b.uploadRondaPhoto(token,companyId:company,recordId:record,assetId:asset,epoch:epoch,mime:'image/jpeg',checksum:checksum,bytes:bytes);
  expect(uploaded.status,201);
  Future<Uint8List> get()=>b.rondaPhoto(token,companyId:company,recordId:record,assetId:asset,epoch:epoch,mime:'image/jpeg',checksum:checksum,size:bytes.length);
  expect(await get(),bytes);valid=false;
  await expectLater(get(),throwsA(isA<CentralSyncException>()));
  expect(calls,3);
 });
}
