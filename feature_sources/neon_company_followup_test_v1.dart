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
 test('action plan uses revision and rejects invalid dates, permissions and conflicts',()async{
  const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',f='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',op='cccccccc-cccc-4ccc-cccc-cccccccccccc',epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';var writes=0;var conflict=false;
  final auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA','role':'technician'}]}}));
   expect(bearer,token);expect(uri.path,'/api/v1/companies/$c/findings/$f/action');
   final p=<String,dynamic>{'ok':true,'companyId':c,'findingId':f,'revision':2,'status':'open','canEdit':true,'responsible':null,'action':null,'recommendation':'Instalar proteção','dueAt':null,'history':[]};
   if(method=='PUT'){
    writes++;final input=jsonDecode(body!);expect(input['baseRevision'],2);expect(input['operationId'],op);expect(input['confirmed'],true);
    if(conflict)return const CentralResponse(409,'');
    p.addAll({'revision':3,'responsible':input['responsible'],'action':input['action']});
   }
   return CentralResponse(200,jsonEncode(p));
  });
  await auth.login('qa@example.com','qa');
  expect((await auth.findingAction(c,f))['revision'],2);
  Future<Map<String,dynamic>> save({String company=c,String date='2026-12-30',bool confirm=true})=>auth.saveFindingAction(company,f,operationId:op,baseRevision:2,responsible:'Equipe QA',action:'Instalar proteção',dueDate:date,reason:'Revisão técnica',confirmed:confirm);
  await expectLater(save(company:f),throwsA(isA<CentralSyncException>()));
  await expectLater(save(date:'2026-02-30'),throwsA(isA<CentralSyncException>()));
  await expectLater(save(confirm:false),throwsA(isA<CentralSyncException>()));
  expect(writes,0);
  expect((await save())['revision'],3);
  conflict=true;await expectLater(save(),throwsA(isA<CentralSyncException>().having((e)=>e.code,'code','operation_conflict')));
 });

 test('administrative supervision requires explicit global access and validates response',()async{
  const epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';var global=false,role='admin',calls=0,deny=false;
  final auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':role,'globalLegacyAccess':global,'requiresCompanyAssignment':true,'companies':[]}}));
   calls++;expect(method,'GET');expect(bearer,token);
   if(deny)return const CentralResponse(403,'');
   if(uri.path.endsWith('/overview'))return CentralResponse(200,jsonEncode({'ok':true,'data':{'users':3,'activeUsers':2,'companies':1,'pendingCorrections':0,'inspections':2,'verifiedDocuments':1,'syncRecords':7}}));
   expect(uri.path,'/api/v1/panels/admin/supervision');expect(uri.queryParameters,{'days':'7','limit':'50'});
   return CentralResponse(200,jsonEncode({'ok':true,'data':{'ok':true,'technicians':[],'events':[],'summary':{'technicians':0,'recent':0},'generatedAt':'2026-12-08T12:00:00Z','info':'QA'}}));
  });
  await auth.login('qa@example.com','qa');
  await expectLater(auth.adminOverview(),throwsA(isA<CentralSyncException>()));
  global=true;role='tecnico';await auth.login('qa@example.com','qa');
  await expectLater(auth.adminOverview(),throwsA(isA<CentralSyncException>()));
  expect(calls,0);role='admin';await auth.login('qa@example.com','qa');
  expect(auth.profile?.globalAdmin,true);
  expect((await auth.adminOverview())['users'],3);
  expect((await auth.technicianSupervision(days:7))['technicians'],isEmpty);
  await expectLater(auth.technicianSupervision(days:91),throwsA(isA<CentralSyncException>()));
  expect(calls,2);deny=true;
  await expectLater(auth.adminOverview(),throwsA(isA<CentralSyncException>()));
  expect(auth.profile,isNull);
 });

 test('company agenda is scoped and only global admin assigns visits',()async{
  const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',tech='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',id='cccccccc-cccc-4ccc-cccc-cccccccccccc',other='dddddddd-dddd-4ddd-dddd-dddddddddddd',epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';var role='tecnico',global=false,posts=0;
  final task=<String,dynamic>{'id':id,'companyId':c,'technicianId':tech,'title':'Visita técnica','description':'Inspeção','scheduledAt':'2026-12-15T11:00:00Z','dueAt':'','status':'planned'};
  final auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':role,'globalLegacyAccess':global,'requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA','role':'technician'}]}}));
   expect(uri.path,'/api/v1/operations/agenda');expect(bearer,token);
   if(method=='GET'){
    expect(uri.queryParameters,{'companyId':c});
    return CentralResponse(200,jsonEncode({'ok':true,'data':{'ok':true,'tasks':[task],'truncated':false,'generatedAt':'2026-12-08T10:00:00Z'}}));
   }
   posts++;final p=jsonDecode(body!);
   if(p['operation']=='create'){expect(p['companyId'],c);expect(p['technicianId'],tech);expect(p['requestId'],other);}
   else{expect(p['operation'],'status');expect(p['taskId'],id);task['status']=p['status'];}
   return CentralResponse(200,jsonEncode({'ok':true,'data':{'ok':true,'task':task}}));
  });
  await auth.login('qa@example.com','qa');
  expect((await auth.companyAgenda(c))['tasks'],hasLength(1));
  Future<Map<String,dynamic>> create()=>auth.createVisit(c,technicianId:tech,title:'Visita técnica',description:'Inspeção',scheduledAt:DateTime.utc(2026,12,15,11),requestId:other,confirmed:true);
  await expectLater(create(),throwsA(isA<CentralSyncException>()));
  await expectLater(auth.companyAgenda(other),throwsA(isA<CentralSyncException>()));
  await expectLater(auth.updateVisitStatus(c,other,status:'done',reason:'Conferido',confirmed:true),throwsA(isA<CentralSyncException>()));
  await expectLater(auth.updateVisitStatus(c,id,status:'done',reason:' ',confirmed:true),throwsA(isA<CentralSyncException>()));
  await expectLater(auth.updateVisitStatus(c,id,status:'cancelled',reason:'QA',confirmed:true),throwsA(isA<CentralSyncException>()));
  expect(posts,0);
  expect((await auth.updateVisitStatus(c,id,status:'in_progress',reason:'',confirmed:true))['status'],'in_progress');
  role='admin';global=true;await auth.login('qa@example.com','qa');
  expect((await create())['id'],id);expect(posts,2);
 });

 test('management draft manual bridge maps only authorized company and never auto sends history',()async{
  const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',epoch='sst-homologacao-20261207';
  final claims=base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','');
  final token='qa.'+claims+'.qa';var writes=0,conflict=false,stale=false;
  late NeonDeviceAuth auth;
  auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   if(uri.path.endsWith('device-login'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA','role':'technician','legacyId':'legacy-qa'}]}}));
   expect(uri.path,'/api/v1/companies/$c/management-snapshot/draft');expect(bearer,token);
   if(method=='GET')return CentralResponse(200,jsonEncode({'ok':true,'companyId':c,'revision':0,'sha256':null,'published':false}));
   writes++;expect(method,'PUT');
   final b=jsonDecode(body!);expect(b['baseRevision'],0);expect(b['confirmed'],true);expect(b['snapshot']['company']['id'],c);expect(b['snapshot']['workforceDetails'],isNull);
   if(conflict)return const CentralResponse(409,'');
   if(stale)auth.logout();
   return CentralResponse(200,jsonEncode({'ok':true,'companyId':c,'revision':1,'sha256':List.filled(64,'a').join(),'size':100,'validation':'minimum_contract_only','stored':true,'published':false}));
  });
  await auth.login('qa@example.com','qa');
  final original=<String,dynamic>{'company':{'id':'legacy-qa','name':'QA','contactEmail':'qa@example.invalid'},'workforceDetails':[{'worker':'QA'}],'medicalExams':[],'summary':{'ncPending':0},'workforceSummary':{'activeWorkers':1,'medicalExpired':0}};
  final prepared=auth.prepareManagementSnapshot(c,original);
  expect(prepared['company']['id'],c);expect(prepared['company']['contactEmail'],isNull);expect(prepared['workforceDetails'],isNull);expect(prepared['workforceSummary']['medicalExpired'],isNull);expect(original['company']['id'],'legacy-qa');
  expect(()=>auth.prepareManagementSnapshot(other,original),throwsA(isA<CentralSyncException>()));
  expect(()=>auth.prepareManagementSnapshot(c,{'company':{'id':'unrelated'}}),throwsA(isA<CentralSyncException>()));
  expect(()=>auth.prepareManagementSnapshot(c,{...original,'trainingRecords':[{'cpf':'QA'}]}),throwsA(isA<CentralSyncException>()));
  expect(writes,0);
  expect((await auth.managementDraftMetadata(c))['revision'],0);
  Future<Map<String,dynamic>> save({bool newData=true,bool confirm=true,Map<String,dynamic>? data})=>auth.saveManagementDraft(c,snapshot:data??prepared,baseRevision:0,confirmed:confirm,reviewedForPrivacy:true,newOperationalDataOnly:newData);
  await expectLater(save(newData:false),throwsA(isA<CentralSyncException>()));
  await expectLater(save(confirm:false),throwsA(isA<CentralSyncException>()));
  await expectLater(save(data:{...prepared,'workforceDetails':[]}),throwsA(isA<CentralSyncException>()));
  expect(writes,0);expect((await save())['published'],false);
  conflict=true;await expectLater(save(),throwsA(isA<CentralSyncException>()));conflict=false;
  stale=true;await expectLater(save(),throwsA(isA<CentralSyncException>()));expect(auth.profile,isNull);
 });
}
