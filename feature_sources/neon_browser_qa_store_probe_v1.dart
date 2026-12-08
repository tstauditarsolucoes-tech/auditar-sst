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
 final stored=<String,Uint8List>{};
 var reads=0;
 var parentConfirmed=false;
 Future<bool> parentAccepted(Map<String,Object> item)async=>parentConfirmed&&expected.containsKey(item['assetId']);
 final transport=NeonBrowserTransport(documentUri:Uri.parse(root),client:()=>MockClient((r)async{
   if(r.method=='POST'||r.url.path=='/api/v1/device/session'){
     final token='qa.'+base64Url.encode(utf8.encode(jsonEncode({'sub':account,'exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')+'.qa';
     return http.Response(jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':account,'name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':company,'name':'QA','role':'technician'}]}}),200,headers:{'content-type':'application/json'});
   }
   if(r.method=='GET'){
     reads++;
     final asset=r.url.pathSegments.last,bytes=stored[asset],meta=expected[asset];
     if(bytes==null||meta==null)return http.Response('',404);
     return http.Response.bytes(bytes,200,headers:{'content-type':meta['mime'] as String,'content-length':bytes.length.toString(),'x-content-sha256':mode=='bad_read'?'wrong':meta['sha256'] as String});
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
   else stored[asset]=Uint8List.fromList(r.bodyBytes);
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
   check(!await q.sendOnce(parentAccepted:parentAccepted)&&calls==0,'no upload before parent confirmation');
   parentConfirmed=true;
   await fails(()async{await q.sendOnce(parentAccepted:parentAccepted);},'connection_unavailable');
   check(await q.pendingCount()==2,'offline preserves both');
   await q.close();a.logout();
   account='qa-ronda-two';a=await login();q=await openMedia(a);
   check(await q.pendingCount()==0,'other account isolated');
   await q.close();a.logout();
   account='qa-ronda-one';a=await login();q=await openMedia(a);
   check(await q.pendingCount()==2,'two photos survive re-open');
   final local=await q.evidence(recordId:record,manifest:manifest);
   check(local.length==2&&local[1]!.last==217&&local[2]!.last==2&&reads==0,'local evidence restored without network');
   local[1]![0]=0;
   check((await q.evidence(recordId:record,manifest:manifest))[1]![0]==255,'read copy immutable');
   final report=q.reportEvidence();
   final payload={'roundType':'RONDA_EXPRESSA','photoAssets':manifest};
   final reportPhotos=await report.read(company,record,payload);
   check(reportPhotos.length==2&&reportPhotos.first.last==217&&reportPhotos.last.last==2&&reads==0,'original report evidence supplied offline');
   mode='bad_ack';await fails(()async{await q.sendOnce(parentAccepted:parentAccepted);},'invalid_media_ack');
   check(await q.pendingCount()==2,'bad receipt preserves both');
   mode='ok';check(await q.sendOnce(parentAccepted:parentAccepted),'first confirmed');
   check(await q.pendingCount()==1,'one remaining');
   check(await q.sendOnce(parentAccepted:parentAccepted),'second confirmed');
   check(await q.pendingCount()==0,'both confirmed');
   check(calls==4,'bounded attempts');
   final remote=await q.evidence(recordId:record,manifest:manifest);
   check(remote.length==2&&remote[1]!.last==217&&remote[2]!.last==2&&reads==2,'confirmed evidence restored privately');
   final confirmedReport=await report.read(company,record,payload);
   check(confirmedReport.length==2&&reads==4,'same report reader after confirmation');
   mode='bad_read';await fails(()async{await q.evidence(recordId:record,manifest:manifest);},'media_integrity_error');
   await fails(()async{await report.read(company,record,payload);},'media_integrity_error');
   await q.close();
   await fails(()async{await report.read(company,record,payload);},'forbidden');
 }finally{await q.close();a.logout();}
}
