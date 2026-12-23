import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../lib/neon_pilot/neon_original_publication_v1.dart';
import '../lib/neon_pilot/neon_sync_transport_v1.dart';
import '../lib/neon_pilot/neon_sync_outbox_v1.dart';

void main(){
 const company='00000000-0000-4000-8000-000000000001',receipt='00000000-0000-4000-8000-000000000002';
 const record='inspection-qa',epoch='sst-qa-publication-20261223',account='qa-account',localCompany='local-company';
 final scope=jsonEncode([account,company,epoch]);
 final preview=<String,dynamic>{'ok':true,'companyId':company,'published':false,'request':{'recordId':record,'serverVersion':12,
  'inspection':{'title':'Vistoria QA','site':'Setor QA','inspectedAt':'2026-12-23T12:00:00.000Z'},
  'findings':[{'recordId':'nc1','serverVersion':13,'title':'Proteção','description':'Adequar proteção','recommendation':'Instalar proteção','priority':'critical','dueAt':'2026-12-26T03:00:00.000Z'}]},
  'findingStatuses':{'nc1':'open'}};
 late Database db;late OriginalPublicationCoordinator coordinator;
 late bool authorized,loseReply,invalidPreview;
 late List<String> sends;late int previews,operations;
 late List<Map<String,dynamic>> mediaRequests;late bool shared;
 setUp(()async{
  sqfliteFfiInit();db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT,status TEXT)');
  await db.insert('inspections',{'id':record,'company_id':localCompany,'status':'Finalizada'});
  final outbox=NeonOutbox(db,account:account,companyId:company,epoch:epoch,deviceId:'qa',platform:'web',newOperationId:()=>receipt);
  await outbox.initialize();
  await db.insert('neon_known_v1',{'scope':scope,'table_name':'inspections','record_id':record,'server_version':12});
  authorized=true;loseReply=false;invalidPreview=false;sends=[];previews=0;operations=0;mediaRequests=[];shared=true;
  final token='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':account}))).replaceAll('=','')}.qa';
  final transport=NeonSyncTransport(origin:Uri.parse('https://qa.example.invalid'),expectedEpoch:epoch,expectedAccount:account,expectedCompany:company,token:()async=>token,
   sender:(method,uri,token,body)async{
    if(uri.path.endsWith('/capabilities'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch}));
    expect(uri.queryParameters['epoch'],epoch);
    expect(uri.path,contains(company));
    if(uri.path.endsWith('/publication-preview')){
     previews++;expect(jsonDecode(body!),{'recordId':record,'serverVersion':12});
     final r=jsonDecode(jsonEncode(preview)) as Map<String,dynamic>;
     if(invalidPreview)r['request']['findings'][0]['privatePath']='secret';
     return CentralResponse(200,jsonEncode(r));
    }
    if(uri.path.endsWith('/publication-media')){
     final data=jsonDecode(body!) as Map<String,dynamic>;mediaRequests.add(data);
     if(data['action']=='list')return CentralResponse(200,jsonEncode({'ok':true,'companyId':company,'recordId':record,'inspectionId':receipt,'items':shared?[{'kind':'pdf','assetId':receipt,'mime':'application/pdf','size':20,'sharedAt':'2026-12-23T12:00:00.000Z'}]:[]}));
     expect(data,{'action':'unshare','inspectionId':receipt,'recordId':record,'assetId':receipt,'kind':'pdf'});
     final changed=shared;shared=false;
     return CentralResponse(200,jsonEncode({'ok':true,'shared':false,'changed':changed}));
    }
    expect(uri.path,endsWith('/publish-inspection'));sends.add(body!);
    if(loseReply)throw StateError('lost reply');
    return CentralResponse(200,jsonEncode({'ok':true,'status':'published','inspectionId':receipt,'findings':1}));
   });
  coordinator=OriginalPublicationCoordinator(db:db,scope:scope,companyId:company,localCompanyId:localCompany,transport:transport,authorized:()=>authorized,
   newOperationId:(){operations++;return '00000000-0000-4000-8000-${operations.toString().padLeft(12,'0')}';});
 });
 tearDown(()async{await db.close();});
 test('Preview cannot publish; confirmation and durable exact operation with lost response',()async{
  final r=await coordinator.review(record);
  expect(r.pending,false);expect(r.receiptId,isNull);expect(previews,1);expect(sends,isEmpty);
  await expectLater(coordinator.publish(r,confirmed:false),throwsA(isA<CentralSyncException>()));
  expect(sends,isEmpty);
  loseReply=true;
  await expectLater(coordinator.publish(r,confirmed:true),throwsA(isA<CentralSyncException>()));
  expect(sends.length,1);expect(operations,1);
  final saved=await coordinator.review(record);expect(saved.pending,true);expect(previews,1);
  loseReply=false;
  expect(await coordinator.publish(saved,confirmed:true),receipt);
  expect(sends.length,2);expect(sends[0],sends[1]);expect(operations,1);
  expect((await coordinator.review(record)).receiptId,receipt);expect(previews,1);
 });
 test('List and revoke server-confirmed media without local receipt, pending sync must not block removal',()async{
  await db.insert('neon_batch_v1',{'scope':scope,'body':'{}'});
  final review=await coordinator.sharedMedia(record);
  expect(review.items.length,1);expect(mediaRequests.length,1);
  await expectLater(coordinator.revokeMedia(review,review.items.single,confirmed:false),throwsA(isA<CentralSyncException>()));
  expect(mediaRequests.length,1);
  authorized=false;
  await expectLater(coordinator.revokeMedia(review,review.items.single,confirmed:true),throwsA(isA<CentralSyncException>()));
  expect(mediaRequests.length,1);authorized=true;
  await coordinator.revokeMedia(review,review.items.single,confirmed:true);
  expect(mediaRequests.length,2);
  expect((await coordinator.sharedMedia(record)).items,isEmpty);
  expect(sends,isEmpty);expect(previews,0);
 });
 test('Reject pending changes, stale version, private field, revoked session, draft',()async{
  await db.insert('neon_batch_v1',{'scope':scope,'body':'{}'});
  await expectLater(coordinator.review(record),throwsA(isA<CentralSyncException>()));expect(previews,0);
  await db.delete('neon_batch_v1');
  invalidPreview=true;
  await expectLater(coordinator.review(record),throwsA(isA<CentralSyncException>()));expect(previews,1);
  invalidPreview=false;
  final r=await coordinator.review(record);
  await db.update('neon_known_v1',{'server_version':14});
  await expectLater(coordinator.publish(r,confirmed:true),throwsA(isA<CentralSyncException>()));expect(sends,isEmpty);
  authorized=false;await expectLater(coordinator.review(record),throwsA(isA<CentralSyncException>()));
  authorized=true;await db.update('inspections',{'status':'Em andamento'});
  await expectLater(coordinator.review(record),throwsA(isA<CentralSyncException>()));expect(sends,isEmpty);
 });
}
