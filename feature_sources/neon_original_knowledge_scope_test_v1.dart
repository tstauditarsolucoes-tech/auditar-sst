// Isolated test of the exact library source, with local fake dependencies.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../lib/services/offline_knowledge_cloud_service.dart';
import '../lib/services/auth_service.dart';
import '../lib/services/qa_path_provider.dart';
void check(bool b,String m){if(!b)throw StateError(m);}
String id(String name)=>'auto-'+base64Url.encode(utf8.encode('qa-rule|'+name)).replaceAll('=','');
Map<String,dynamic> model(String name)=>{'id':id(name),'ruleId':'qa-rule','title':'QA model','description':name,'risk':'QA risk','recommendation':'QA recommendation','priority':'Média','version':1};
Map<String,dynamic> page(String name)=>{'ok':true,'accepted':[],'items':[model(name)],'nextCursor':null};
void login(String user,String scope,Future<Map<String,dynamic>> Function(int,int) read){
 OfflineKnowledgeCloudService.unbindNeonRead();
 AuthService.currentUser=QaUser(user);
 OfflineKnowledgeCloudService.bindNeonRead(legacyUserId:user,centralScope:scope,read:read);
}
Future<void> main()async{
 qaDirectory=await Directory.systemTemp.createTemp('sst-library-qa-');
 try{
  final legacy=File(qaDirectory.path+'/auditar_sst/offline_knowledge_cache_v1_qa_a.json');
  await legacy.parent.create(recursive:true);await legacy.writeAsString('{"items":[],"nextCursor":42}');
  final queue=File(qaDirectory.path+'/auditar_sst/offline_knowledge_outbox_v1_qa_a.json');
  await queue.writeAsString('{"pending":[{"id":"legacy"}]}');
  login('qa/a','central-A',(cursor,limit)async{check(cursor==0,'legacy cursor not reused');return page('first');});
  await OfflineKnowledgeCloudService.sync();
  check((await OfflineKnowledgeCloudService.cachedModels()).single['description']=='first','initial cache');
  await OfflineKnowledgeCloudService.queueApplied(model('local'));
  check(await queue.readAsString()=='{"pending":[{"id":"legacy"}]}','old queue untouched');
  check(await legacy.readAsString()=='{"items":[],"nextCursor":42}','old cache untouched');
  login('qa_a','central-A',(c,l)async=>page('second'));
  check((await OfflineKnowledgeCloudService.cachedModels()).isEmpty,'collision isolated');
  await OfflineKnowledgeCloudService.sync();
  check((await OfflineKnowledgeCloudService.cachedModels()).single['description']=='second','second identity');
  login('qa/a','central-B',(c,l)async=>page('new epoch'));
  check((await OfflineKnowledgeCloudService.cachedModels()).isEmpty,'epoch isolated');
  final gate=Completer<Map<String,dynamic>>();
  login('qa/a','central-A',(c,l)=>gate.future);
  check((await OfflineKnowledgeCloudService.cachedModels()).single['description']=='first','reopened original account');
  final active=OfflineKnowledgeCloudService.sync();
  await Future<void>.delayed(const Duration(milliseconds:20));
  login('qa_a','central-A',(c,l)async=>page('second'));
  gate.complete(page('stale'));
  await active;
  check((await OfflineKnowledgeCloudService.cachedModels()).single['description']=='second','stale response cannot cross accounts');
  login('qa/a','central-A',(c,l)async=>page('first'));
  check((await OfflineKnowledgeCloudService.cachedModels()).single['description']=='first','stale response rejected');
  print('ORIGINAL_KNOWLEDGE_ACCOUNT_SCOPE_OK');
 }finally{OfflineKnowledgeCloudService.unbindNeonRead();AuthService.currentUser=null;await qaDirectory.delete(recursive:true);}
}
