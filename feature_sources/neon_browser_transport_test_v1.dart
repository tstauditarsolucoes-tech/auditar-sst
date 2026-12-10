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
 test('original login requires exact configured HTTPS page origin',(){
  final configured=Uri.parse(root);
  NeonBrowserTransport.validateOriginalOrigin(configured,Uri.parse('$root/app/'));
  for(final page in ['http://qa.example/app/','https://other.example/app/','https://qa.example:444/app/','https://user@qa.example/app/']){
   expect(()=>NeonBrowserTransport.validateOriginalOrigin(configured,Uri.parse(page)),throwsA(isA<CentralSyncException>()));
  }
  for(final invalid in ['$root/api/','$root?key=x','$root#secret','http://qa.example']){
   expect(()=>NeonBrowserTransport.validateOriginalOrigin(Uri.parse(invalid),Uri.parse(root)),throwsA(isA<CentralSyncException>()));
  }
 });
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
   if(r.url.path=='/api/v1/sync/capabilities')return http.Response(jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch}),200,headers:{'content-type':'application/json'});
   expect(r.url.path,'/api/v1/knowledge/models');
   return http.Response('{"ok":true,"data":{"ok":true,"items":[],"accepted":[],"conflicts":[],"nextCursor":null}}',200,headers:{'content-type':'application/json'});
  }));
  final auth=b.auth(epoch);final p=await auth.login('qa@example.com','qa-password');
  expect(p.legacyUserId,'old-qa');await auth.knowledgeModelsForLegacyUser('old-qa');
  expect(calls,2);expect(b.forCompany(auth,company).expectedCompany,company);
  // Original session callers use auth.transportFor directly: this must not
  // fall back to dart:io when executing in the browser.
  await auth.transportFor(company).verifyEpoch();expect(calls,3);
  auth.logout();
  await expectLater(auth.refreshProfile(),throwsA(isA<CentralSyncException>()));
 });
 test('unsafe requests rejected before network',()async{
  var calls=0;final b=NeonBrowserTransport(documentUri:Uri.parse(root),client:(){calls++;return MockClient((_)async=>http.Response('',500));});
  for(final u in ['https://other.example/api/v1/device/session','$root/api/v1/device/session?token=x','$root/other']){
   await expectLater(b.request('GET',Uri.parse(u),token,null),throwsA(isA<CentralSyncException>()));
  }
  await expectLater(b.request('GET',Uri.parse('$root/api/v1/device/session'),null,null),throwsA(isA<CentralSyncException>()));
  expect(calls,0);
 });
 test('only scoped CIPA JSON PUT permitted',()async{
  var calls=0;final jwt=token;
  final b=NeonBrowserTransport(documentUri:Uri.parse(root),client:()=>MockClient((r)async{
   calls++;expect(r.method,'PUT');expect(r.followRedirects,false);expect(r.headers['authorization'],'Bearer $jwt');return http.Response('{"ok":true}',200,headers:{'content-type':'application/json'});
  }));
  final uri=Uri.parse('$root/api/v1/cipa/staff/companies/$company/mandates/$company/member-profiles/$company');
  await b.request('PUT',uri,jwt,'{}');
  await expectLater(b.request('PUT',Uri.parse('$root/api/v1/device/session'),token,'{}'),throwsA(isA<CentralSyncException>()));
  await expectLater(b.request('PUT',uri.replace(query:'x=y'),token,'{}'),throwsA(isA<CentralSyncException>()));
  expect(calls,1);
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

 test('private inspection signatures and PDFs, exact ack and hash',()async{
  const record='inspection-qa',asset='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
  for(final kind in ['signature','pdf']){
   final mime=kind=='pdf'?'application/pdf':'image/png';
   final bytes=Uint8List.fromList(kind=='pdf'?utf8.encode('%PDF-1.7 QA only'):[137,80,78,71,13,10,26,10,0]);
   final checksum=sha256.convert(bytes).toString();
   var calls=0,badAck=false,badHash=false,denied=false;
   final b=NeonBrowserTransport(documentUri:Uri.parse(root),client:()=>MockClient((r)async{
    calls++;expect(r.url.path,'/api/v1/companies/$company/media/$kind/$record/$asset');
    expect(r.url.queryParameters['epoch'],epoch);expect(r.followRedirects,false);
    if(denied)return http.Response('',403);
    if(r.method=='PUT'){
     expect(r.bodyBytes,bytes);expect(r.headers['x-content-sha256'],checksum);
     return http.Response(jsonEncode({'ok':true,'asset':{'companyId':company,'recordId':record,'assetId':asset,'kind':kind,'mime':mime,'size':bytes.length,'sha256':badAck?'wrong':checksum}}),201,headers:{'content-type':'application/json'});
    }
    return http.Response.bytes(bytes,200,headers:{'content-type':mime,'content-length':bytes.length.toString(),'x-content-sha256':badHash?'wrong':checksum});
   }));
   Future<void> put({String id=record,String? type})=>b.uploadInspectionMedia(token,companyId:company,recordId:id,assetId:asset,epoch:epoch,kind:kind,mime:type??mime,checksum:checksum,bytes:bytes);
   Future<Uint8List> get()=>b.inspectionMedia(token,companyId:company,recordId:record,assetId:asset,epoch:epoch,kind:kind,mime:mime,checksum:checksum,size:bytes.length);
   await put();expect(await get(),bytes);
   badAck=true;await expectLater(put(),throwsA(isA<CentralSyncException>()));
   badHash=true;await expectLater(get(),throwsA(isA<CentralSyncException>()));
   denied=true;await expectLater(get(),throwsA(isA<CentralSyncException>()));
   final before=calls;
   await expectLater(put(id:'../private'),throwsA(isA<CentralSyncException>()));
   await expectLater(put(id:'ronda-$asset'),throwsA(isA<CentralSyncException>()));
   await expectLater(put(type:'text/html'),throwsA(isA<CentralSyncException>()));
   expect(calls,before);
  }
 });
}
