import 'dart:convert';
import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_sync_inbox_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';

const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const epoch='sst-homologacao-20261207';
int seq=0;
String op()=> '00000000-0000-4000-8000-${(++seq).toString().padLeft(12,'0')}';
void check(bool x,String msg){if(!x)throw StateError(msg);}
Future<void> fails(Future<void> Function() run,String code)async{
 try{await run();}on CentralSyncException catch(e){check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected $code');
}
NeonOutbox queue(Database db,{String account='qa1',String company=c,String e=epoch})=>
 NeonOutbox(db,account:account,companyId:company,epoch:e,deviceId:'qa',platform:'windows',newOperationId:op);
Map<String,dynamic> row(String id,int v,{String company=c,bool deleted=false})=>{
 'table':'inspections','id':id,'companyId':company,'serverVersion':v,'deleted':deleted,
 'payload':deleted?null:{'company_id':company,'title':'remote $v'}
};
Map<String,dynamic> page(List<Map<String,dynamic>> rows,int next,{int? high})=>{
 'ok':true,'changes':rows,'nextSinceVersion':next,'version':high??next,'hasMore':next<(high??next)
};
Map<String,dynamic> local(String id,int base)=>{
 'table':'inspections','id':id,'companyId':c,'localVersion':1,
 'baseServerVersion':base,'deleted':false,'payload':{'company_id':c,'title':'local'}
};
Future<void> main()async{
 sqfliteFfiInit();
 final dir=await Directory.systemTemp.createTemp('sst-inbox-');
 final path='${dir.path}${Platform.pathSeparator}qa.sqlite';
 Database? db;
 try{
  db=await databaseFactoryFfi.openDatabase(path);
  var q=queue(db), i=NeonInbox(queue(db));
  await i.initialize();
  check(await i.cursor()==0,'new epoch empty');
  final first=await i.applyPage(0,page([row('a',1)],1,high:3));
  check(first['applied']==1 && await i.cursor()==1,'first page');
  await q.enqueue(local('a',1));
  // Invalid second row must not commit the first.
  await fails(()async{await i.applyPage(1,page([row('b',2),row('foreign',3,company:other)],3));},'invalid_response');
  check(await i.cursor()==1 && (await i.remoteRecords()).length==1,'invalid page rejected');
  // Inject a database failure after first insert, proving transaction rollback.
  await db.execute("CREATE TRIGGER qa_fail BEFORE INSERT ON neon_remote_v1 WHEN NEW.record_id='z' BEGIN SELECT RAISE(ABORT,'QA rollback'); END");
  try{
   await i.applyPage(1,page([row('b',2),row('z',3)],3));
   throw StateError('expected SQL failure');
  } on DatabaseException { /* expected */ }
  check(await i.cursor()==1 && (await i.remoteRecords()).length==1,'SQL rollback');
  await db.execute('DROP TRIGGER qa_fail');
  // A pending frozen operation must settle before pulling.
  final batch=(await q.prepare())!;
  await fails(()async{await i.applyPage(1,page([row('a',2)],2));},'pending_batch');
  await q.complete(batch,{'ok':true,'processed':1,'accepted':0,'version':2,
   'acceptedChanges':[],'conflicts':[{'table':'inspections','id':'a','localVersion':1,'serverVersion':2}]});
  final applied=await i.applyPage(1,page([row('a',2,deleted:true),row('b',3)],3));
  check(applied['conflicts']==1 && applied['applied']==1 && await i.cursor()==3,'local conflict and remote row');
  final pending=(await q.pending()).single;
  check(jsonDecode(pending['change_json'] as String)['payload']['title']=='local','local edit preserved');
  check(jsonDecode(pending['conflict_json'] as String)['deleted']==true,'remote deletion retained');
  await fails(()async{await i.applyPage(1,page([row('a',2)],2));},'stale_cursor');
  check(await NeonInbox(queue(db,account:'qa2')).cursor()==0,'account isolation');
  check(await NeonInbox(queue(db,company:other)).cursor()==0,'company isolation');
  check(await NeonInbox(queue(db,e:'new-epoch-20261207')).cursor()==0,'epoch isolation');
  await db.close();db=await databaseFactoryFfi.openDatabase(path);
  q=queue(db);i=NeonInbox(q);await i.initialize();
  check(await i.cursor()==3 && (await i.remoteRecords()).length==2,'restart');
  await q.enqueue(local('b',3));
  final b=(await q.prepare())!;
  await q.complete(b,{'ok':true,'processed':1,'accepted':1,'version':5,
   'acceptedChanges':[{'table':'inspections','id':'b','localVersion':1,'serverVersion':5}],'conflicts':[]});
  final old=await i.applyPage(3,page([row('b',4)],4,high:5));
  check(old['skipped']==1 && await i.cursor()==4,'older pull does not revert accepted push');
  await i.applyPage(4,page([row('b',5)],5));
  check((await i.remoteRecords()).last['server_version']==5,'current remote snapshot');
  final empty=await i.applyPage(5,page([],5));
  check(empty['cursor']==5,'empty page');
  print('NEON_INBOX_TEST_OK');
 }finally{await db?.close();await dir.delete(recursive:true);}
}
