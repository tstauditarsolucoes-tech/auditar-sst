import 'dart:convert';
import 'neon_sync_transport_v1.dart';

String qaToken(String account)=>'qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':account}))).replaceAll('=','')}.token';
const epoch='sst-homologacao-20261207';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const op='cccccccc-cccc-4ccc-cccc-cccccccccccc';
void check(bool value,String label) {if(!value) throw StateError(label);}
Future<void> fails(Future<void> Function() run,String code) async {
  try {await run();} on CentralSyncException catch(e) {
    check(e.code==code,'expected $code, got ${e.code}');return;
  }
  throw StateError('expected $code');
}
Map<String,dynamic> change(String id,{String scope=company})=> {
  'table':'inspections','id':id,'companyId':scope,
  'localVersion':1,'baseServerVersion':0,'deleted':false,
  'payload':{'company_id':scope,'title':'QA'}
};
CentralBatch batch(List<Map<String,dynamic>> changes)=>CentralBatch(
  companyId:company,epoch:epoch,operationId:op,deviceId:'qa',
  platform:'android',changes:changes);
CentralResponse ok(Map<String,dynamic> value)=>CentralResponse(200,jsonEncode({'ok':true,...value}));
void main() async {
  final rows=[change('a'),change('b')];
  final frozen=batch(rows);
  rows[0]['payload']['title']='changed';
  check(!frozen.body.contains('changed'),'body frozen');
  await fails(()async{batch([change('a'),change('a')]);},'duplicate_change');
  await fails(()async{batch([change('a',scope:other)]);},'invalid_change');
  var mode='normal', sent=0;
  String? sentBody;
  final t=NeonSyncTransport(origin:Uri.parse('https://central.example'),
    expectedEpoch:epoch,expectedAccount:'qa1',token:()async=>qaToken('qa1'),
    sender:(method,uri,token,body)async{
      check(uri.scheme=='https' && uri.host=='central.example','origin');
      check(token==qaToken('qa1'),'bearer');
      if(uri.path.endsWith('/capabilities')) {
        return ok({'protocol':'sst-sync-v1','epoch':mode=='epoch'?'different':epoch});
      }
      check(uri.queryParameters['epoch']==epoch,'epoch parameter');
      if(uri.path.endsWith('/push')){
        sent++;sentBody=body;
        return ok({'processed':2,'accepted':1,'version':2,
          'acceptedChanges':[{'table':'inspections','id':'a','localVersion':1,'serverVersion':2}],
          'conflicts':[{'table':'inspections','id':mode=='foreign'?'unexpected':'b','localVersion':1,'serverVersion':1}]});
      }
      return ok({'version':3,'nextSinceVersion':3,'hasMore':false,'changes':[
        {'table':'inspections','id':'a','companyId':mode=='foreign'?other:company,
          'serverVersion':3,'deleted':false,'payload':{'title':'QA'}}]});
    });
  final result=await t.push(frozen);
  check((result['acceptedChanges'] as List).length==1,'one acknowledgement');
  check((result['conflicts'] as List).length==1,'conflict preserved');
  check(sentBody==frozen.body,'exact retry body');
  await t.push(frozen);check(sentBody==frozen.body,'same batch replay');
  mode='epoch';await fails(()async{await t.push(frozen);},'epoch_mismatch');
  check(sent==2,'epoch mismatch must not push');
  mode='foreign';await fails(()async{await t.push(frozen);},'invalid_response');
  await fails(()async{await t.pull(company,2);},'invalid_response');
  mode='normal';check((await t.pull(company,2))['nextSinceVersion']==3,'cursor');
  final loggedOut=NeonSyncTransport(origin:Uri.parse('https://central.example'),
    expectedEpoch:epoch,expectedAccount:'qa1',token:()async=>null,sender:(_,__,___,____)async{throw StateError('network should not be used');});
  await fails(loggedOut.verifyEpoch,'authentication_required');
  final switched=NeonSyncTransport(origin:Uri.parse('https://central.example'),
    expectedEpoch:epoch,expectedAccount:'qa1',token:()async=>qaToken('qa2'),
    sender:(_,__,___,____)async{throw StateError('wrong account must not send');});
  await fails(switched.verifyEpoch,'session_account_mismatch');
  final visited=<int>[];
  await fails(()async{await runScopedSyncRound([1,2,3],
    isCurrent:()=>true,synchronize:(scope)async{
      visited.add(scope);
      if(scope==1)throw const CentralSyncException('central_not_ready');
      return true;
    });},'central_not_ready');
  check(visited.join(',')=='1,2,3','failed company must not starve others');
  visited.clear();
  var current=true;
  await runScopedSyncRound([1,2],isCurrent:()=>current,synchronize:(scope)async{
    visited.add(scope);current=false;return true;
  });
  check(visited.join(',')=='1','session change stops further scopes');
  for(final platform in ['android','windows','web']){
    final b=CentralBatch(companyId:company,epoch:'sst-homologacao-20261208-v1',
      operationId:op,deviceId:'qa',platform:platform,changes:[change('new')]);
    check(jsonDecode(b.body)['platform']==platform,'three platform QA contract');
  }
  await fails(()async{CentralBatch(companyId:company,epoch:'production-epoch-20261208',
    operationId:op,deviceId:'qa',platform:'web',changes:[change('new')]);},'invalid_batch');
  print('NEON_TRANSPORT_TEST_OK');
}
