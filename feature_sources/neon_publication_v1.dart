// Explicit reviewed inspection publication. Dedicated pilot DB only.
// No legacy scan, no automatic publication, no photo/signature upload.
import 'dart:convert';
import 'package:sqflite_common/sqlite_api.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_sync_outbox_v1.dart';

class NeonPublication {
 final NeonOutbox outbox;
 final NeonSyncTransport transport;
 bool _busy=false;
 NeonPublication({required this.outbox,required this.transport}){
  if(transport.expectedAccount!=outbox.account||transport.expectedEpoch!=outbox.epoch||
    transport.expectedCompany!=outbox.companyId) _fail('scope_mismatch');
 }
 Never _fail(String code)=>throw CentralSyncException(code);
 Future<void> initialize()async{
  await outbox.db.execute('CREATE TABLE IF NOT EXISTS neon_publication_v1(scope TEXT NOT NULL, inspection_id TEXT NOT NULL, body TEXT NOT NULL, receipt TEXT, PRIMARY KEY(scope,inspection_id))');
 }
 // Run inside the very same transaction as each local write. Check the old
 // parent as well as the proposed parent so moving a child cannot bypass it.
 // Published snapshots remain immutable locally until explicit revision support.
 static Future<void> guardLocalEdit(Transaction tx,String scope,Map<String,dynamic> row)async{
  final table=row['table'],id=row['id'],payload=row['payload'];
  final parents=<String>{};
  if(table=='inspections'&&id is String)parents.add(id);
  if(const ['answers','non_conformities','action_plans'].contains(table)&&id is String){
   final old=await tx.query(table as String,columns:['inspection_id'],where:'id=?',whereArgs:[id],limit:1);
   if(old.isNotEmpty&&old.single['inspection_id'] is String)parents.add(old.single['inspection_id'] as String);
   if(payload is Map&&payload['inspection_id'] is String)parents.add(payload['inspection_id'] as String);
  }
  for(final parent in parents){
   if((await tx.query('neon_publication_v1',columns:['inspection_id'],where:'scope=? AND inspection_id=?',whereArgs:[scope,parent],limit:1)).isNotEmpty){
    throw const CentralSyncException('publication_locked');
   }
  }
 }
 Future<int> _confirmed(Transaction tx,String table,String id)async{
  const where='scope=? AND table_name=? AND record_id=?';
  final args=[outbox.scope,table,id];
  if((await tx.query('neon_pending_v1',where:where,whereArgs:args,limit:1)).isNotEmpty)_fail('publication_pending_sync');
  final v=await tx.query('neon_known_v1',where:where,whereArgs:args,limit:1);
  if(v.length!=1||(v.single['server_version'] as int)<=0)_fail('publication_pending_sync');
  return v.single['server_version'] as int;
 }
 // The technician supplies reviewed presentation fields, not server versions.
 // The selected finding IDs must exactly match all local NCs of this inspection.
 Future<void> prepare({required String inspectionId,required Map<String,dynamic> inspection,
    required List<Map<String,dynamic>> findings})async{
  if(_busy)_fail('publication_busy');
  _busy=true;
  try{
   if(inspectionId.trim().isEmpty||inspectionId.length>200||findings.length>100)_fail('invalid_publication');
   final reviewed=jsonDecode(jsonEncode(inspection)) as Map<String,dynamic>;
   final selected=(jsonDecode(jsonEncode(findings)) as List).cast<Map<String,dynamic>>();
   if(reviewed.keys.any((k)=>!const ['title','site','inspectedAt'].contains(k))||
     reviewed['title'] is! String||reviewed['inspectedAt'] is! String)_fail('invalid_publication');
   await outbox.db.transaction((tx)async{
    final previous=await tx.query('neon_publication_v1',where:'scope=? AND inspection_id=?',whereArgs:[outbox.scope,inspectionId]);
    if(previous.isNotEmpty)_fail('publication_already_prepared');
    if((await tx.query('neon_batch_v1',where:'scope=?',whereArgs:[outbox.scope],limit:1)).isNotEmpty)_fail('publication_pending_sync');
    final parent=await tx.query('inspections',where:'id=? AND company_id=?',whereArgs:[inspectionId,outbox.companyId],limit:1);
    if(parent.length!=1)_fail('scope_mismatch');
    final actual=await tx.query('non_conformities',columns:['id'],where:'inspection_id=?',whereArgs:[inspectionId]);
    final ids=actual.map((r)=>r['id'] as String).toSet(),seen=<String>{};
    if(selected.length!=ids.length)_fail('publication_incomplete_findings');
    final complete=<Map<String,dynamic>>[];
    for(final f in selected){
     final id=f['recordId'];
     if(id is! String||!ids.contains(id)||!seen.add(id)||
       f.keys.any((k)=>!const ['recordId','title','description','recommendation','priority','dueAt'].contains(k)))_fail('publication_incomplete_findings');
     if(f['title'] is! String||f['description'] is! String||
       !const ['low','medium','high','critical'].contains(f['priority']))_fail('invalid_publication');
     complete.add({...f,'serverVersion':await _confirmed(tx,'non_conformities',id)});
    }
    // Do not publish while any form child is dirty, including responses/actions.
    for(final table in ['answers','action_plans']){
     final dirty=await tx.rawQuery('SELECT 1 FROM neon_pending_v1 p JOIN '+table+' t ON p.record_id=t.id WHERE p.scope=? AND p.table_name=? AND t.inspection_id=? LIMIT 1',[outbox.scope,table,inspectionId]);
     if(dirty.isNotEmpty)_fail('publication_pending_sync');
    }
    final body=jsonEncode({'operation_id':outbox.newOperationId(),'recordId':inspectionId,
      'serverVersion':await _confirmed(tx,'inspections',inspectionId),'inspection':reviewed,'findings':complete});
    if(utf8.encode(body).length>490000)_fail('invalid_publication');
    await tx.insert('neon_publication_v1',{'scope':outbox.scope,'inspection_id':inspectionId,'body':body});
   });
  }finally{_busy=false;}
 }
 // Replay exact saved request. A network failure never clears the operation.
 // A receipt is stored before reporting success. No implicit re-publication.
 Future<Map<String,dynamic>> send(String inspectionId)async{
  if(_busy)_fail('publication_busy');
  _busy=true;
  try{
   final args=[outbox.scope,inspectionId];
   final rows=await outbox.db.query('neon_publication_v1',where:'scope=? AND inspection_id=?',whereArgs:args);
   if(rows.length!=1)_fail('publication_not_prepared');
   final row=rows.single;
   if(row['receipt']!=null)return jsonDecode(row['receipt'] as String) as Map<String,dynamic>;
   final body=row['body'] as String;
   final r=await transport.publishInspection(outbox.companyId,body);
   final expected=(jsonDecode(body)['findings'] as List).length;
   if(r['findings']!=expected)_fail('invalid_response');
   final n=await outbox.db.update('neon_publication_v1',{'receipt':jsonEncode(r)},
     where:'scope=? AND inspection_id=? AND body=? AND receipt IS NULL',whereArgs:[...args,body]);
   if(n!=1)_fail('publication_conflict');
   return r;
  }finally{_busy=false;}
 }
}
