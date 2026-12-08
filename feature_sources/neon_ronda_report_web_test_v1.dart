import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'neon_browser_transport_v1.dart';
import 'neon_device_auth_v1.dart';
import 'neon_ronda_report_web_v1.dart';
import 'neon_sync_transport_v1.dart';
void main(){
 test('original Web report uses canonical company and private authenticated evidence',()async{
  const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',record='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',asset='cccccccc-cccc-8ccc-8ccc-cccccccccccc',epoch='sst-qa-report-evidence-v1';
  final bytes=Uint8List.fromList([255,216,255,1,255,217]);
  final hash=sha256.convert(bytes).toString();
  final token='qa.'+base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')+'.qa';
  var reads=0;
  final b=NeonBrowserTransport(documentUri:Uri.parse('https://qa.example'),client:()=>MockClient((r)async{
   if(r.method=='POST')return http.Response(jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','legacyUserId':'old-user','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':company,'legacyId':'old-company','name':'QA','role':'technician'}]}}),200,headers:{'content-type':'application/json'});
   reads++;expect(r.headers['authorization'],'Bearer '+token);
   expect(r.url.path,'/api/v1/companies/'+company+'/media/photo/ronda-'+record+'/'+asset);
   return http.Response.bytes(bytes,200,headers:{'content-type':'image/jpeg','content-length':bytes.length.toString(),'x-content-sha256':hash});
  }));
  final auth=b.auth(epoch);await auth.login('qa@example.com','synthetic');
  NeonDeviceAuth? active=auth;
  final e=originalReportEvidence('old-company',auth,()=>active,browser:b);
  final payload={'roundType':'RONDA_EXPRESSA','photoAssets':[{'slot':1,'assetId':asset,'sha256':hash,'size':bytes.length,'mime':'image/jpeg'}]};
  expect(await e.read('old-company',record,payload),[bytes]);
  await expectLater(e.read('other-company',record,payload),throwsA(isA<CentralSyncException>()));
  active=null;
  await expectLater(e.read('old-company',record,payload),throwsA(isA<CentralSyncException>()));
  expect(reads,1);auth.logout();
 });
}
