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
 print('NEON_DEVICE_AUTH_TEST_OK');
}
