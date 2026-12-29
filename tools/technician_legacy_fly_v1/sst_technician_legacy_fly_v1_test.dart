import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import '../lib/neon_pilot/neon_device_auth_v1.dart';
import '../lib/neon_pilot/neon_sync_transport_v1.dart';
import '../lib/services/apps_script_http.dart';

void main(){
 const company='00000000-0000-4000-8000-0000000000c1';
 const epoch='sst-homologacao-fly-20261223';
 const route='https://auditar-sst-qa.fly.dev/api/v1/technician/legacy/agenda_tecnicos_v1';
 final token='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'tech','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')}.qa';
 late List<List<String?>> sent;
 late NeonDeviceAuth auth;
 late CentralResponse Function(String? body) answer;
 Future<CentralResponse> reply(String method,Uri uri,String? bearer,String? body)async{
  if(uri.path=='/api/v1/auth/device-login'){
   return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'tech','name':'Técnico',
    'role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':company,'name':'Empresa','role':'technician','legacyId':'local-company'}]}}));
  }
  sent.add([method,uri.toString(),bearer,body]);
  return answer(body);
 }
 Matcher code(String c)=>throwsA(isA<CentralSyncException>().having((e)=>e.code,'code',c));
 setUp(()async{
  sent=[];
  answer=(_)=>CentralResponse(200,jsonEncode({'ok':true,'tasks':[],'truncated':false}));
  auth=NeonDeviceAuth(origin:Uri.parse('https://auditar-sst-qa.fly.dev'),epoch:epoch,sender:reply);
  await auth.login('tech@qa.test','senha de teste');
 });

 test('only actions with a route on the central are allowed',(){
  expect(NeonDeviceAuth.technicianLegacyActions,{'agenda_tecnicos_v1','client_treatment_v2','worksite_followup_sync_v1','company_groups_sync_v1'});
 });

 test('the agenda goes to its own route as the same JSON, without the action or any token',()async{
  final r=await auth.technicianLegacyAction('agenda_tecnicos_v1',
   {'action':'agenda_tecnicos_v1','authToken':'','sessionToken':'','operation':'list','companyId':'local-company'});
  expect(r,{'ok':true,'tasks':[],'truncated':false});
  expect(sent,[['POST',route,token,'{"operation":"list","companyId":"local-company"}']]);
 });

 test('treatments go to their own route with the mode and record as sent',()async{
  answer=(_)=>CentralResponse(200,jsonEncode({'ok':true,'id':'treat_req-00000001','at':'2026-12-29T18:00:00Z'}));
  final record={'type':'mensagem','message':'Bom dia','responsible':'','dueDate':'','actionId':'','requestId':'req-00000001'};
  final r=await auth.technicianLegacyAction('client_treatment_v2',
   {'action':'client_treatment_v2','authToken':'','mode':'post','companyId':'local-company','topicId':'GERAL','record':record});
  expect(r['id'],'treat_req-00000001');
  expect(sent.single[1],'https://auditar-sst-qa.fly.dev/api/v1/technician/legacy/client_treatment_v2');
  expect(jsonDecode(sent.single[3]!),{'mode':'post','companyId':'local-company','topicId':'GERAL','record':record});
 });

 test('worksite and company organization preserve the legacy JSON and accept larger batches',()async{
  final diary={'phase':'Estrutura','status':'Em andamento','progress':30,'log':List.generate(30,(_)=>{'at':'2026-12-29T12:00:00Z','type':'Visita','note':'a'*700})};
  final work={'mode':'save','companyId':'local-company','baseVersion':0,'record':diary};
  final conflict={'ok':false,'code':'WORKSITE_CONFLICT','message':'A obra mudou em outro aparelho.','version':1,'record':diary};
  answer=(_)=>CentralResponse(200,jsonEncode(conflict));
  expect(await auth.technicianLegacyAction('worksite_followup_sync_v1',{'action':'worksite_followup_sync_v1','authToken':'',...work}),conflict);
  expect(sent.last[1],'https://auditar-sst-qa.fly.dev/api/v1/technician/legacy/worksite_followup_sync_v1');
  expect(jsonDecode(sent.last[3]!),work);
  final groups={'changes':List.generate(250,(i)=>{'companyId':'test-$i','group':'Grupo','type':'Obra','alias':'Unidade','baseVersion':0})};
  answer=(_)=>const CentralResponse(200,'{"ok":true,"items":[]}');
  expect((await auth.technicianLegacyAction('company_groups_sync_v1',groups))['ok'],true);
  expect(sent.last[1],'https://auditar-sst-qa.fly.dev/api/v1/technician/legacy/company_groups_sync_v1');
  expect(jsonDecode(sent.last[3]!),groups);
  await expectLater(auth.technicianLegacyAction('worksite_followup_sync_v1',{'record':'x'*300001}),code('invalid_request'));
  await expectLater(auth.technicianLegacyAction('company_groups_sync_v1',{'changes':'x'*512001}),code('invalid_request'));
  expect(sent.length,2);
 });

 test('a refusal from the central comes back with its code and message',()async{
  answer=(_)=>CentralResponse(200,jsonEncode({'ok':false,'code':'REASON_REQUIRED','message':'Informe o motivo ou o resumo do serviço, de 5 a 500 caracteres.'}));
  final r=await auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'status','taskId':'x','status':'done'});
  expect(r,{'ok':false,'code':'REASON_REQUIRED','message':'Informe o motivo ou o resumo do serviço, de 5 a 500 caracteres.'});
 });

 test('other actions, tokens in the body or a closed session never leave the device',()async{
  await expectLater(auth.technicianLegacyAction('auth_users_list',{'operation':'list'}),code('forbidden'));
  await expectLater(auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'list','password':'x'}),code('invalid_request'));
  await expectLater(auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'list','description':'y'*16001}),code('invalid_request'));
  auth.logout();
  await expectLater(auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'list'}),code('authentication_required'));
  expect(sent,isEmpty);
 });

 test('HTTP errors become central codes; an answer without ok is refused; 401 closes the session',()async{
  for(final (status,expected) in [(403,'forbidden'),(503,'central_not_ready'),(500,'request_failed'),(413,'request_failed')]){
   answer=(_)=>CentralResponse(status,'{"ok":false}');
   await expectLater(auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'list'}),code(expected));
  }
  answer=(_)=>const CentralResponse(200,'{"tasks":[]}');
  await expectLater(auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'list'}),code('invalid_response'));
  answer=(_)=>const CentralResponse(200,'[]');
  await expectLater(auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'list'}),code('invalid_response'));
  expect(auth.profile,isNotNull);
  answer=(_)=>const CentralResponse(401,'{}');
  await expectLater(auth.technicianLegacyAction('agenda_tecnicos_v1',{'operation':'list'}),code('authentication_required'));
  expect(auth.profile,isNull);
 });

 test('the old transport answer keeps accents; central failures become Portuguese errors',()async{
  final ok=await legacyCentralResponse(()async=>{'ok':true,'message':'Serviço concluído'});
  expect(ok.statusCode,200);
  expect(jsonDecode(ok.body),{'ok':true,'message':'Serviço concluído'});
  final refused=await legacyCentralResponse(()async=>{'ok':false,'code':'TOPIC_UNAVAILABLE','message':'Ocorrência não está publicada para esta empresa.'});
  expect(refused.statusCode,200);
  expect(jsonDecode(refused.body)['message'],'Ocorrência não está publicada para esta empresa.');
  // Connection and session failures stay errors, so device queues keep the send.
  await expectLater(legacyCentralResponse(()async=>throw const CentralSyncException('forbidden')),
   throwsA(isA<StateError>().having((e)=>e.message,'message','Sem permissão para esta ação.')));
  await expectLater(legacyCentralResponse(()async=>throw const CentralSyncException('connection_unavailable')),
   throwsA(isA<StateError>().having((e)=>e.message,'message','Sem conexão com a Central. Verifique a internet e tente de novo.')));
  expect(legacyCentralMessage('session_closed'),'Sessão encerrada. Entre novamente.');
  expect(legacyCentralMessage('anything'),'Não foi possível concluir na Central. Tente de novo.');
 });
}
