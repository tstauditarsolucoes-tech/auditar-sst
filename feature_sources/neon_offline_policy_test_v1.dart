import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'neon_device_auth_v1.dart';
import 'neon_offline_policy_v1.dart';
import 'neon_sync_transport_v1.dart';

const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const epoch='sst-qa-offline-20261207';
class Store implements OfflineGrantStore {
 String? value;
 @override Future<String?> read()async=>value;
 @override Future<void> write(String v)async{value=v;}
 @override Future<void> clear()async{value=null;}
}
String token()=> ['e30',base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+600}))).replaceAll('=',''),'sig'].join('.');
NeonDeviceAuth auth()=>NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(method,uri,bearer,body)async{
 return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token(),
 'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,
 'companies':[{'id':company,'name':'QA','role':'technician','legacyId':null}]}}));
});
void main(){
 test('online enrollment, reopening, expiry and no cloud transport',()async{
  final a=auth(),store=Store();var now=DateTime.utc(2026,12,7);
  await a.login('qa@example.com','fixture-password');
  final first=NeonOfflinePolicy(auth:a,store:store,unlock:()async=>true,deviceId:'qa-device',clock:()=>now);
  await first.enroll(company);
  expect(store.value,isNot(contains('fixture-password')));
  expect(store.value,isNot(contains('.sig')));
  final second=NeonOfflinePolicy(auth:a,store:store,unlock:()async=>true,deviceId:'qa-device',clock:()=>now);
  final access=await second.open(expectedAccount:'qa',companyId:company);
  expect(second.isValid(access),true);
  expect(a.profile,isNull);
  expect(()=>a.transportFor(company),throwsA(isA<CentralSyncException>()));
  now=now.add(const Duration(hours:24));
  expect(second.isValid(access),false);
  await expectLater(second.open(expectedAccount:'qa',companyId:company),throwsA(isA<CentralSyncException>()));
  expect(store.value,isNull);
 });
 test('local unlock, wrong scope and explicit revocation',()async{
  final a=auth(),store=Store();var allow=true;
  await a.login('qa@example.com','fixture');
  final p=NeonOfflinePolicy(auth:a,store:store,unlock:()async=>allow,deviceId:'qa-device');
  await p.enroll(company);
  allow=false;
  await expectLater(p.open(expectedAccount:'qa',companyId:company),throwsA(isA<CentralSyncException>()));
  allow=true;
  final access=await p.open(expectedAccount:'qa',companyId:company);
  await p.revoke();
  expect(p.isValid(access),false);expect(store.value,isNull);
  await a.login('qa@example.com','fixture');await p.enroll(company);
  await expectLater(p.open(expectedAccount:'other',companyId:company),throwsA(isA<CentralSyncException>()));
  expect(store.value,isNull);
 });
 test('clock rollback invalidates current access',()async{
  final a=auth(),store=Store();var now=DateTime.utc(2026,12,7,10);
  await a.login('qa@example.com','fixture');
  final p=NeonOfflinePolicy(auth:a,store:store,unlock:()async=>true,deviceId:'qa-device',clock:()=>now);
  await p.enroll(company);
  final access=await p.open(expectedAccount:'qa',companyId:company);
  now=now.add(const Duration(minutes:10));expect(p.isValid(access),true);
  now=now.subtract(const Duration(minutes:5));expect(p.isValid(access),false);
 });
}
