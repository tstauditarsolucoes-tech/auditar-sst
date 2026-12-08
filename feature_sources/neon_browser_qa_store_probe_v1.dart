// Executed only by the browser storage QA build, not shipped as a product.
import 'dart:html' as html;
import 'neon_browser_qa_store_v1.dart';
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
  html.document.body!.text='SST_BROWSER_STORAGE_QA_OK';
 }catch(e){html.document.body!.text='SST_BROWSER_STORAGE_QA_FAILED: '+e.runtimeType.toString();rethrow;}
}
