// Isolated Chrome SQLite QA; four page lifecycles, synthetic fixtures only.
import 'dart:html' as html;
import 'dart:convert';
import 'neon_browser_qa_store_v1.dart';
import 'neon_sync_transport_v1.dart';
const account='qa-browser-restart';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const epoch='sst-qa-browser-restart-v1';
const operation='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
void check(bool ok,String label){if(!ok)throw StateError(label);}
Future<void> main()async{
 try{
  final phase=Uri.base.queryParameters['phase'];
  final storage=html.window.localStorage;
  final store=await NeonBrowserQaStore.open(account:account,companyId:company,
   epoch:epoch,deviceId:'qa-browser-restart',syntheticOnly:true,newOperationId:()=>operation);
  try{
   final transport=NeonSyncTransport(origin:Uri.parse('https://qa.example'),
    expectedAccount:account,expectedCompany:company,expectedEpoch:epoch,
    token:()async=>'qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':account}))).replaceAll('=','')}.token',
    sender:(method,uri,token,body)async{
     if(phase=='1')return const CentralResponse(503,'');
     if(uri.path.endsWith('/capabilities'))return CentralResponse(200,jsonEncode(
      {'ok':true,'protocol':'sst-sync-v1','epoch':epoch}));
     if(uri.path.endsWith('/push')){
      check(body==storage['qaExpectedFrozen'],'exact operation across pages');
      if(phase=='2'){
       check(storage['qaServerOperation']==null,'only one initial commit');
       storage['qaServerOperation']=body!;
       throw StateError('synthetic response lost after commit');
      }
      check(storage['qaServerOperation']==body,'server replays identical receipt');
      return CentralResponse(200,jsonEncode({'ok':true,'processed':1,'accepted':1,'version':1,
       'acceptedChanges':[{'table':'inspections','id':'qa-inspection','localVersion':1,'serverVersion':1}],
       'conflicts':[]}));
     }
     return CentralResponse(200,jsonEncode({'ok':true,'version':2,'nextSinceVersion':2,'hasMore':false,
      'changes':[{'table':'inspections','id':'qa-remote','companyId':company,
       'serverVersion':2,'deleted':false,'payload':{'company_id':company,'title':'QA remote'}}]}));
    });
   Future<void> expectFailure(String code)async{
    try{await store.outbox.sendOnce(transport);}
    on CentralSyncException catch(e){check(e.code==code,'expected $code');return;}
    throw StateError('expected failure');
   }
   if(phase=='1'){
    check((await store.outbox.pending()).isEmpty,'fresh browser');
    await store.saveSynthetic({'table':'inspections','id':'qa-inspection','companyId':company,
     'localVersion':1,'baseServerVersion':0,'deleted':false,'payload':{'company_id':company,'title':'QA offline'}});
    await expectFailure('central_not_ready');
    storage['qaExpectedFrozen']=(await store.outbox.prepare())!.body;
   }else if(phase=='2'){
    check((await store.outbox.prepare())!.body==storage['qaExpectedFrozen'],'queue restored after closing tab');
    await expectFailure('connection_unavailable');
    check((await store.outbox.pending()).length==1,'lost receipt keeps pending');
   }else if(phase=='3'){
    check((await store.outbox.prepare())!.body==storage['qaExpectedFrozen'],'uncertain operation survives reload');
    check(await store.outbox.sendOnce(transport),'confirmed retry');
    check((await store.outbox.pending()).isEmpty,'no pending duplicate');
    final received=await store.inbox.receiveOnce(transport);
    check(received['cursor']==2&&received['applied']==1,'receive committed');
   }else if(phase=='4'){
    check(await store.cursor()==2,'cursor persisted across actual page closure');
    check((await store.remoteRecords()).single['record_id']=='qa-remote','remote record persisted');
    check(await store.outbox.prepare()==null,'acknowledged operation stays cleared');
    check(storage['qaServerOperation']==storage['qaExpectedFrozen'],'one simulated server operation');
   }else{throw StateError('unknown phase');}
  }finally{await store.close();}
  html.document.body!.text='SST_SYNC_RESTART_OK_$phase';
 }catch(e){html.document.body!.text='SST_SYNC_RESTART_FAILED: $e';rethrow;}
}
