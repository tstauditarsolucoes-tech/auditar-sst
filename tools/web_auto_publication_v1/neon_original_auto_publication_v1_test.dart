import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../lib/neon_pilot/neon_original_auto_publication_v1.dart';
import '../lib/neon_pilot/neon_original_publication_v1.dart';
import '../lib/neon_pilot/neon_sync_transport_v1.dart';
import '../lib/neon_pilot/neon_sync_outbox_v1.dart';

void main(){
 const company='00000000-0000-4000-8000-000000000001';
 const receipt='00000000-0000-4000-8000-000000000002';
 const account='qa-account',epoch='sst-homologacao-fly-20261223',local='local-company',record='inspection-qa';
 final scope=jsonEncode([account,company,epoch]);
 late Database db;
 late OriginalPublicationCoordinator coordinator;
 late OriginalAutoPublicationQueue queue;
 late bool authorized,lost;
 late int previews,operations,now;
 late int serverStatus;
 late List<String> sends;
 setUp(()async{
  sqfliteFfiInit();db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute('CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT,status TEXT)');
  await db.insert('inspections',{'id':record,'company_id':local,'status':'Em andamento'});
  await db.insert('inspections',{'id':'old-final','company_id':local,'status':'Finalizada'});
  await NeonOutbox(db,account:account,companyId:company,epoch:epoch,deviceId:'qa',platform:'web',newOperationId:()=>receipt).initialize();
  await db.insert('neon_known_v1',{'scope':scope,'table_name':'inspections','record_id':record,'server_version':12});
  authorized=true;lost=false;previews=0;operations=0;now=1000;serverStatus=200;sends=[];
  final token='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':account}))).replaceAll('=','')}.qa';
  final transport=NeonSyncTransport(origin:Uri.parse('https://qa.example.invalid'),expectedEpoch:epoch,expectedAccount:account,
   expectedCompany:company,token:()async=>token,sender:(method,uri,token,body)async{
    if(uri.path.endsWith('/capabilities'))return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch}));
    expect(uri.queryParameters['epoch'],epoch);
    expect(uri.path,contains(company));
    if(uri.path.endsWith('/publication-preview')){
     previews++;expect(jsonDecode(body!),{'recordId':record,'serverVersion':12});
     return CentralResponse(200,jsonEncode({'ok':true,'companyId':company,'published':false,
      'request':{'recordId':record,'serverVersion':12,'inspection':{'title':'Teste QA','site':'Setor','inspectedAt':'2026-12-28T12:00:00.000Z'},
      'findings':[{'recordId':'nc1','serverVersion':13,'title':'Proteção','description':'Ajuste','recommendation':'Instalar','priority':'high','dueAt':''}]},
      'findingStatuses':{'nc1':'resolved'}}));
    }
    expect(uri.path,endsWith('/publish-inspection'));sends.add(body!);
    if(lost)throw StateError('lost reply');
    return CentralResponse(serverStatus,jsonEncode({'ok':true,'status':'published','inspectionId':receipt,'findings':1}));
   });
  coordinator=OriginalPublicationCoordinator(db:db,scope:scope,companyId:company,localCompanyId:local,transport:transport,
   authorized:()=>authorized,newOperationId:(){operations++;return '00000000-0000-4000-8000-${operations.toString().padLeft(12,'0')}';});
  queue=OriginalAutoPublicationQueue(coordinator,now:()=>now);
 });
 tearDown(()async=>db.close());
 Future<void> finalize({bool selected=true,bool abort=false,String id=record,String companyId=local})async{
  await db.transaction((tx)async{
   final row=(await tx.query('inspections',where:'id=?',whereArgs:[id])).single;
   await tx.update('inspections',{'status':'Finalizada'},where:'id=?',whereArgs:[id]);
   await OriginalAutoPublicationQueue.enqueueFinalization(tx,scope:scope,record:id,localCompany:companyId,
    selected:selected,previousStatus:row['status'] as String?,authorized:()=>authorized);
   if(abort)throw StateError('original transaction failed');
  });
 }
 test('No history scan, no draft or opted-out publication, only explicit transition',()async{
  expect(await queue.runOne(caughtUp:true),false);
  expect(await queue.status('old-final'),isNull);
  await finalize(id:'old-final');expect(await queue.status('old-final'),isNull);
  await finalize(selected:false);
  expect(await queue.status(record),isNull);
  expect(await queue.runOne(caughtUp:true),false);
  expect(previews,0);expect(sends,isEmpty);
 });
 test('Atomic rollback and wrong-company guard',()async{
  await expectLater(finalize(abort:true),throwsStateError);
  expect(await queue.status(record),isNull);
  expect((await db.query('inspections',where:'id=?',whereArgs:[record])).single['status'],'Em andamento');
  await expectLater(finalize(companyId:'other-company'),throwsA(isA<CentralSyncException>()));
  expect(await queue.status(record),isNull);
  expect(sends,isEmpty);
 });
 test('Waits for all pages and writes; exactly one operation, retains resolved projection',()async{
  await finalize();
  expect(await queue.status(record),'pending');
  expect(await queue.runOne(caughtUp:false),false);
  await db.insert('neon_batch_v1',{'scope':scope,'body':'{}'});
  expect(await queue.runOne(caughtUp:true),false);
  expect(previews,0);
  await db.delete('neon_batch_v1');
  await db.insert('neon_pending_v1',{'scope':scope,'table_name':'inspections','record_id':record,
    'base_version':12,'local_version':13,'change_json':'{}','conflict_json':'{}'});
  expect(await queue.runOne(caughtUp:true),false);
  expect(previews,0);
  await db.delete('neon_pending_v1');
  expect(await queue.runOne(caughtUp:true),true);
  expect(await queue.status(record),'published');
  expect(await queue.runOne(caughtUp:true),false);
  expect(previews,1);expect(sends.length,1);expect(operations,1);
  expect((jsonDecode(sends.single) as Map).keys.toSet(),{'recordId','serverVersion','inspection','findings','operation_id'});
  expect((await coordinator.review(record)).data['findingStatuses'],{'nc1':'resolved'});
 });
 test('Lost response: durable frozen body, bounded retry, no new ID',()async{
  await finalize();lost=true;
  expect(await queue.runOne(caughtUp:true),false);
  expect(await queue.status(record),'pending');expect(sends.length,1);
  lost=false;
  expect(await queue.runOne(caughtUp:true),false);
  now+=60001;
  expect(await queue.runOne(caughtUp:true),true);
  expect(sends.length,2);expect(sends[0],sends[1]);expect(operations,1);expect(previews,1);
  expect(await queue.status(record),'published');
 });
 test('Definitive conflict stops automatic attempts; session closure sends nothing',()async{
  await finalize();authorized=false;
  await expectLater(queue.runOne(caughtUp:true),throwsA(isA<CentralSyncException>()));
  expect(sends,isEmpty);
  authorized=true;serverStatus=409;
  expect(await queue.runOne(caughtUp:true),false);
  expect(await queue.status(record),'review_required');
  expect(await queue.runOne(caughtUp:true),false);expect(sends.length,1);
 });
 test('Manual publication before the queue runs never creates a second operation',()async{
  await finalize();
  await coordinator.publish(await coordinator.review(record),confirmed:true);
  expect(await queue.runOne(caughtUp:true),true);
  expect(await queue.status(record),'published');
  expect(operations,1);expect(sends.length,1);
 });
 test('Reopened draft needs review instead of automatic publication',()async{
  await finalize();await db.update('inspections',{'status':'Em andamento'},where:'id=?',whereArgs:[record]);
  expect(await queue.runOne(caughtUp:true),false);
  expect(await queue.status(record),'review_required');expect(sends,isEmpty);
 });
}
