import 'dart:async';
import 'dart:convert';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';

const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const epoch='sst-homologacao-20261207';
String jwt(String subject)=>'qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':subject,'exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')}.qa';
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() run,String code)async{
 try{await run();}on CentralSyncException catch(e){check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected $code');
}
Future<void> main()async{
 var mode='normal';
 final t=jwt('qa1');
 var calls=0;
 final auth=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
 sender:(method,uri,bearer,body)async{
  calls++;
  check(uri.host=='central.example'&&uri.scheme=='https','trusted origin');
  if(method=='POST'){
   check(uri.path=='/api/v1/auth/device-login'&&bearer==null,'login route');
   check(jsonDecode(body!)['email']=='qa@example.com','email trimmed');
  }else{
   check(uri.path=='/api/v1/device/session'&&bearer==t,'session route');
  }
  if(mode=='denied')return const CentralResponse(403,'');
  final companies=mode=='empty'?[]:[{'id':c,'name':'QA','role':'technician','legacyId':'legacy-a'}];
  return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1',
   'epoch':mode=='epoch'?'different':epoch,'token':t,'profile':{'ok':true,
   'account':mode=='other'?'qa2':'qa1','name':'QA','role':'tecnico',
   'companies':companies,'requiresCompanyAssignment':companies.isEmpty}}));
 });
 final p=await auth.login(' qa@example.com ','qa-password');
 check(p.account=='qa1'&&p.companies.single.id==c,'allowed company');
 await fails(()async{auth.transportFor(other);},'forbidden');
 final transport=auth.transportFor(c,sender:(_,__,___,____)async{
  return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch}));
 });
 await transport.verifyEpoch();
 mode='empty';check((await auth.refreshProfile()).needsCompanyAssignment,'removed company');
 await fails(transport.verifyEpoch,'authentication_required');
 mode='normal';await auth.login('qa@example.com','qa-password');
 mode='denied';await fails(()async{await auth.refreshProfile();},'forbidden');
 check(auth.profile==null,'denied profile clears session');
 mode='other';await fails(()async{await auth.login('qa@example.com','qa-password');},'invalid_profile');
 mode='epoch';await fails(()async{await auth.login('qa@example.com','qa-password');},'epoch_mismatch');
 final pending=Completer<CentralResponse>();
 final closing=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
 sender:(_,__,___,____)=>pending.future);
 final login=closing.login('qa@example.com','qa-password');
 closing.logout();
 pending.complete(CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,
 'token':t,'profile':{'ok':true,'account':'qa1','name':'QA','role':'tecnico','companies':[],'requiresCompanyAssignment':true}})));
 await fails(()async{await login;},'session_closed');
 check(closing.profile==null&&calls>=5,'logout during login');
 // A concurrent refresh must not restore an obsolete membership snapshot.
 final delayed=Completer<CentralResponse>();
 final response=CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,
 'token':t,'profile':{'ok':true,'account':'qa1','name':'QA','role':'tecnico',
 'companies':[],'requiresCompanyAssignment':true}}));
 final guarded=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
 sender:(method,_,__,___)async=>method=='POST'?response:delayed.future);
 await guarded.login('qa@example.com','qa-password');
 final refresh=guarded.refreshProfile();
 await fails(()async{await guarded.refreshProfile();},'authentication_busy');
 guarded.logout();
 delayed.complete(response);
 await fails(()async{await refresh;},'session_closed');
 check(guarded.profile==null,'late refresh cannot reopen session');
 // Original technical library: scoped read, no queued historical writes.
 var libraryMode='normal';
 var libraryCalls=0;
 final library=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
 sender:(method,uri,bearer,body)async{
  if(uri.path=='/api/v1/auth/device-login')return response;
  libraryCalls++;
  check(method=='GET'&&uri.path=='/api/v1/knowledge/models'&&bearer==t&&body==null,'read-only library');
  check(uri.queryParameters['cursor']=='0'&&uri.queryParameters['limit']=='20','library paging');
  if(libraryMode=='denied')return const CentralResponse(403,'');
  return CentralResponse(200,jsonEncode({'ok':true,'data':{'ok':true,
    'items':[], 'accepted':libraryMode=='bad'?[{'id':'unexpected'}]:[],
    'conflicts':[], 'nextCursor':null}}));
 });
 await fails(()async{await library.knowledgeModels(limit:20);},'forbidden');
 await library.login('qa@example.com','qa-password');
 await fails(()async{await library.knowledgeModels(limit:81);},'invalid_request');
 check(libraryCalls==0,'invalid requests do not reach central');
 check((await library.knowledgeModels(limit:20))['items'] is List,'library response');
 libraryMode='bad';
 await fails(()async{await library.knowledgeModels(limit:20);},'invalid_response');
 libraryMode='denied';
 await fails(()async{await library.knowledgeModels(limit:20);},'forbidden');
 check(library.profile==null,'revocation closes session');
 // Original IA transport, selected local company resolved in authenticated profile.
 final aiProfile=CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,
  'token':t,'profile':{'ok':true,'account':'qa1','name':'QA','role':'tecnico',
  'companies':[{'id':c,'name':'QA','role':'technician','legacyId':'legacy-a'}],
  'requiresCompanyAssignment':false}}));
 var aiCalls=0,aiMode='ok';
 final aiPending=Completer<CentralResponse>();
 final ai=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
  sender:(_,__,___,____)async=>aiProfile,
  aiSender:(method,uri,bearer,body)async{
   aiCalls++;
   check(method=='POST'&&uri.path=='/api/v1/companies/'+c+'/ai/assistant'&&bearer==t,'AI scope and auth');
   final data=jsonDecode(body!);
   check(data['companyId']==c&&data['mode']=='checklist_photo'&&data['images'][0]=='qa-image','original payload preserved');
   if(aiMode=='rate')return const CentralResponse(429,'');
   if(aiMode=='pending')return aiPending.future;
   return CentralResponse(200,jsonEncode({'ok':true,'result':{'description':'QA'},'model':'qa'}));
  });
 // CIPA uses the original company mapping and never exposes the bearer to UI.
 var cipaCalls=0;
 final cipa=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
 sender:(method,uri,bearer,body)async{
   if(uri.path=='/api/v1/auth/device-login')return aiProfile;
   cipaCalls++;
   check(method=='GET'&&bearer==t&&body==null&&uri.path=='/api/v1/cipa/staff/companies/'+c+'/mandates','CIPA staff scope');
   return CentralResponse(200,jsonEncode({'ok':true,'items':[{'id':other,'title':'QA'}]}));
 });
 await cipa.login('qa@example.com','qa-password');
 await fails(()async{await cipa.cipaStaffList(other,'mandates');},'forbidden');
 await fails(()async{await cipa.cipaStaffList('legacy-a','../private');},'invalid_request');
 check(cipaCalls==0,'invalid CIPA scopes do not reach server');
 check((await cipa.cipaStaffList('legacy-a','mandates')).single['id']==other,'CIPA mandate list');
 cipa.logout();
 await fails(()async{await cipa.cipaStaffList('legacy-a','mandates');},'authentication_required');
 var profileWrites=0,profileRevision=1;
 final profileAuth=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
   if(uri.path=='/api/v1/auth/device-login')return aiProfile;
   final expected='/api/v1/cipa/staff/companies/'+c+'/mandates/'+other+'/member-profiles';
   check(bearer==t,'member profile bearer');
   if(method=='GET'){check(uri.path==expected,'member profile read');return CentralResponse(200,jsonEncode({'ok':true,'items':[{'member_id':c,'active':true,'cipa_role':'Titular','worker_id':'worker-a','revision':profileRevision}]}));}
   check(method=='PUT'&&uri.path==expected+'/'+c,'member profile route');
   check(jsonDecode(body!)['baseVersion']==1&&jsonDecode(body)['confirmed']==true,'member profile revision');
   profileWrites++;
   return CentralResponse(200,jsonEncode({'ok':true,'item':{'member_id':c,'mandate_id':other,'worker_id':'worker-a','representation':'Empregados','job_title':'QA','revision':2}}));
 });
 await profileAuth.login('qa@example.com','qa-password');
 Future<void> saveProfile({String worker='worker-a',bool confirm=true,int revision=1})async{await profileAuth.cipaSaveMemberProfile('legacy-a',mandateId:other,memberId:c,baseVersion:revision,workerId:worker,representation:'Empregados',jobTitle:'QA',confirmed:confirm);}
 await fails(()=>saveProfile(confirm:false),'invalid_request');
 await fails(()=>saveProfile(worker:'wrong-worker'),'operation_conflict');
 await fails(()=>saveProfile(revision:0),'operation_conflict');
 check(profileWrites==0,'unconfirmed and conflicting profile not sent');
 await saveProfile();check(profileWrites==1,'confirmed profile saved');
 profileRevision=2;await fails(saveProfile,'operation_conflict');
 profileAuth.logout();await fails(saveProfile,'authentication_required');
 var scheduleWrites=0;
 final calendar=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
  if(uri.path=='/api/v1/auth/device-login')return aiProfile;
  check(bearer==t,'calendar bearer');
  if(method=='GET')return CentralResponse(200,jsonEncode({'ok':true,'items':uri.path.endsWith('member-profiles')?[{'member_id':c,'active':true,'profile_ready':true}]:[]}));
  scheduleWrites++;
  final d=jsonDecode(body!) as Map;
  check(method=='PUT'&&d['baseVersion']==0,'calendar creation');
  final meeting=uri.path.contains('/meetings/');
  return CentralResponse(200,jsonEncode({'ok':true,'item':{'id':c,'mandate_id':other,'revision':1,'status':'scheduled',if(meeting)...{'title':d['title'],'kind':d['kind'],'format':d['format'],'location':d['location'],'meet_url':d['meetUrl'],'agenda':d['agenda'],'starts_at':d['startsAt'],'ends_at':d['endsAt']}else...{'member_id':d['memberId'],'sector':d['sector'],'due_on':d['dueOn'],'note':d['note']}}}));
 });
 await calendar.login('qa@example.com','qa-password');
 Future<void> schedule({bool confirmed=true})async{await calendar.cipaScheduleInspection('legacy-a',mandateId:other,scheduleId:c,memberId:c,sector:'Panificação',dueOn:'2027-01-02',note:'QA',confirmed:confirmed);}
 await fails(()=>schedule(confirmed:false),'invalid_request');
 await schedule();
 await calendar.cipaSaveMeeting('legacy-a',mandateId:other,meetingId:c,baseVersion:0,title:'QA',startsAt:'2027-01-02T10:00:00-03:00',endsAt:'2027-01-02T11:00:00-03:00',kind:'ordinary',format:'in_person',location:'QA',meetUrl:'',agenda:'QA',confirmed:true);
 check(scheduleWrites==2,'calendar writes acknowledged');
 await fails(()async{await calendar.cipaCancelInspection('legacy-a',mandateId:other,scheduleId:c,baseVersion:1,confirmed:true);},'operation_conflict');
 check(scheduleWrites==2,'missing cancellation blocked');
 var reviewWrites=0,actionStatus='review_requested';
 final reviewer=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
  if(uri.path=='/api/v1/auth/device-login')return aiProfile;
  check(bearer==t,'review bearer');
  if(method=='GET'&&uri.path.endsWith('work-actions'))return CentralResponse(200,jsonEncode({'ok':true,'items':[{'id':c,'revision':2,'status':actionStatus}]}));
  if(method=='GET'&&uri.path.endsWith('inspection-schedules'))return CentralResponse(200,jsonEncode({'ok':true,'items':[{'id':c,'observation_id':c,'status':'submitted'}]}));
  if(method=='GET'&&uri.path.endsWith('recommendation'))return CentralResponse(200,jsonEncode({'ok':true,'observation':{'id':c,'company_id':c,'mandate_id':other,'status':'Recebido','review_id':null},'reports':[],'history':[],'canReview':true}));
  reviewWrites++;final d=jsonDecode(body!) as Map;
  if(method=='PUT')return CentralResponse(200,jsonEncode({'ok':true,'item':{'id':c,'mandate_id':other,'revision':3,'status':'verified','review_note':d['reviewNote']}}));
  return CentralResponse(200,jsonEncode({'ok':true,'id':c,'status':d['status'],'reviewId':other}));
 });
 await reviewer.login('qa@example.com','qa-password');
 Future<void> review({bool confirmed=true})async{await reviewer.cipaReviewAction('legacy-a',mandateId:other,actionId:c,baseVersion:2,decision:'verify',reviewNote:'QA review',confirmed:confirmed);}
 await fails(()=>review(confirmed:false),'invalid_request');
 actionStatus='open';await fails(review,'operation_conflict');
 actionStatus='review_requested';await review();
 await fails(()async{await reviewer.cipaOrientObservation('legacy-a',mandateId:other,observationId:c,expectedReviewId:null,status:'Validado',feedback:'QA review',confirmed:true);},'invalid_request');
 await reviewer.cipaOrientObservation('legacy-a',mandateId:other,observationId:c,expectedReviewId:null,status:'Orientado',feedback:'QA review',confirmed:true);
 check(reviewWrites==2,'technical reviews and guidance only');
 var actionWrites=0,minutesStatus='draft';
 final creator=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
  if(uri.path=='/api/v1/auth/device-login')return aiProfile;
  if(method=='GET'&&uri.path.endsWith('/meetings'))return CentralResponse(200,jsonEncode({'ok':true,'items':[{'id':c,'status':'held'}]}));
  if(method=='GET'&&uri.path.endsWith('/minutes'))return CentralResponse(200,jsonEncode({'ok':true,'meetingId':c,'revision':2,'item':{'meeting_id':c,'status':minutesStatus,'revision':2,'content':'QA'}}));
  if(method=='GET')return CentralResponse(200,'{"ok":true,"items":[]}');
  actionWrites++;final d=jsonDecode(body!) as Map;
  return CentralResponse(200,jsonEncode({'ok':true,'item':{'id':c,'mandate_id':other,'revision':1,'status':'open','meeting_id':c,'minutes_revision':2,'title':d['title'],'description':d['description'],'responsible':d['responsible'],'due_on':d['dueOn'],'priority':d['priority']}}));
 });
 await creator.login('qa@example.com','qa-password');
 Future<void> createAction()async{await creator.cipaCreateAction('legacy-a',mandateId:other,actionId:c,meetingId:c,minutesRevision:2,title:'QA',description:'QA',responsible:'QA',dueOn:'2027-01-02',priority:'medium',confirmed:true);}
 await fails(createAction,'operation_conflict');minutesStatus='validated';await createAction();check(actionWrites==1,'only validated minutes create action');




 final payload=<String,dynamic>{'mode':'checklist_photo','images':['qa-image']};
 await fails(()async{await ai.originalAi('legacy-a',payload);},'authentication_required');
 await ai.login('qa@example.com','qa-password');
 await fails(()async{await ai.originalAi(other,payload);},'forbidden');
 await fails(()async{await ai.originalAi('legacy-a',{...payload,'companyId':other});},'forbidden');
 await fails(()async{await ai.originalAi('legacy-a',{...payload,'syncKey':'qa'});},'invalid_request');
 check(aiCalls==0,'invalid AI requests not sent');
 check((await ai.originalAi('legacy-a',payload))['ok']==true,'AI response');
 aiMode='rate';await fails(()async{await ai.originalAi(c,payload);},'ai_rate_limit');
 aiMode='pending';final pendingAi=ai.originalAi(c,payload);ai.logout();
 aiPending.complete(CentralResponse(200,jsonEncode({'ok':true,'result':{},'model':'qa'})));
 await fails(()async{await pendingAi;},'session_closed');
 check(aiCalls==3,'AI never automatically retried');
 // Binding the original cache requires the server's explicit legacy identifier.
 var identityCalls=0;
 final mapped=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
  sender:(method,uri,bearer,body)async{
   if(uri.path=='/api/v1/auth/device-login'){
    final data=jsonDecode(aiProfile.body) as Map<String,dynamic>;
    data['profile']['legacyUserId']='original-user-a';
    return CentralResponse(200,jsonEncode(data));
   }
   identityCalls++;
   check(uri.path=='/api/v1/knowledge/models'&&bearer==t,'mapped read');
   return CentralResponse(200,jsonEncode({'ok':true,'data':{'ok':true,'items':[],'accepted':[],'conflicts':[],'nextCursor':null}}));
  });
 await fails(()async{await mapped.knowledgeModelsForLegacyUser('original-user-a');},'forbidden');
 final mp=await mapped.login('qa@example.com','qa-password');
 check(mp.matchesLegacyUser('original-user-a')&&!mp.matchesLegacyUser('qa1'),'exact original identity');
 await fails(()async{await mapped.knowledgeModelsForLegacyUser('other-user');},'forbidden');
 check(identityCalls==0,'other account cannot read');
 await mapped.knowledgeModelsForLegacyUser('original-user-a');
 check(identityCalls==1,'verified local library read');
 mapped.logout();
 await fails(()async{await mapped.knowledgeModelsForLegacyUser('original-user-a');},'forbidden');

 // Original company registration regression: administrative bootstrap from an
 // empty profile, exact server confirmation, and no unauthorized POST.
 var companyWrites=0, companyReads=0;
 var companyExists=false, invalidCompanyReply=false, admin=true;
 Map<String,dynamic> companyProfile()=>{'ok':true,'account':'qa1','name':'QA',
  'role':admin?'admin':'tecnico','globalLegacyAccess':admin,
  'legacyUserId':'original-user-a','requiresCompanyAssignment':!companyExists,
  'companies':companyExists?[{'id':c,'legacyId':'new-company','name':'QA Company','cnpj':'11222333000181',
   'role':'auditar_admin'}]:[]};
 CentralResponse companySession()=>CentralResponse(200,jsonEncode({'ok':true,
  'protocol':'sst-sync-v1','epoch':epoch,'token':t,'profile':companyProfile()}));
 final companyAuth=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
  sender:(method,uri,bearer,body)async{
   if(uri.path=='/api/v1/auth/device-login')return companySession();
   if(uri.path=='/api/v1/device/session'){
    companyReads++;
    check(method=='GET'&&bearer==t&&body==null,'company profile refresh');
    return companySession();
   }
   companyWrites++;
   check(method=='POST'&&uri.path=='/api/v1/device/companies'&&bearer==t,
     'protected original company route');
   final payload=jsonDecode(body!);
   check(payload['legacyId']=='new-company'&&payload['name']=='QA Company'&&
      payload['cnpj']=='11222333000181','original identity and CNPJ preserved');
   final created=!companyExists;
   companyExists=true;
   return CentralResponse(200,jsonEncode({'ok':true,'created':created,'company':{
    'id':c,'legacyId':invalidCompanyReply?'different':'new-company',
    'name':'QA Company','cnpj':'11222333000181','role':'auditar_admin'}}));
  });
 await fails(()async{await companyAuth.createOriginalCompany('new-company','QA Company','11222333000181');},'forbidden');
 admin=false;
 await companyAuth.login('qa@example.com','qa-password');
 await fails(()async{await companyAuth.createOriginalCompany('new-company','QA Company','11222333000181');},'forbidden');
 companyAuth.logout();
 admin=true;
 final emptyAdmin=await companyAuth.login('qa@example.com','qa-password');
 check(emptyAdmin.globalAdmin&&emptyAdmin.companies.isEmpty,'admin can bootstrap empty base');
 await fails(()async{await companyAuth.createOriginalCompany('new-company','QA Company','123');},'invalid_request');
 check(companyWrites==0,'unauthorized and invalid requests never reach company route');
 final created=await companyAuth.createOriginalCompany('new-company','QA Company','11222333000181');
 check(created.id==c&&created.legacyId=='new-company'&&created.cnpj=='11222333000181'&&companyReads==1&&companyWrites==1,
   'server-confirmed company with refreshed access');
 final retried=await companyAuth.createOriginalCompany('new-company','QA Company','11222333000181');
 check(retried.id==created.id&&companyReads==2&&companyWrites==2,'idempotent confirmation accepted');
 invalidCompanyReply=true;
 await fails(()async{await companyAuth.createOriginalCompany('new-company','QA Company','11222333000181');},'invalid_response');
 check(companyReads==2,'mismatched response cannot grant local membership');
 companyAuth.logout();
 await fails(()async{await companyAuth.createOriginalCompany('new-company','QA Company','11222333000181');},'forbidden');
 check(companyWrites==3,'closed session cannot create companies');

 // Original admin directory: only verified global administration, bounded page,
 // no write methods, malformed replies rejected, and no stale response after logout.
 var directoryReads=0, directoryBad=false;
 final directory=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
  sender:(method,uri,bearer,body)async{
   if(uri.path=='/api/v1/auth/device-login')return companySession();
   directoryReads++;
   check(method=='GET'&&uri.path=='/api/v1/device/admin/users'&&bearer==t&&body==null,'directory read only');
   check(uri.queryParameters['limit']=='10'&&uri.queryParameters['offset']=='0','bounded page');
   return CentralResponse(200,jsonEncode({'ok':true,'readOnly':!directoryBad,'limit':10,'offset':0,'items':[
    {'id':c,'name':'QA','role':'tecnico','active':false,'legacyActive':true,'allCompanies':false}
   ]}));
  });
 await fails(()async{await directory.originalAdminUsers(limit:10);},'forbidden');
 admin=false;await directory.login('qa@example.com','qa-password');
 await fails(()async{await directory.originalAdminUsers(limit:10);},'forbidden');
 directory.logout();admin=true;await directory.login('qa@example.com','qa-password');
 await fails(()async{await directory.originalAdminUsers(limit:101);},'invalid_request');
 check(directoryReads==0,'invalid and non-admin reads never reach API');
 final dir=await directory.originalAdminUsers(limit:10);
 check(dir.length==1&&dir.single['active']==false,'directory rows preserved');
 directoryBad=true;await fails(()async{await directory.originalAdminUsers(limit:10);},'invalid_response');
 directory.logout();await fails(()async{await directory.originalAdminUsers(limit:10);},'forbidden');
 check(directoryReads==2,'closed session cannot read directory');
 // Registration uses only the global administrative session and exact response.
 var registrationCalls=0, registrationBad=false;
 final registration=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
  sender:(method,uri,bearer,body)async{
   if(uri.path=='/api/v1/auth/device-login')return companySession();
   registrationCalls++;check(bearer==t,'registration bearer');
   if(uri.path.endsWith('/by-email')){
    check(method=='POST','email registration method');
    final b=jsonDecode(body!);
    check(b['email']=='qa@example.invalid'&&b['name']=='QA Técnico'&&b['companyIds'].single==c&&!b.containsKey('password'),'email registration fields');
    return CentralResponse(200,jsonEncode({'ok':true,'id':other,'role':'tecnico','active':registrationBad,'created':true,'activationRequired':true,'companyIds':[c]}));
   }
   check(uri.path=='/api/v1/device/admin/technicians/'+other,'exact technician');
   if(method=='GET'){
    check(body==null,'detail has no body');
    return CentralResponse(200,jsonEncode({'ok':true,'id':other,'editable':true,'name':'QA Técnico','role':'tecnico','active':false,'companyIds':[c]}));
   }
   check(method=='PUT','edit method');
   final b=jsonDecode(body!);
   return CentralResponse(200,jsonEncode({'ok':true,'id':other,'role':'tecnico','name':b['name'],'active':b['active'],'companyIds':registrationBad?[other]:b['companyIds']}));
  });
 await fails(()async{await registration.prepareOriginalTechnician('qa@example.invalid','QA Técnico',[c]);},'forbidden');
 admin=false;await registration.login('qa@example.com','qa-password');
 await fails(()async{await registration.originalTechnicianDetail(other);},'forbidden');
 admin=true;await registration.login('qa@example.com','qa-password');
 await fails(()async{await registration.prepareOriginalTechnician('qa@example.invalid','QA Técnico',[c,c]);},'invalid_request');
 check(registrationCalls==0,'no unauthorized request');
 final prepared=await registration.prepareOriginalTechnician(' QA@EXAMPLE.INVALID ','QA Técnico',[c]);
 check(prepared['active']==false,'explicit separate activation');
 final detail=await registration.originalTechnicianDetail(other);
 check(detail['editable']==true&&detail['companyIds'].single==c,'exact link list');
 await registration.editOriginalTechnician(other,'QA Técnico',[c],true);
 await registration.editOriginalTechnician(other,'QA Técnico',[c],false);
 registrationBad=true;
 await fails(()async{await registration.prepareOriginalTechnician('qa@example.invalid','QA Técnico',[c]);},'invalid_response');
 await fails(()async{await registration.editOriginalTechnician(other,'QA Técnico',[c],true);},'invalid_response');
 registration.logout();
 await fails(()async{await registration.originalTechnicianDetail(other);},'forbidden');
 check(registrationCalls==6,'no requests after logout');
 // New company lifecycle: exact administrative scope and verified status.
 var lifecycleActive=true, lifecycleCalls=0, badLifecycle=false;
 final lifecycle=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
   sender:(method,uri,bearer,body)async{
     if(uri.path=='/api/v1/auth/device-login'||uri.path=='/api/v1/device/session'){
       final p=companyProfile();
       p['companies']=lifecycleActive?[{'id':c,'legacyId':'qa-company','name':'QA Company','role':'auditar_admin'}]:[];
       p['requiresCompanyAssignment']=!lifecycleActive;
       return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':t,'profile':p}));
     }
     lifecycleCalls++;check(bearer==t,'company lifecycle token');
     if(uri.path=='/api/v1/device/admin/company-directory'){
       check(method=='GET'&&body==null&&uri.queryParameters['limit']=='20'&&uri.queryParameters['offset']=='0','company directory paging');
       return CentralResponse(200,jsonEncode({'ok':true,'limit':20,'offset':0,'items':[{'id':c,'legacyId':'qa-company','name':'QA Company','active':lifecycleActive,'lifecycleEligible':!badLifecycle}]}));
     }
     check(uri.path=='/api/v1/device/admin/company-directory/'+c+'/status'&&method=='PUT','exact lifecycle path');
     lifecycleActive=jsonDecode(body!)['active'] as bool;
     return CentralResponse(200,jsonEncode({'ok':true,'id':c,'active':badLifecycle?!lifecycleActive:lifecycleActive}));
   });
 admin=false;await lifecycle.login('qa@example.com','qa-password');
 await fails(()async{await lifecycle.originalCompanyDirectory(limit:20);},'forbidden');
 admin=true;await lifecycle.login('qa@example.com','qa-password');
 check(lifecycleCalls==0,'non-admin directory denied locally');
 check((await lifecycle.originalCompanyDirectory(limit:20)).single['active']==true,'active directory');
 await lifecycle.setOriginalCompanyActive(c,false);
 check(lifecycle.profile!.companies.isEmpty,'archived company absent from profile');
 check((await lifecycle.originalCompanyDirectory(limit:20)).single['active']==false,'archived directory');
 badLifecycle=true;
 await fails(()async{await lifecycle.originalCompanyDirectory(limit:20);},'invalid_response');
 badLifecycle=false;
 await lifecycle.setOriginalCompanyActive(c,true);
 check(lifecycle.profile!.companies.single.id==c,'restored company in profile');
 lifecycle.logout();
 await fails(()async{await lifecycle.setOriginalCompanyActive(c,false);},'forbidden');
 check(lifecycleCalls==5,'closed session cannot write');
 // Invitation request is never an email delivery or activation confirmation.
 var inviteCalls=0,inviteBad=false;
 final invitation=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
   sender:(method,uri,bearer,body)async{
     if(uri.path=='/api/v1/auth/device-login')return companySession();
     inviteCalls++;check(bearer==t,'invite bearer');
     final row={'id':other,'email':'qa@example.invalid','name':'QA Técnico','companyIds':[c],'status':'pending','expiresAt':'2026-12-16T00:00:00Z'};
     if(uri.path=='/api/v1/device/admin/technician-invites'){
       if(method=='GET'){
         check(body==null&&uri.queryParameters['limit']=='10','paged invite list');
         return CentralResponse(200,jsonEncode({'ok':true,'limit':10,'offset':0,'items':[{...row,'identityId':inviteBad?c:null}]}));
       }
       final b=jsonDecode(body!);check(method=='POST'&&b['email']=='qa@example.invalid'&&!b.containsKey('password'),'exact invitation fields');
       return CentralResponse(200,jsonEncode({'ok':true,...row,'emailSent':inviteBad}));
     }
     check(uri.path=='/api/v1/device/admin/technician-invites/'+other&&method=='POST','exact invitation action');
     final complete=jsonDecode(body!)['action']=='complete';
     return CentralResponse(200,jsonEncode({'ok':true,'id':other,'status':complete?'completed':'cancelled','identityId':complete?c:null}));
   });
 admin=false;await invitation.login('qa@example.com','qa-password');
 await fails(()async{await invitation.createTechnicianInvitation('qa@example.invalid','QA Técnico',[c]);},'forbidden');
 admin=true;await invitation.login('qa@example.com','qa-password');
 await fails(()async{await invitation.createTechnicianInvitation('qa@example.invalid','QA Técnico',[c,c]);},'invalid_request');
 check(inviteCalls==0,'invalid and forbidden requests blocked locally');
 check((await invitation.createTechnicianInvitation(' QA@EXAMPLE.INVALID ','QA Técnico',[c]))['emailSent']==false,'no false delivery');
 check((await invitation.technicianInvitations(limit:10)).single['status']=='pending','pending invitation list');
 await invitation.finishTechnicianInvitation(other,'complete');
 await invitation.finishTechnicianInvitation(other,'cancel');
 inviteBad=true;
 await fails(()async{await invitation.createTechnicianInvitation('qa@example.invalid','QA Técnico',[c]);},'invalid_response');
 await fails(()async{await invitation.technicianInvitations(limit:10);},'invalid_response');
 invitation.logout();
 await fails(()async{await invitation.finishTechnicianInvitation(other,'complete');},'forbidden');
 check(inviteCalls==6,'closed session cannot conclude invite');
 print('NEON_DEVICE_AUTH_TEST_OK');
 var delegationWrites=0,delegationVersion=0;
 final delegator=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
  if(uri.path=='/api/v1/auth/device-login')return aiProfile;
  if(method=='GET'&&uri.path.endsWith('/meetings'))return CentralResponse(200,jsonEncode({'ok':true,'items':[{'id':c,'status':'scheduled'}]}));
  if(method=='GET'&&uri.path.endsWith('/member-profiles'))return CentralResponse(200,jsonEncode({'ok':true,'items':[{'member_id':c,'active':true,'profile_ready':true}]}));
  if(method=='GET'&&uri.path.endsWith('/attendance-validator'))return CentralResponse(200,jsonEncode({'ok':true,'meetingId':c,'meetingStatus':'scheduled','revision':delegationVersion,'memberId':delegationVersion==0?null:c}));
  delegationWrites++;delegationVersion=1;
  return CentralResponse(200,jsonEncode({'ok':true,'meetingId':c,'memberId':c,'revision':1}));
 });
 await delegator.login('qa@example.com','qa-password');
 Future<void> assign(int version,{bool confirmed=true})async{await delegator.cipaAssignAttendanceValidator('legacy-a',mandateId:other,meetingId:c,memberId:c,baseVersion:version,confirmed:confirmed);}
 await fails(()=>assign(0,confirmed:false),'invalid_request');
 await assign(0);await fails(()=>assign(0),'operation_conflict');check(delegationWrites==1,'validator assigned only with current revision');

}
