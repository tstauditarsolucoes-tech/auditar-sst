import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_original_save_bridge_v1.dart';
import 'neon_original_company_map_v1.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'neon_original_inspection_signatures_v1.dart';
import 'neon_media_queue_v1.dart';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const old='original-company';
int seq=0;
String op()=> '00000000-0000-4000-8000-'+(++seq).toString().padLeft(12,'0');
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() f,String code)async{
 try{await f();}on CentralSyncException catch(e){check(e.code==code,'expected '+code+' got '+e.code);return;}
 throw StateError('expected '+code);
}
Future<void> main()async{
 sqfliteFfiInit();
 final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
 try{
  for(final ddl in [
   'CREATE TABLE companies(id TEXT PRIMARY KEY,name TEXT NOT NULL,logo_path TEXT)',
   'CREATE TABLE worksites(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL,type TEXT NOT NULL)',
   'CREATE TABLE sectors(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL)',
   'CREATE TABLE workers(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,name TEXT NOT NULL,aso_path TEXT)',
   'CREATE TABLE inspections(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,area TEXT NOT NULL,checklist_type TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL,technician_signature_path TEXT)',
   'CREATE TABLE answers(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,question_id TEXT NOT NULL,status TEXT NOT NULL)',
   'CREATE TABLE non_conformities(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,code TEXT NOT NULL,description TEXT NOT NULL,created_at TEXT NOT NULL)',
   'CREATE TABLE action_plans(id TEXT PRIMARY KEY,inspection_id TEXT NOT NULL,answer_id TEXT NOT NULL,non_conformity TEXT NOT NULL,corrective_action TEXT NOT NULL,priority TEXT NOT NULL,status TEXT NOT NULL)',
   'CREATE TABLE sst_records(id TEXT PRIMARY KEY,company_id TEXT NOT NULL,type TEXT NOT NULL,title TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL,priority TEXT NOT NULL,payload TEXT NOT NULL)',
   'CREATE TABLE device_sync_changes(id TEXT PRIMARY KEY)'
  ]){await db.execute(ddl);}
  await db.insert('companies',{'id':old,'name':'Original'});
  await db.insert('device_sync_changes',{'id':'old-queue'});
  Map<String,Object?> inspection(String id)=>{'id':id,'company_id':old,'area':'QA','checklist_type':'QA','date':'2026-12-08','status':'Rascunho','technician_signature_path':'local-only'};
  await db.insert('inspections',inspection('historical'));
  final p=DeviceProfile('qa','QA','tecnico',[const DeviceCompany(c,'QA','technician',old)],legacyUserId:'old-user');
  final map=NeonOriginalCompanyMap.fromProfile(p,'old-user',old);
  final out=NeonOutbox(db,account:'qa',companyId:c,epoch:'sst-qa-original-save',deviceId:'qa',platform:'windows',newOperationId:op);
  bool allowed=true;
  final bridge=NeonOriginalSaveBridge(mapping:map,outbox:out,authorized:()=>allowed,isolatedQaCopy:true,allowRonda:true);
  await bridge.initialize();
  await fails(()=>bridge.save(table:'inspections',id:'historical',write:(tx)async{throw StateError('must not run');}),'historical_record_requires_review');
  await bridge.save(table:'inspections',id:'new',write:(tx)async{await tx.insert('inspections',inspection('new'));});
  final queued=await out.pending();
  check(queued.length==1,'new record only');
  final payload=jsonDecode(queued.single['change_json'] as String)['payload'];
  check(payload['company_id']==c&&!payload.containsKey('technician_signature_path'),'canonical company, no private path');
  await bridge.save(table:'inspections',id:'new',write:(tx)async{await tx.update('inspections',{'status':'Finalizada'},where:'id=?',whereArgs:['new']);});
  check((await out.pending()).single['local_version']==2,'version advances');
  await fails(()=>bridge.save(table:'inspections',id:'failed',write:(tx)async{await tx.insert('inspections',{...inspection('failed'),'company_id':'other'});}), 'scope_mismatch');
  check((await db.query('inspections',where:'id=?',whereArgs:['failed'])).isEmpty,'bad form transaction rolled back');
  await fails(()=>bridge.save(table:'inspections',id:'closed',write:(tx)async{await tx.insert('inspections',inspection('closed'));allowed=false;}),'session_closed');
  check((await db.query('inspections',where:'id=?',whereArgs:['closed'])).isEmpty,'session loss rolls back');
  check((await db.query('inspections',where:'id=?',whereArgs:['new'])).single['technician_signature_path']=='local-only','local signature retained');
  check((await db.query('device_sync_changes')).single['id']=='old-queue','legacy queue untouched');
  check((await out.pending()).length==1,'no failed edit queued');
  allowed=true;
  const ronda='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
  const broken='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
  Map<String,Object?> row(String id)=>{'id':id,'company_id':old,'type':'OBSERVACAO_SEGURANCA','title':'QA Ronda','date':'2026-12-08','status':'Rascunho','priority':'Média','payload':jsonEncode({'roundType':'RONDA_EXPRESSA','roundId':'qa-round','description':'Original note','photoPath':'/home/qa/private.jpg','photoPath2':'/home/qa/private2.jpg'})};
  final photos=[
   {'slot':1,'assetId':'dddddddd-dddd-8ddd-8ddd-dddddddddddd','sha256':List.filled(64,'a').join(),'mime':'image/jpeg','size':100},
   {'slot':2,'assetId':'eeeeeeee-eeee-8eee-8eee-eeeeeeeeeeee','sha256':List.filled(64,'b').join(),'mime':'image/png','size':200}
  ];
  var stages=0;
  await bridge.saveNewRonda(id:ronda,originalRow:row(ronda),stagePhotos:()async{stages++;return photos;});
  final saved=(await db.query('sst_records',where:'id=?',whereArgs:[ronda])).single;
  final rondaPayload=jsonDecode(saved['payload'] as String) as Map;
  check(rondaPayload['description']=='Original note'&&rondaPayload['photoPath']=='/home/qa/private.jpg'&&rondaPayload['photoPath2']=='/home/qa/private2.jpg'&&rondaPayload['photoAssets'].length==2,'two photo manifest in original row');
  final pending=(await out.pending()).map((r)=>jsonDecode(r['change_json'] as String) as Map).singleWhere((r)=>r['id']==ronda);
  check(pending['payload']['company_id']==c,'ronda mapped company');
  check(!jsonEncode(pending).contains('/home/qa/'),'no local paths');
  await fails(()=>bridge.saveNewRonda(id:ronda,originalRow:row(ronda),stagePhotos:()async{stages++;return photos;}),'record_conflict');
  check(stages==1,'existing record blocked before stage');
  await fails(()=>bridge.saveNewRonda(id:broken,originalRow:row(broken),stagePhotos:()async=>[{'slot':3}]),'invalid_ronda_payload');
  check((await db.query('sst_records',where:'id=?',whereArgs:[broken])).isEmpty,'invalid manifest rolled back');
  await fails(()=>bridge.saveNewRonda(id:broken,originalRow:row(broken),stagePhotos:()async{allowed=false;return photos;}),'session_closed');
  check((await db.query('sst_records',where:'id=?',whereArgs:[broken])).isEmpty,'logout rolled back ronda');
  allowed=true;
  check((await out.pending()).length==2,'only valid rows queued');
  // Original Ronda also accepts text-only observations.
  const textId='ffffffff-ffff-4fff-8fff-ffffffffffff';
  final textRow={...row(textId),'payload':jsonEncode({'roundType':'RONDA_EXPRESSA','roundId':'qa-round','description':'Observação somente por texto'})};
  await bridge.saveNewRonda(id:textId,originalRow:textRow);
  final textSaved=(await db.query('sst_records',where:'id=?',whereArgs:[textId])).single;
  check((jsonDecode(textSaved['payload'] as String)['photoAssets'] as List).isEmpty,'text-only row accepted');
  await fails(()=>bridge.saveNewRonda(id:broken,originalRow:row(broken)),'private_file_requires_upload');
  await fails(()=>bridge.saveNewRonda(id:broken,originalRow:row(broken),stagePhotos:()async=>[photos.first]),'private_file_requires_upload');
  await fails(()=>bridge.saveNewRonda(id:broken,originalRow:{...textRow,'id':broken},stagePhotos:()async=>[]),'invalid_ronda_payload');
  check((await db.query('sst_records',where:'id=?',whereArgs:[broken])).isEmpty,'missing evidence blocks save');
  check((await out.pending()).length==3,'text-only row queued; no incomplete photos');
  final meta=<String,Object>{'companyId':c,'recordId':'ronda-'+ronda,'kind':'photo',...(Map<String,Object>.from(photos.first)..remove('slot'))};
  check(!await bridge.rondaAssetAccepted(meta),'no photo upload before parent ack');
  final batch=(await out.prepare())!;
  final accepted=(jsonDecode(batch.body)['changes'] as List).map((r)=>{'table':r['table'],'id':r['id'],'localVersion':r['localVersion'],'serverVersion':10}).toList();
  await out.complete(batch,{'ok':true,'processed':accepted.length,'accepted':accepted.length,'version':10,'acceptedChanges':accepted,'conflicts':[]});
  check(await bridge.rondaAssetAccepted(meta),'exact photo allowed after parent ack');
  check(!await bridge.rondaAssetAccepted({...meta,'sha256':'wrong'}),'wrong evidence blocked');
  check(!await bridge.rondaAssetAccepted({...meta,'companyId':'other'}),'wrong company blocked');
  allowed=false;
  await fails(()async{await bridge.rondaAssetAccepted(meta);},'session_closed');
  allowed=true;
  final head=inspection('group-inspection');
  final answer=<String,Object?>{'id':'group-answer','inspection_id':'group-inspection','question_id':'question','status':'NC'};
  final finding=<String,Object?>{'id':'group-finding','inspection_id':'group-inspection','answer_id':'group-answer','code':'NC01','description':'QA finding','created_at':'2026-12-08'};
  final plan=<String,Object?>{'id':'group-plan','inspection_id':'group-inspection','answer_id':'group-answer','non_conformity':'QA finding','corrective_action':'QA correction','priority':'Alta','status':'Aberto'};
  await fails(()=>bridge.saveInspectionGroup(inspection:head,answers:[answer],findings:[{...finding,'answer_id':'missing'}],plans:[plan]),'missing_parent');
  check((await db.query('inspections',where:'id=?',whereArgs:['group-inspection'])).isEmpty,'whole group rolled back');
  check((await db.query('answers')).isEmpty&& (await out.pending()).isEmpty,'no partial answers or outbox entries');
  await bridge.saveInspectionGroup(inspection:head,answers:[answer],findings:[finding],plans:[plan]);
  check((await out.pending()).length==4,'inspection and three children queued together');
  check((await db.query('action_plans')).single['corrective_action']=='QA correction','original plan saved');
  await fails(()=>bridge.saveInspectionGroup(inspection:head,answers:[answer,answer]),'invalid_edit_group');
  await fails(()=>bridge.saveInspectionGroup(inspection:head,answers:[{...answer,'inspection_id':'new'}]),'scope_mismatch');
  await fails(()=>bridge.saveInspectionGroup(inspection:inspection('historical')),'historical_record_requires_review');
  await bridge.saveInspectionGroup(inspection:{...head,'status':'Finalizada'},answers:[{...answer,'status':'Conforme'}]);
  check((await db.query('answers')).single['status']=='Conforme','explicit group edit');
  check((await db.query('non_conformities')).single['id']=='group-finding','omitted records not deleted');
  check((await db.query('device_sync_changes')).single['id']=='old-queue','legacy queue remains untouched');
  var writes=0;
  await bridge.saveInspectionWithOriginalWriter(inspectionId:'writer-inspection',answerIds:['writer-answer'],write:(tx)async{
   writes++;
   await tx.insert('inspections',inspection('writer-inspection'));
   await tx.insert('answers',{...answer,'id':'writer-answer','inspection_id':'writer-inspection'});
  });
  check(writes==1,'original writer invoked exactly once');
  check((await out.pending()).length==6,'writer queues explicit rows');
  await fails(()=>bridge.saveInspectionWithOriginalWriter(inspectionId:'writer-failure',answerIds:['missing-answer'],write:(tx)async{
   await tx.insert('inspections',inspection('writer-failure'));
  }),'missing_saved_record');
  check((await db.query('inspections',where:'id=?',whereArgs:['writer-failure'])).isEmpty,'original writer rollback');
  await fails(()=>bridge.saveInspectionWithOriginalWriter(inspectionId:'historical',write:(tx)async{writes++;}),'historical_record_requires_review');
  check(writes==1,'historical guard before original writer');
  await fails(()=>bridge.saveInspectionWithOriginalWriter(inspectionId:'writer-inspection',answerIds:['group-answer'],write:(tx)async{writes++;}),'scope_mismatch');
  check(writes==1,'cross inspection guard before original writer');

  // The real transport receives the frozen records from the original SQL
  // writer, not a second set of reconstructed form data.
  final jwt='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':'qa'}))).replaceAll('=','')}.token';
  final sentBodies=<String>[];
  bool offline=true,logoutDuringSend=false;
  NeonSyncTransport transport(String company)=>NeonSyncTransport(
   origin:Uri.parse('https://central.example'),expectedEpoch:out.epoch,
   expectedAccount:out.account,expectedCompany:company,token:()async=>jwt,
   sender:(method,uri,token,body)async{
    if(uri.path=='/api/v1/sync/capabilities')return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':out.epoch}));
    check(method=='POST'&&uri.path=='/api/v1/companies/$c/sync/push','scoped original send');
    sentBodies.add(body!);
    if(offline)return const CentralResponse(503,'');
    final changes=(jsonDecode(body)['changes'] as List);
    final acks=changes.map((r)=>{'table':r['table'],'id':r['id'],'localVersion':r['localVersion'],'serverVersion':11}).toList();
    if(logoutDuringSend)allowed=false;
    return CentralResponse(200,jsonEncode({'ok':true,'processed':acks.length,'accepted':acks.length,'version':11,'acceptedChanges':acks,'conflicts':[]}));
   });
  await fails(()async{await bridge.pushPending(transport('bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb'));},'scope_mismatch');
  check(sentBodies.isEmpty,'other company blocked before network');
  await fails(()async{await bridge.pushPending(transport(c));},'central_not_ready');
  check((await out.pending()).length==6,'offline retains original records');
  final frozen=(await out.prepare())!.body;
  offline=false;logoutDuringSend=true;
  await fails(()async{await bridge.pushPending(transport(c));},'session_closed');
  check((await out.prepare())!.body==frozen,'logout retains uncertain operation');
  allowed=true;logoutDuringSend=false;
  final pushed=await bridge.pushPending(transport(c));
  check(pushed['accepted']==6&&pushed['conflicts']==0&&pushed['sentBatches']==1,'all original queued records accepted');
  check(sentBodies.length==3&&sentBodies.every((b)=>b==frozen),'same operation after failure and logout');
  check((await out.pending()).isEmpty,'acknowledgements clear only Neon queue');
  check((await db.query('device_sync_changes')).single['id']=='old-queue','old GS queue untouched');
  check((await db.query('inspections',where:'id=?',whereArgs:['historical'])).length==1,'historical record untouched');

  // Receive a remote inspection from the same company without changing
  // historical records or allowing a partially applied cursor.
  Map<String,dynamic> remote(String id,int version)=>{'table':'inspections','id':id,'companyId':c,
   'deleted':false,'serverVersion':version,'payload':{...inspection(id),'company_id':c}..remove('technician_signature_path')};
  var incoming=[remote('received',12),remote('historical',13)];
  var expectedCursor=0,pullRequests=0;
  var pullOffline=false;
  final pull=NeonSyncTransport(origin:Uri.parse('https://central.example'),expectedEpoch:out.epoch,
   expectedAccount:out.account,expectedCompany:c,token:()async=>jwt,
   sender:(method,uri,token,body)async{
    if(uri.path=='/api/v1/sync/capabilities')return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':out.epoch}));
    check(method=='GET'&&uri.path=='/api/v1/companies/$c/sync/pull','scoped pull');
    pullRequests++;
    check(uri.queryParameters['sinceVersion']=='$expectedCursor','durable cursor used');
    if(pullOffline)return const CentralResponse(503,'');
    final last=incoming.isEmpty?expectedCursor:incoming.last['serverVersion'];
    return CentralResponse(200,jsonEncode({'ok':true,'changes':incoming,'nextSinceVersion':last,'version':last,'hasMore':false}));
   });
  check(!await bridge.synchronizeOnce(pull,receive:false),'send-only cycle idle');
  check(pullRequests==0,'receiving disabled by default');
  await fails(()async{await bridge.synchronizeOnce(pull,receive:true);},'historical_record_requires_review');
  check((await db.query('inspections',where:'id=?',whereArgs:['received'])).isEmpty,'entire incoming page rolled back');
  check((await db.query('neon_cursor_v1')).isEmpty,'cursor not advanced');
  incoming=[remote('received',12)];
  check(await bridge.synchronizeOnce(pull,receive:true),'receive-only cycle applies incoming row');
  check((await db.query('neon_cursor_v1')).single['cursor']==12,'incoming cursor committed');
  final receivedRow=(await db.query('inspections',where:'id=?',whereArgs:['received'])).single;
  check(receivedRow['company_id']==old&&receivedRow['area']=='QA','local company identity retained');
  check((await db.query('inspections',where:'id=?',whereArgs:['historical'])).single['technician_signature_path']=='local-only','historical local file retained');
  check((await out.pending()).isEmpty,'receiving does not enqueue a duplicate');
  expectedCursor=12;
  incoming=[remote('received-next',13)];
  pullOffline=true;
  await fails(()async{await bridge.synchronizeOnce(pull,receive:true);},'central_not_ready');
  check((await db.query('neon_cursor_v1')).single['cursor']==12,'offline pull retains cursor');
  pullOffline=false;
  check(await bridge.synchronizeOnce(pull,receive:true),'automatic retry applies next page');
  expectedCursor=13;incoming=[];
  check(!await bridge.synchronizeOnce(pull,receive:true),'empty pull reports no changes');
  check((await db.query('inspections',where:'id=?',whereArgs:['received-next'])).length==1,'no duplicate after retry');
  // An interrupted push must not make a subsequent pull in the same cycle.
  await bridge.save(table:'inspections',id:'cycle-offline',write:(tx)async{await tx.insert('inspections',inspection('cycle-offline'));});
  offline=true;
  final requestsBefore=pullRequests;
  await fails(()async{await bridge.synchronizeOnce(transport(c),receive:true);},'central_not_ready');
  check(pullRequests==requestsBefore,'failed push prevents pull');
  check((await out.pending()).length==1,'failed cycle retains queued row');
  check((await db.query('neon_cursor_v1')).single['cursor']==13,'failed push leaves cursor unchanged');
  final png=Uint8List.fromList([137,80,78,71,13,10,26,10,1]);
  final signed=NeonOriginalInspectionSignatures(companyId:c,recordId:'signed',selected:{'technician':png,'responsible':png});
  await bridge.saveSignedInspection(id:'signed',signatures:signed,write:(tx)async{
   await tx.insert('inspections',inspection('signed'));
  });
  final signedChange=(await out.pending()).map((r)=>jsonDecode(r['change_json'] as String) as Map).singleWhere((r)=>r['id']=='signed');
  final portable=signedChange['payload']['signature_assets_v1'] as String;
  check(jsonEncode(decodeInspectionSignatureManifest(c,'signed',portable))==jsonEncode(await bridge.inspectionSignatureManifest('signed')),'portable manifest queued with original row');
  check(!portable.contains('local-only')&&!portable.contains('bytes'),'no private paths or bytes in manifest');
  final staged=await db.query('neon_original_signature_stage_v1',where:'record_id=?',whereArgs:['signed']);
  check(staged.length==2&&staged.every((r)=>r['size']==png.length),'two private copies atomically staged');
  check((await db.query('inspections',where:'id=?',whereArgs:['signed'])).single['technician_signature_path']=='local-only','original signature path preserved');
  final partial=NeonOriginalInspectionSignatures(companyId:c,recordId:'signed-partial',selected:{'responsible':png});
  await fails(()=>bridge.saveSignedInspection(id:'signed-partial',signatures:partial,write:(tx)async{
   await tx.insert('inspections',inspection('signed-partial'));
  }),'private_file_requires_upload');
  check((await db.query('inspections',where:'id=?',whereArgs:['signed-partial'])).isEmpty,'missing signature rolls back original row');
  check((await out.pending()).length==2,'failed signature staging rolls back outbox');
  check((await db.query('neon_original_signature_stage_v1')).length==2,'no partial signature staging');
  var mediaCalls=0,mediaMode='offline';
  Future<CentralResponse> mediaSender(Uri origin,String token,NeonMediaItem item)async{
   mediaCalls++;
   check(item.kind=='signature'&&item.recordId=='signed'&&item.companyId==c,'signature scope');
   if(mediaMode=='offline')throw StateError('offline');
   final receipt=Map<String,Object>.of(item.metadata);
   if(mediaMode=='bad')receipt['sha256']='wrong';
   if(mediaMode=='logout')allowed=false;
   return CentralResponse(201,jsonEncode({'ok':true,'asset':receipt}));
  }
  check(!await bridge.sendStagedSignatureOnce(transport(c),sender:mediaSender),'unconfirmed parent blocks upload');
  check(mediaCalls==0,'no media call before structured acknowledgement');
  offline=false;
  await bridge.pushPending(transport(c));
  await fails(()async{await bridge.sendStagedSignatureOnce(transport(c),sender:mediaSender);},'connection_unavailable');
  mediaMode='bad';
  await fails(()async{await bridge.sendStagedSignatureOnce(transport(c),sender:mediaSender);},'invalid_media_ack');
  mediaMode='logout';
  await fails(()async{await bridge.sendStagedSignatureOnce(transport(c),sender:mediaSender);},'session_closed');
  allowed=true;
  check((await db.query('neon_original_signature_receipt_v1')).isEmpty,'no receipt on uncertain upload');
  mediaMode='ok';
  final beforeOptIn=mediaCalls;
  check(!await bridge.synchronizeOnce(transport(c),receive:false),'default cycle leaves media alone');
  check(mediaCalls==beforeOptIn,'no media without sender opt-in');
  check(await bridge.synchronizeOnce(transport(c),receive:false,signatureSender:mediaSender),'first signature confirmed by foreground cycle');
  check(await bridge.synchronizeOnce(transport(c),receive:false,signatureSender:mediaSender),'second signature confirmed by foreground cycle');
  check(!await bridge.synchronizeOnce(transport(c),receive:false,signatureSender:mediaSender),'no duplicate upload');
  check((await db.query('neon_original_signature_receipt_v1')).length==2,'both exact receipts persisted');
  check((await db.query('neon_original_signature_stage_v1')).length==2,'local copies retained');
  final receivedSignatures=NeonOriginalInspectionSignatures(companyId:c,recordId:'remote-signed',selected:{'technician':png});
  final signedRemote=remote('remote-signed',14);
  (signedRemote['payload'] as Map)['signature_assets_v1']=jsonEncode(receivedSignatures.manifest);
  incoming=[signedRemote];
  check(await bridge.synchronizeOnce(pull,receive:true),'remote signature references received');
  check((await bridge.inspectionSignatureManifest('remote-signed')).single['assetId']==receivedSignatures.signatures.single.assetId,'portable reference on second device');
  check((await db.query('inspections',where:'id=?',whereArgs:['remote-signed'])).single['technician_signature_path']==null,'no invented local path');
  var downloads=0;
  Future<Uint8List> signatureReader(Uri origin,String token,String company,String record,Map<String,dynamic> ref)async{
   downloads++;
   check(company==c&&record=='remote-signed'&&ref['role']=='technician','remote signature bound to selected inspection');
   return Uint8List.fromList(png);
  }
  final localSignatures=await bridge.readInspectionSignatures('signed',pull,reader:signatureReader);
  check(localSignatures.length==2&&downloads==0,'staged signatures readable offline');
  final restored=await bridge.readInspectionSignatures('remote-signed',pull,reader:signatureReader);
  check(restored.length==1&&restored['technician']!.last==1&&downloads==1,'remote signature bytes verified');
  await fails(()async{await bridge.readInspectionSignatures('remote-signed',pull,reader:(o,t,c,r,m)async=>Uint8List.fromList([...png.take(8),9]));},'media_integrity_error');
  await fails(()async{await bridge.readInspectionSignatures('remote-signed',pull,reader:(o,t,c,r,m)async{allowed=false;return png;});},'session_closed');
  allowed=true;
  expectedCursor=14;
  final invalidRemote=remote('bad-signed',15);
  (invalidRemote['payload'] as Map)['signature_assets_v1']=jsonEncode(receivedSignatures.manifest);
  incoming=[invalidRemote];
  await fails(()async{await bridge.receivePending(pull);},'invalid_signature_manifest');
  check((await db.query('neon_cursor_v1')).single['cursor']==14,'invalid manifest never advances cursor');
  // Explicit resolution, with both original snapshots retained. The user
  // reviews text only; the rejected signed remote page stays untouched.
  for(final id in ['local-wins','remote-wins','tombstone']){
   await bridge.save(table:'sectors',id:id,write:(tx)async{
    await tx.insert('sectors',{'id':id,'company_id':old,'name':'local $id'});
   });
  }
  final disputed=(await out.prepare())!;
  final disputedRows=jsonDecode(disputed.body)['changes'] as List;
  check(disputedRows.length==3,'only newly queued conflict fixtures');
  await out.complete(disputed,{'ok':true,'processed':3,'accepted':0,'version':20,
   'acceptedChanges':[],'conflicts':disputedRows.map((r)=>{
    'table':r['table'],'id':r['id'],'localVersion':r['localVersion'],'serverVersion':20,
    'deleted':r['id']=='tombstone','payload':r['id']=='tombstone'?null:
     {'id':r['id'],'company_id':c,'name':'server ${r['id']}'}
   }).toList()});
  final conflicts=await bridge.listConflicts();
  check(conflicts.length==3,'all disputed records listed');
  Map<String,Object?> find(String id)=>conflicts.singleWhere((r)=>r['record_id']==id);
  Future<void> decide(String id,bool keep,{String? remoteToken})async{
   final r=find(id);
   await bridge.resolveTextConflict(table:'sectors',id:id,
    expectedLocal:r['change_json'] as String,
    expectedRemote:remoteToken??r['conflict_json'] as String,keepLocal:keep);
  }
  await fails(()=>decide('local-wins',true,remoteToken:'{}'),'stale_conflict');
  allowed=false;
  await fails(()=>decide('local-wins',true),'session_closed');
  allowed=true;
  await fails(()=>decide('tombstone',true),'conflict_requires_review');
  await decide('local-wins',true);
  final rebased=(await out.pending()).singleWhere((r)=>r['record_id']=='local-wins');
  check(rebased['base_version']==20&&rebased['local_version']==21&&rebased['conflict_json']==null,
   'explicit local decision rebases without losing edit');
  final frozenDecision=(await out.prepare())!;
  await fails(()=>decide('remote-wins',false),'pending_batch');
  await out.complete(frozenDecision,{'ok':true,'processed':1,'accepted':1,'version':21,
   'acceptedChanges':[{'table':'sectors','id':'local-wins','localVersion':21,'serverVersion':21}],
   'conflicts':[]});
  await decide('remote-wins',false);
  check((await db.query('sectors',where:'id=?',whereArgs:['local-wins'])).single['name']=='local local-wins','local winner intact');
  check((await db.query('sectors',where:'id=?',whereArgs:['remote-wins'])).single['name']=='server remote-wins','remote winner applied');
  check((await bridge.listConflicts()).single['record_id']=='tombstone','unsupported deletion preserved');
  check((await db.query('neon_conflict_decisions_v1')).length==2,'both decisions audited');
  await fails(()=>decide('remote-wins',false),'stale_conflict');
  check((await db.query('neon_cursor_v1')).single['cursor']==14,'decisions never advance pull cursor');
  check((await db.query('device_sync_changes')).single['id']=='old-queue','legacy queue untouched after resolution');
  // A profile-seeded company may appear on the initial sync feed. Reject
  // divergence before accepting its exact snapshot; do not scan history.
  Map<String,dynamic> remoteCompany(Map<String,dynamic> payload)=>{'table':'companies',
   'id':c,'companyId':c,'deleted':false,'serverVersion':22,'payload':payload};
  final originalCompany=(await db.query('companies')).single;
  final exact={'id':c,'name':originalCompany['name']};
  incoming=[remoteCompany({...exact,'name':'different'}),remote('after-company',23)];
  await fails(()async{await bridge.receivePending(pull);},'historical_record_requires_review');
  check((await db.query('neon_cursor_v1')).single['cursor']==14,'divergent seed blocks cursor');
  check((await db.query('inspections',where:'id=?',whereArgs:['after-company'])).isEmpty,'no partial receive');
  incoming=[remoteCompany({'id':c}),remote('after-company',23)];
  await fails(()async{await bridge.receivePending(pull);},'historical_record_requires_review');
  incoming=[remoteCompany({...exact,'unknown_field':'unexpected'}),remote('after-company',23)];
  await fails(()async{await bridge.receivePending(pull);},'historical_record_requires_review');
  incoming=[remoteCompany(exact),remote('after-company',23)];
  final firstCompany=await bridge.receivePending(pull);
  check(firstCompany['cursor']==23&&firstCompany['applied']==2,'matching seed permits subsequent records');
  check(jsonEncode((await db.query('companies')).single)==jsonEncode(originalCompany),'company row untouched');
  check((await db.query('neon_known_v1',where:'table_name=? AND record_id=?',whereArgs:['companies',c])).single['server_version']==22,'confirmed central version');
  check((await db.query('inspections',where:'id=?',whereArgs:['after-company'])).single['company_id']==old,'subsequent original record received');
  check((await out.pending()).length==1,'no company or historical enrollment');
  expectedCursor=23;incoming=[];
  check((await bridge.receivePending(pull))['applied']==0,'repeat pull is idle');
  check((await db.query('device_sync_changes')).single['id']=='old-queue','legacy queue still untouched');
  bridge.close();
  print('NEON_ORIGINAL_SAVE_BRIDGE_QA_OK');
 }finally{await db.close();}
}
