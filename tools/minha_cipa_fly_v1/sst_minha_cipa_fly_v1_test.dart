import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import '../lib/neon_pilot/neon_device_auth_v1.dart';
import '../lib/neon_pilot/neon_sync_transport_v1.dart';

void main(){
 const company='00000000-0000-4000-8000-0000000000c1',mandate='00000000-0000-4000-8000-0000000000a1',invite='00000000-0000-4000-8000-0000000000e1';
 const epoch='sst-homologacao-fly-20261223';
 final token='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'tech','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')}.qa';
 late List<List<String?>> sent;
 late NeonDeviceAuth auth;
 Future<CentralResponse> reply(String method,Uri uri,String? bearer,String? body)async{
  sent.add([method,uri.path,body]);
  if(uri.path=='/api/v1/auth/device-login'){
   return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'tech','name':'Técnico',
    'role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':company,'name':'Empresa','role':'technician','legacyId':'local-company'}]}}));
  }
  expect(bearer,token);
  if(method=='PUT'&&uri.path.endsWith('/mandates/'+mandate)){
   final d=jsonDecode(body!);
   return CentralResponse(200,jsonEncode({'ok':true,'item':{'id':mandate,'title':d['title'],'status':d['status'],'revision':1}}));
  }
  if(method=='GET'&&uri.path.endsWith('/member-invites'))return CentralResponse(200,jsonEncode({'ok':true,'companyId':company,'mandateId':mandate,'invites':[{'id':invite,'email':'maria@empresa.com','status':'pending'},{'id':'bad','email':'x'}]}));
  if(method=='POST'&&uri.path.endsWith('/member-invites'))return CentralResponse(200,jsonEncode({'ok':true,'id':invite,'status':'pending','expiresAt':'2027-01-11T00:00:00Z'}));
  if(method=='POST'&&uri.path.endsWith('/cancel'))return CentralResponse(200,jsonEncode({'ok':true,'id':invite,'status':'cancelled'}));
  return const CentralResponse(409,'{}');
 }
 setUp(()async{
  sent=[];
  auth=NeonDeviceAuth(origin:Uri.parse('https://auditar-sst-qa.fly.dev'),epoch:epoch,sender:reply);
  await auth.login('tech@qa.test','senha de teste');
 });
 test('mandates and invitations go to the staff routes of the signed-in technician company',()async{
  final m=await auth.cipaCreateMandate('local-company',mandateId:mandate,title:' CIPA 2027 ',startsOn:'2027-01-01',endsOn:'2027-12-31',active:true,confirmed:true);
  expect(m['revision'],1);
  final list=await auth.cipaMemberInvites('local-company',mandateId:mandate);
  expect(list.map((x)=>x['email']).toList(),['maria@empresa.com']);
  await auth.cipaInviteMember('local-company',mandateId:mandate,email:' Maria@Empresa.com ',workerId:'w-1',role:'Titular',representation:'Empregados',jobTitle:' Operadora ',confirmed:true);
  await auth.cipaCancelMemberInvite(company,inviteId:invite,confirmed:true);
  const base='/api/v1/cipa/staff/companies/$company/';
  expect(sent.skip(1).map((x)=>'${x[0]} ${x[1]}').toList(),['PUT ${base}mandates/$mandate','GET ${base}mandates/$mandate/member-invites',
   'POST ${base}mandates/$mandate/member-invites','POST ${base}member-invites/$invite/cancel']);
  expect(jsonDecode(sent[1][2]!),{'baseVersion':0,'establishmentKey':'matriz','title':'CIPA 2027','startsOn':'2027-01-01','endsOn':'2027-12-31','status':'active','notes':''});
  expect(sent[2][2],isNull);
  expect(jsonDecode(sent[3][2]!),{'email':'maria@empresa.com','workerId':'w-1','role':'Titular','representation':'Empregados','jobTitle':'Operadora'});
  expect(sent[4][2],'{}');
 });
 test('invalid requests and other companies never leave the device',()async{
  Future<void> refused(Future<Object?> Function() call)async{await expectLater(call(),throwsA(isA<CentralSyncException>()));}
  await refused(()=>auth.cipaCreateMandate('local-company',mandateId:mandate,title:'CIPA',startsOn:'2027-02-30',endsOn:'2027-12-31',active:true,confirmed:true));
  await refused(()=>auth.cipaCreateMandate('local-company',mandateId:mandate,title:'CIPA',startsOn:'2027-12-31',endsOn:'2027-01-01',active:true,confirmed:true));
  await refused(()=>auth.cipaCreateMandate('local-company',mandateId:mandate,title:'   ',startsOn:'2027-01-01',endsOn:'2027-12-31',active:true,confirmed:true));
  await refused(()=>auth.cipaCreateMandate('local-company',mandateId:mandate,title:'CIPA',startsOn:'2027-01-01',endsOn:'2027-12-31',active:true,confirmed:false));
  await refused(()=>auth.cipaInviteMember('local-company',mandateId:mandate,email:'not-an-email',workerId:'w-1',role:'Titular',representation:'Empregados',jobTitle:'',confirmed:true));
  await refused(()=>auth.cipaInviteMember('local-company',mandateId:mandate,email:'ana@empresa.com',workerId:'w-1',role:'Membro designado',representation:'Empregados',jobTitle:'',confirmed:true));
  await refused(()=>auth.cipaInviteMember('local-company',mandateId:mandate,email:'ana@empresa.com',workerId:' w-1',role:'Titular',representation:'Empregados',jobTitle:'',confirmed:true));
  await refused(()=>auth.cipaInviteMember('outra-empresa',mandateId:mandate,email:'ana@empresa.com',workerId:'w-1',role:'Titular',representation:'Empregados',jobTitle:'',confirmed:true));
  await refused(()=>auth.cipaCancelMemberInvite('local-company',inviteId:'convite',confirmed:true));
  await refused(()=>auth.cipaCancelMemberInvite('local-company',inviteId:invite,confirmed:false));
  expect(sent.length,1);
 });
 test('a refused write keeps the server meaning',()async{
  await expectLater(auth.cipaCreateMandate('local-company',mandateId:invite,title:'CIPA',startsOn:'2027-01-01',endsOn:'2027-12-31',active:false,confirmed:true),
   throwsA(isA<CentralSyncException>().having((e)=>e.code,'code','operation_conflict')));
 });
}
