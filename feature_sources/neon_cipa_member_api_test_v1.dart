import 'dart:convert';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:auditar_cipa_membro/services/neon_cipa_member_api.dart';
const u='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',c='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',m='cccccccc-cccc-4ccc-cccc-cccccccccccc',l='dddddddd-dddd-4ddd-dddd-dddddddddddd',id='eeeeeeee-eeee-4eee-eeee-eeeeeeeeeeee',other='ffffffff-ffff-4fff-ffff-ffffffffffff';
const profile={'userId':u,'companyId':c,'mandateId':m,'memberId':l,'workerId':'worker','fullName':'QA','cipaRole':'Titular','representation':'Empregados','profileReady':true};
Map<String,dynamic> row(String member)=>{'id':id,'companyId':c,'mandateId':m,'assignedMemberId':member,'title':'Vistoria: Panificação','status':'Programada','revision':1};
http.Response qaJson(Map<String,dynamic> data)=>http.Response.bytes(utf8.encode(jsonEncode(data)),200,headers:{'content-type':'application/json; charset=utf-8'});
void main(){
 test('Neon member preserves original DTO, scoped rows, explicit revision and logout',()async{
  var sent=0,revoked=false;
  final api=NeonCipaMemberApi(endpoint:'https://qa.example',client:MockClient((req)async{
   expect(req.followRedirects,false);
   if(req.url.path.endsWith('/login'))return qaJson({'ok':true,'protocol':'cipa-member-v2','profile':profile,'token':'qa.qa.qa'});
   expect(req.headers['Authorization'],'Bearer qa.qa.qa');
   if(revoked)return http.Response('{}',403);
   if(req.url.path.endsWith('/dashboard'))return qaJson({'ok':true,'protocol':'cipa-member-v2','memberOnly':true,'profile':profile,'companyName':'QA','mandateTitle':'QA','meetings':[],'actions':[],'documents':[],'observations':[],'reminders':[],'scheduledInspections':[row(l),row(other)]});
   expect(req.url.path,'/api/v1/companies/'+c+'/cipa/mandates/'+m+'/inspection-schedules/'+id+'/submit');
   expect(jsonDecode(req.body)['baseVersion'],1);sent++;return http.Response('{"ok":true}',200);
  }));
  final v=await api.login('qa@example.com','qa');
  expect(v.scheduledInspections.length,1);
  await api.observeScheduled(id,'QA','QA observation');
  expect(sent,1);
  await expectLater(api.observeScheduled(id,'QA','QA observation'),throwsStateError);
  revoked=true;
  await expectLater(api.dashboard(),throwsStateError);
  expect(api.hasSession,false);api.dispose();
 });
 test('incomplete confirmed profile fails closed',()async{
  final api=NeonCipaMemberApi(endpoint:'https://qa.example',client:MockClient((req)async=>qaJson({'ok':true,'protocol':'cipa-member-v2','profile':{...profile,'profileReady':false},'token':'qa.qa.qa'})));
  await expectLater(api.login('qa@example.com','qa'),throwsStateError);expect(api.hasSession,false);api.dispose();
 });

 test('designated member meeting endpoints preserve revision and fingerprint',()async{
  final calls=<String>[];
  final api=NeonCipaMemberApi(endpoint:'https://qa.example',client:MockClient((req)async{
   final path=req.url.path;
   if(path.endsWith('/login'))return qaJson({'ok':true,'protocol':'cipa-member-v2','profile':profile,'token':'qa.qa.qa'});
   if(path.endsWith('/dashboard'))return qaJson({'ok':true,'protocol':'cipa-member-v2','memberOnly':true,'profile':profile,'meetings':[{...row(l),'canValidate':true,'title':'QA meeting'}],'actions':[],'documents':[],'observations':[],'reminders':[],'scheduledInspections':[]});
   calls.add(path);
   final data=jsonDecode(req.body) as Map;
   if(path.endsWith('/confirm-held'))expect(data,{'confirmed':true});
   if(path.contains('/attendance/'))expect(data['baseVersion'],0);
   if(path.endsWith('/minutes/validate')){expect(data['baseVersion'],1);expect(data['attendanceFingerprint'],'a'*64);expect(data['confirmed'],true);}
   return http.Response('{"ok":true}',200);
  }));
  await api.login('qa@example.com','qa');
  await api.confirmMeetingHeld(id);
  await api.saveAttendance(id,l,0,'present','online','');
  await api.saveMinutes(id,0,'QA decisions');
  await api.validateMinutes(id,1,'a'*64);
  expect(calls.length,4);api.dispose();
 });

 test('server reminders are scoped and prioritized; no delivery claimed',()async{
  final api=NeonCipaMemberApi(endpoint:'https://qa.example',client:MockClient((req)async{
   if(req.url.path.endsWith('/login'))return qaJson({'ok':true,'protocol':'cipa-member-v2','profile':profile,'token':'qa.qa.qa'});
   return qaJson({'ok':true,'protocol':'cipa-member-v2','memberOnly':true,'profile':profile,'meetings':[],'actions':[],'documents':[],'observations':[],'scheduledInspections':[],
    'remindersTotal':2,'remindersTruncated':false,'reminderDate':'2026-12-08','pushConfigured':false,'reminders':[
     {...row(l),'title':'Reunião próxima','urgency':3,'dueDate':'2026-12-10'},
     {...row(l),'id':other,'title':'Vistoria atrasada','urgency':1,'dueDate':'2026-12-07'},
     {...row(other),'id':u,'title':'Outro membro','urgency':1}
    ]});
  }));
  final v=await api.login('qa@example.com','qa');
  expect(v.reminders.length,2);expect(v.reminders.first.title,'Vistoria atrasada');
  expect(v.pendingReminders,2);expect(v.reminderDate,'2026-12-08');api.dispose();
 });

 test('draft keys isolate origin, account, company, mandate, member, kind and record',()async{
  Future<List<String>> keys({String origin='https://qa.example',String user=u,String company=c,String mandate=m,String member=l})async{
   final p={...profile,'userId':user,'companyId':company,'mandateId':mandate,'memberId':member};
   final record={...row(member),'companyId':company,'mandateId':mandate};
   final api=NeonCipaMemberApi(endpoint:origin,client:MockClient((req)async{
    if(req.url.path.endsWith('/login'))return qaJson({'ok':true,'protocol':'cipa-member-v2','profile':p,'token':'qa.qa.qa'});
    return qaJson({'ok':true,'protocol':'cipa-member-v2','memberOnly':true,'profile':p,
     'meetings':[{...record,'canValidate':true}],'actions':[{...record,'status':'open'}],'documents':[],'observations':[],'reminders':[],'scheduledInspections':[record,{...record,'id':other}]});
   }));
   await api.login('qa@example.com','qa');
   final inspection=api.workDraftContext(id,inspection:true);
   expect(inspection.revision,1);
   final result=[inspection.key,api.workDraftContext(id,inspection:false).key,api.minutesDraftKey(id),api.workDraftContext(other,inspection:true).key,api.attendanceDraftKey(id)];
   expect(result.toSet().length,5);
   expect(()=>api.workDraftContext(u,inspection:true),throwsStateError);
   api.logout();
   expect(()=>api.workDraftContext(id,inspection:true),throwsStateError);
   expect(()=>api.minutesDraftKey(id),throwsStateError);
   expect(()=>api.attendanceDraftKey(id),throwsStateError);
   api.dispose();return result;
  }
  final original=await keys();
  expect(await keys(),original);
  for(final changed in [await keys(origin:'https://other.example'),await keys(user:other),await keys(company:other),await keys(mandate:other),await keys(member:other)]){
   expect(original.toSet().intersection(changed.toSet()),isEmpty);
  }
 });
 test('expected draft revision blocks stale inspection and progress before HTTP mutation',()async{
  var rev=1,writes=0;
  final api=NeonCipaMemberApi(endpoint:'https://qa.example',client:MockClient((req)async{
   if(req.url.path.endsWith('/login'))return qaJson({'ok':true,'protocol':'cipa-member-v2','profile':profile,'token':'qa.qa.qa'});
   if(req.url.path.endsWith('/dashboard'))return qaJson({'ok':true,'protocol':'cipa-member-v2','memberOnly':true,'profile':profile,'meetings':[],'actions':[{...row(l),'status':'open','revision':rev}],'documents':[],'observations':[],'reminders':[],'scheduledInspections':[{...row(l),'revision':rev}]});
   writes++;expect(jsonDecode(req.body)['baseVersion'],2);return qaJson({'ok':true});
  }));
  await api.login('qa@example.com','qa');
  final draft=api.workDraftContext(id,inspection:true);
  rev=2;await api.dashboard();
  await expectLater(api.observeScheduled(id,'QA','QA inspection',expectedRevision:draft.revision),throwsStateError);
  await expectLater(api.progress(id,'QA progress',expectedRevision:draft.revision),throwsStateError);
  expect(writes,0);
  await api.progress(id,'QA progress',expectedRevision:2);expect(writes,1);
  api.dispose();
 });

 test('late PDF rejection cannot revoke a newer member session',()async{
  final delayed=Completer<http.Response>(),started=Completer<void>();
  var revocations=0;
  final api=NeonCipaMemberApi(endpoint:'https://qa.example',onSessionRevoked:()=>revocations++,client:MockClient((req)async{
   if(req.url.path.endsWith('/login'))return qaJson({'ok':true,'protocol':'cipa-member-v2','profile':profile,'token':'qa.qa.qa'});
   if(req.url.path.endsWith('/dashboard'))return qaJson({'ok':true,'protocol':'cipa-member-v2','memberOnly':true,'profile':profile,'meetings':[],'actions':[],'documents':[{...row(l),'canExport':true}],'observations':[],'reminders':[],'scheduledInspections':[]});
   if(req.url.path.endsWith('/pdf')){started.complete();return delayed.future;}
   throw StateError('unexpected request');
  }));
  await api.login('qa@example.com','qa');
  final old=api.downloadPublication(id);
  final rejection=expectLater(old,throwsStateError);
  await started.future;
  api.logout();await api.login('qa@example.com','qa');
  delayed.complete(http.Response('{}',403));
  await rejection;
  expect(api.hasSession,true);expect(revocations,0);
  api.dispose();
 });

}
