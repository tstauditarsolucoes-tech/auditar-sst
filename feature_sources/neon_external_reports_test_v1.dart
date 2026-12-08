import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
void main(){
 test('authorized report operations and stale response rejection',()async{
  const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';
  final calls=<String>[];
  var revoke=false;
  late NeonDeviceAuth auth;
  auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   calls.add(method+' '+uri.path);
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA company','role':'technician'}]}}));
   expect(bearer,token);expect(uri.host,'qa.example');
   if(revoke)auth.logout();
   if(uri.path.endsWith('/external-reports'))return const CentralResponse(200,'{"ok":true,"items":[],"truncated":false}');
   expect(jsonDecode(body!)['filename'],'QA.pdf');
   return CentralResponse(200,jsonEncode({'ok':true,'id':id,'filename':'QA.pdf','sha256':'a'*64,'status':'draft','filePrivate':true}));
  });
  await auth.login('qa@example.com','qa');
  expect((await auth.externalReport(c,'list'))['items'],isEmpty);
  await expectLater(auth.externalReport(id,'list'),throwsA(isA<CentralSyncException>()));
  expect(calls.length,2);
  final r=await auth.externalReport(c,'upload',reportId:id,data:{'filename':'QA.pdf','base64':'QA'});
  expect(r['status'],'draft');expect(calls.last,'PUT /api/v1/companies/'+c+'/external-reports/'+id);
  revoke=true;
  await expectLater(auth.externalReport(c,'list'),throwsA(isA<CentralSyncException>()));
  expect(auth.profile,isNull);
 });
}
