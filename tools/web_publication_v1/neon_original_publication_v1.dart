// Original Web report publication. Read-only preview and explicit, durable
// operation; never shares raw signatures, photos, PDFs, or legacy credentials.
import 'dart:convert';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_sync_transport_v1.dart';

Never _fail(String code)=>throw CentralSyncException(code);
final _uuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
final _utc=RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$');
bool _keys(Object? v,List<String> keys)=>v is Map<String,dynamic>&&v.length==keys.length&&keys.every(v.containsKey);
bool _str(Object? v,int max,{bool nonEmpty=false})=>v is String&&v.length<=max&&(!nonEmpty||v.trim().isNotEmpty);
bool _version(Object? v)=>v is int&&v>0&&v<=9007199254740991;
bool _time(Object? v)=>v is String&&_utc.hasMatch(v)&&DateTime.tryParse(v)!=null;

class OriginalPublicationReview {
 final String scope,companyId,recordId,encoded;
 final int version;
 final String? receiptId;
 final bool pending;
 const OriginalPublicationReview._(this.scope,this.companyId,this.recordId,this.version,this.encoded,this.receiptId,this.pending);
 Map<String,dynamic> get data=>jsonDecode(encoded) as Map<String,dynamic>;
 Map<String,dynamic> get request=>data['request'] as Map<String,dynamic>;
 factory OriginalPublicationReview.parse(String scope,String company,String record,int version,Map<String,dynamic> value,{String? receiptId,bool pending=false}){
  if(!_uuid.hasMatch(company)||!_str(record,200,nonEmpty:true)||!_version(version)||
     !_keys(value,['ok','companyId','published','request','findingStatuses'])||value['ok']!=true||value['companyId']!=company||value['published']!=false||
     (receiptId!=null&&!_uuid.hasMatch(receiptId)))_fail('invalid_response');
  final r=value['request'];
  if(!_keys(r,['recordId','serverVersion','inspection','findings'])||r['recordId']!=record||r['serverVersion']!=version)_fail('invalid_response');
  final i=r['inspection'],f=r['findings'],states=value['findingStatuses'];
  if(!_keys(i,['title','site','inspectedAt'])||!_str(i['title'],500,nonEmpty:true)||!_str(i['site'],500)||!_time(i['inspectedAt'])||
     f is! List||f.length>100||states is! Map<String,dynamic>||states.length!=f.length)_fail('invalid_response');
  final ids=<String>{};
  for(final row in f){
   if(!_keys(row,['recordId','serverVersion','title','description','recommendation','priority','dueAt'])||
      !_str(row['recordId'],200,nonEmpty:true)||!ids.add(row['recordId'] as String)||!_version(row['serverVersion'])||
      !_str(row['title'],500,nonEmpty:true)||!_str(row['description'],12000,nonEmpty:true)||!_str(row['recommendation'],12000)||
      !const ['low','medium','high','critical'].contains(row['priority'])||(row['dueAt']!=''&&!_time(row['dueAt']))||
      !const ['open','awaiting_validation','resolved'].contains(states[row['recordId']]))_fail('invalid_response');
  }
  final encoded=jsonEncode(value);
  if(utf8.encode(encoded).length>490000)_fail('invalid_response');
  return OriginalPublicationReview._(scope,company,record,version,encoded,receiptId,pending);
 }
 String body(String operation){
  if(!_uuid.hasMatch(operation))_fail('invalid_operation');
  final result=jsonEncode({...request,'operation_id':operation});
  if(utf8.encode(result).length>490000)_fail('invalid_response');
  return result;
 }
}

