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
 print('NEON_DEVICE_AUTH_TEST_OK');
}
