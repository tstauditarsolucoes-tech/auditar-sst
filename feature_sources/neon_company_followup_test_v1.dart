import 'dart:convert';
import 'dart:typed_data';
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
 test('technical session lists evidence, loads photo and validates scoped review',()async{
  const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',f='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',id='cccccccc-cccc-4ccc-cccc-cccccccccccc',op='dddddddd-dddd-4ddd-dddd-dddddddddddd',epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';var reviews=0;var stale=false;
  late NeonDeviceAuth auth;
  auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,photoSender:(uri,bearer)async{
   expect(uri.path,'/api/v1/companies/$c/findings/$f/correction-evidence/$id/after');expect(bearer,token);
   if(stale)auth.logout();
   return Uint8List.fromList([255,216,255,...List.filled(16,0),255,217]);
  },sender:(method,uri,bearer,body)async{
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA','role':'technician'}]}}));
   expect(bearer,token);
   if(uri.path.endsWith('/review')){
    reviews++;expect(method,'POST');expect(uri.path,'/api/v1/companies/$c/findings/$f/correction-evidence/$id/review');
    final p=jsonDecode(body!);expect(p['operationId'],op);expect(p['confirmed'],true);
    return CentralResponse(200,jsonEncode({'ok':true,'companyId':c,'findingId':f,'correctionId':id,'decision':p['decision'],'findingStatus':p['decision']=='approved'?'resolved':'open'}));
   }
   expect(method,'GET');return CentralResponse(200,jsonEncode({'ok':true,'companyId':c,'findingId':f,'items':[{'id':id,'description':'QA','status':'pending','photos':[{'kind':'after'}]}]}));
  });
  await auth.login('qa@example.com','qa');
  expect((await auth.correctionHistory(c,f))['items'],hasLength(1));
  expect(await auth.correctionPhoto(c,f,id,'after'),hasLength(21));
  await expectLater(auth.reviewCorrection(c,f,id,operationId:op,decision:'rejected',reason:' ',confirmed:true),throwsA(isA<CentralSyncException>()));
  await expectLater(auth.reviewCorrection(id,f,id,operationId:op,decision:'approved',reason:'QA',confirmed:true),throwsA(isA<CentralSyncException>()));
  expect(reviews,0);
  expect((await auth.reviewCorrection(c,f,id,operationId:op,decision:'approved',reason:'QA',confirmed:true))['findingStatus'],'resolved');
  expect((await auth.reviewCorrection(c,f,id,operationId:op,decision:'rejected',reason:'Incompleta',confirmed:true))['findingStatus'],'open');
  stale=true;await expectLater(auth.correctionPhoto(c,f,id,'after'),throwsA(isA<CentralSyncException>()));expect(auth.profile,isNull);
 });
}
