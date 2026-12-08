import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
void main(){
 test('followup filters and timeline keep company scope and reject stale responses',()async{
  const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',id='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';final calls=<Uri>[];var revoke=false;
  late NeonDeviceAuth auth;
  auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   calls.add(uri);
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA','role':'technician'}]}}));
   expect(method,'GET');expect(bearer,token);expect(uri.host,'qa.example');expect(body,isNull);
   if(revoke)auth.logout();
   if(uri.path.endsWith('/events'))return CentralResponse(200,jsonEncode({'ok':true,'data':{'ok':true,'companyId':c,'topicId':id,'events':[]}}));
   return CentralResponse(200,jsonEncode({'ok':true,'protocol':'company-followup-v1','companyId':c,'total':1,'limit':20,'offset':0,'items':[{'id':id,'title':'QA','status':'open','priority':'medium'}]}));
  });
  await auth.login('qa@example.com','qa');
  final r=await auth.companyFollowup(c,filters:{'classification':'Média','site':'Obra A'});
  expect(r['total'],1);expect(calls.last.queryParameters,{'classification':'Média','site':'Obra A','limit':'20'});
  expect((await auth.findingTimeline(c,id))['events'],isEmpty);
  await expectLater(auth.companyFollowup(id),throwsA(isA<CentralSyncException>()));
  expect(calls.length,3);
  revoke=true;await expectLater(auth.companyFollowup(c),throwsA(isA<CentralSyncException>()));
  expect(auth.profile,isNull);
 });
}
