// Executed only by the browser storage QA build, not shipped as a product.
import 'dart:html' as html;
import 'neon_browser_qa_store_v1.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'neon_browser_qa_ronda_v1.dart';
import 'neon_browser_transport_v1.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const epoch='sst-qa-browser-storage-v1';
const operation='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
Future<NeonBrowserQaStore> open(String account)=>NeonBrowserQaStore.open(
 account:account,companyId:company,epoch:epoch,deviceId:'qa-browser-device',
 syntheticOnly:true,newOperationId:()=>operation);
void check(bool ok,String name){if(!ok)throw StateError(name);}
Future<void> main()async{
 try{
  final first=await open('qa-browser-one');
  final pending={'table':'companies','id':company,'companyId':company,'deleted':false,
   'baseServerVersion':0,'localVersion':1,'payload':{'id':company,'name':'QA fixture'}};
  await first.saveSynthetic(pending);
  final batch=await first.outbox.prepare();
  check(batch!=null,'frozen outbox');
  await first.close();
  final reopened=await open('qa-browser-one');
  check((await reopened.outbox.prepare())?.body==batch!.body,'exact persisted batch');
  check((await reopened.outbox.pending()).length==1,'queue survives reopening');
  final other=await open('qa-browser-two');
  check((await other.outbox.pending()).isEmpty,'account isolation');
  check(await other.cursor()==0,'fresh cursor');
  await other.inbox.applyPage(0,{'ok':true,'version':1,'nextSinceVersion':1,'hasMore':false,
   'changes':[{'table':'companies','id':company,'companyId':company,
    'serverVersion':1,'deleted':false,'payload':{'id':company,'name':'QA remote'}}]});
  await other.close();
  final reopenedOther=await open('qa-browser-two');
  check(await reopenedOther.cursor()==1,'persistent cursor');
  check((await reopenedOther.remoteRecords()).length==1,'persistent record mirror');
  check(await reopened.cursor()==0,'cursor isolated');
  await reopenedOther.close();await reopened.close();
  await rondaProbe();
  html.document.body!.text='SST_BROWSER_STORAGE_QA_OK';
 }catch(e){html.document.body!.text='SST_BROWSER_STORAGE_QA_FAILED: '+e.runtimeType.toString();rethrow;}
}

// Synthetic bytes only; mocked server. Actual browser SQLite persistence.
Future<void> rondaProbe()async{
 const record='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
 const root='https://qa.example';
 var account='qa-ronda-one',mode='offline',calls=0;
 final expected=<String,Map<String,dynamic>>{};
 final transport=NeonBrowserTransport(documentUri:Uri.parse(root),client:()=>MockClient((r)async{
   if(r.method=='POST'||r.url.path=='/api/v1/device/session'){
     final token='qa.'+base64Url.encode(utf8.encode(jsonEncode({'sub':account,'exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')+'.qa';
     return http.Response(jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':account,'name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':company,'name':'QA','role':'technician'}]}}),200,headers:{'content-type':'application/json'});
   }
   calls++;
   if(mode=='offline')throw StateError('synthetic offline');
   check(r.method=='PUT'&&r.url.path.contains('/media/photo/ronda-$record/'),'ronda route');
   final asset=r.url.pathSegments.last,meta=expected[asset];
   check(meta!=null,'manifest accepted');
   check(sha256.convert(r.bodyBytes).toString()==meta!['sha256'],'photo bytes restored');
   final receipt={...meta!,'companyId':company,'recordId':'ronda-$record','kind':'photo'};
   receipt.remove('slot');
   if(mode=='bad_ack')receipt['sha256']='wrong';
   return http.Response(jsonEncode({'ok':true,'asset':receipt}),201,headers:{'content-type':'application/json'});
 }));
 Future<NeonDeviceAuth> login()async{
   final a=transport.auth(epoch);await a.login('qa@example.com','synthetic-password');return a;
 }
 Future<NeonBrowserQaRonda> openMedia(NeonDeviceAuth a)=>NeonBrowserQaRonda.open(auth:a,browser:transport,companyId:company,deviceId:'qa-device',syntheticOnly:true);
 Future<void> fails(Future<void> Function() f,String code)async{
   try{await f();}on CentralSyncException catch(e){check(e.code==code,'expected '+code);return;}
   throw StateError('missing rejection '+code);
 }
 var a=await login();var q=await openMedia(a);
 final photos={1:Uint8List.fromList([255,216,255,1,2,255,217]),2:Uint8List.fromList([137,80,78,71,13,10,26,10,2])};
 try{
   final manifest=await q.stage(recordId:record,selected:photos);
   for(final m in manifest){expected[m['assetId'] as String]=m;}
   check(manifest.length==2&&await q.pendingCount()==2,'two queued photos');
   await q.stage(recordId:record,selected:photos);
   check(await q.pendingCount()==2,'retry does not duplicate');
   await fails(()async{await q.sendOnce();},'connection_unavailable');
   check(await q.pendingCount()==2,'offline preserves both');
   await q.close();a.logout();
   account='qa-ronda-two';a=await login();q=await openMedia(a);
   check(await q.pendingCount()==0,'other account isolated');
   await q.close();a.logout();
   account='qa-ronda-one';a=await login();q=await openMedia(a);
   check(await q.pendingCount()==2,'two photos survive re-open');
   mode='bad_ack';await fails(()async{await q.sendOnce();},'invalid_media_ack');
   check(await q.pendingCount()==2,'bad receipt preserves both');
   mode='ok';check(await q.sendOnce(),'first confirmed');
   check(await q.pendingCount()==1,'one remaining');
   check(await q.sendOnce(),'second confirmed');
   check(await q.pendingCount()==0,'both confirmed');
   check(calls==4,'bounded attempts');
 }finally{await q.close();a.logout();}
}