class OriginalPublicationCoordinator {
 final Database db;
 final String scope,companyId,localCompanyId;
 final NeonSyncTransport transport;
 final bool Function() authorized;
 final String Function() newOperationId;
 OriginalPublicationCoordinator({required this.db,required this.scope,required this.companyId,required this.localCompanyId,required this.transport,required this.authorized,required this.newOperationId});
 void _check(){
  if(!authorized()||transport.expectedCompany!=companyId||jsonEncode([transport.expectedAccount,companyId,transport.expectedEpoch])!=scope)_fail('session_closed');
 }
 Future<void> _table(Transaction tx)=>tx.execute('''CREATE TABLE IF NOT EXISTS neon_original_publication_v1(
  scope TEXT NOT NULL, record_id TEXT NOT NULL, version INTEGER NOT NULL,
  preview_json TEXT NOT NULL, body TEXT NOT NULL, receipt_id TEXT,
  PRIMARY KEY(scope,record_id))''');
 Future<List<Map<String,Object?>>> _saved(Transaction tx,String id)=>tx.query('neon_original_publication_v1',where:'scope=? AND record_id=?',whereArgs:[scope,id],limit:1);
 Future<int> _versionReady(Transaction tx,String id)async{
  _check();
  final i=await tx.query('inspections',columns:['id','company_id','status'],where:'id=?',whereArgs:[id],limit:1);
  if(i.length!=1||i.single['company_id']!=localCompanyId||i.single['status']!='Finalizada')_fail('inspection_not_finalized');
  // Conservative: do not publish while the company has pending edits or a
  // frozen sync batch. No scan or enqueue of old records, no implicit sync.
  if((await tx.query('neon_pending_v1',columns:['record_id'],where:'scope=?',whereArgs:[scope],limit:1)).isNotEmpty||
     (await tx.query('neon_batch_v1',where:'scope=?',whereArgs:[scope],limit:1)).isNotEmpty)_fail('publication_pending_sync');
  final known=await tx.query('neon_known_v1',columns:['server_version'],where:'scope=? AND table_name=? AND record_id=?',whereArgs:[scope,'inspections',id],limit:1);
  if(known.length!=1||!_version(known.single['server_version']))_fail('publication_pending_sync');
  return known.single['server_version'] as int;
 }
 OriginalPublicationReview _restore(String id,Map<String,Object?> row){
  final p=OriginalPublicationReview.parse(scope,companyId,id,row['version'] as int,
    jsonDecode(row['preview_json'] as String) as Map<String,dynamic>,receiptId:row['receipt_id'] as String?,pending:row['receipt_id']==null);
  final body=row['body'] as String;
  final operation=(jsonDecode(body) as Map)['operation_id'];
  if(operation is! String||p.body(operation)!=body)_fail('stored_publication_mismatch');
  return p;
 }
 Future<OriginalPublicationReview> review(String id)async{
  _check();
  final cached=await db.transaction<({OriginalPublicationReview? review,int version})>((tx)async{
   await _table(tx);
   final rows=await _saved(tx,id);
   if(rows.isNotEmpty)return (review:_restore(id,rows.single),version:0);
   return (review:null,version:await _versionReady(tx,id));
  });
  _check();
  if(cached.review!=null)return cached.review!;
  final result=await transport.publicationPreview(companyId,id,cached.version);
  _check();
  return OriginalPublicationReview.parse(scope,companyId,id,cached.version,result);
 }
 Future<String> publish(OriginalPublicationReview review,{required bool confirmed})async{
  _check();
  if(!confirmed||review.scope!=scope||review.companyId!=companyId)_fail('publication_confirmation_required');
  final frozen=await db.transaction<({String body,String? receipt})>((tx)async{
   await _table(tx);
   final existing=await _saved(tx,review.recordId);
   if(existing.isNotEmpty){
    final stored=_restore(review.recordId,existing.single);
    if(stored.encoded!=review.encoded)_fail('publication_review_changed');
    if(stored.receiptId!=null)return (body:'',receipt:stored.receiptId);
    if(await _versionReady(tx,review.recordId)!=review.version)_fail('publication_review_changed');
    return (body:existing.single['body'] as String,receipt:null);
   }
   if(await _versionReady(tx,review.recordId)!=review.version)_fail('publication_review_changed');
   final body=review.body(newOperationId());
   await tx.insert('neon_original_publication_v1',{'scope':scope,'record_id':review.recordId,'version':review.version,
     'preview_json':review.encoded,'body':body});
   _check();return (body:body,receipt:null);
  });
  _check();
  if(frozen.receipt!=null)return frozen.receipt!;
  Map<String,dynamic> result;
  try{
   result=await transport.publishInspection(companyId,frozen.body);
  }on CentralSyncException catch(e){
   // A definitive conflict means this exact operation was rejected. The
   // server replays successful identical operations, so re-review is safe.
   if(e.code=='sync_conflict'&&authorized()){
    await db.delete('neon_original_publication_v1',where:'scope=? AND record_id=? AND body=? AND receipt_id IS NULL',
      whereArgs:[scope,review.recordId,frozen.body]);
   }
   rethrow;
  }
  _check();
  final receipt=result['inspectionId'];
  if(receipt is! String||!_uuid.hasMatch(receipt)||result['findings']!=(review.request['findings'] as List).length)_fail('invalid_response');
  await db.transaction((tx)async{
   _check();
   final rows=await _saved(tx,review.recordId);
   if(rows.length!=1||rows.single['body']!=frozen.body||(rows.single['receipt_id']!=null&&rows.single['receipt_id']!=receipt))_fail('stored_publication_mismatch');
   await tx.update('neon_original_publication_v1',{'receipt_id':receipt},where:'scope=? AND record_id=? AND body=?',whereArgs:[scope,review.recordId,frozen.body]);
   _check();
  });
  return receipt;
 }
}
