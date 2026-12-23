// Actual original database insert seam. Explicit opt-in for a disposable
// copy of the original user database only; no new UI, no historical scan.
import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';
import 'neon_original_session_v1.dart';
import 'neon_device_auth_v1.dart';
import 'neon_original_company_map_v1.dart';
import 'neon_original_save_bridge_v1.dart';
import 'neon_original_inspection_signatures_v1.dart';
import 'neon_original_signature_read_native_v1.dart'
 if (dart.library.js_interop) 'neon_original_signature_read_web_v1.dart';
import 'neon_sync_outbox_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_original_signature_sender_native_v1.dart'
 if (dart.library.js_interop) 'neon_original_signature_sender_web_v1.dart';

const neonOriginalSaveQa=neonOriginalWebProduction
 ? bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_SAVE',defaultValue:false)
 : bool.fromEnvironment('SST_NEON_ORIGINAL_SAVE_QA',defaultValue:false);
const neonOriginalSignatureQa=bool.fromEnvironment('SST_NEON_ORIGINAL_SIGNATURE_QA',defaultValue:false);
const neonOriginalSignatureUploadQa=bool.fromEnvironment('SST_NEON_ORIGINAL_SIGNATURE_UPLOAD_QA',defaultValue:false);
const neonOriginalReceiveQa=neonOriginalWebProduction
 ? bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_RECEIVE',defaultValue:false)
 : bool.fromEnvironment('SST_NEON_ORIGINAL_RECEIVE_QA',defaultValue:false);
const _qaDb=String.fromEnvironment('SST_NEON_ORIGINAL_SAVE_DB_NAME');
const _platform=String.fromEnvironment('SST_NEON_ORIGINAL_SAVE_PLATFORM');
class NeonOriginalInspectionInsert {
 static bool _syncing=false;
 // Login-only QA candidates must never appear to save a synchronized
 // inspection while the foreground Neon writer is disabled. The legacy
 // build retains its original SQLite behavior.
 static void _requireQaSave(){
  if(neonOriginalQa&&!neonOriginalSaveQa){
   throw StateError('Esta versão de homologação permite acesso, mas não grava vistorias no Neon. Use um candidato de sincronização autorizado.');
  }
 }
 static Future<NeonOriginalSaveBridge> _attach(Database db,NeonDeviceAuth auth,String company)async{
  final profile=auth.profile;
  if(profile==null||profile.legacyUserId==null){
   throw StateError('Vistoria sem empresa autorizada.');
  }
  if(!originalQaDatabaseAllowed(db.path,profile,auth.epoch,_qaDb,_platform)){
   throw StateError('Banco descartável de homologação não autorizado.');
  }
  final map=NeonOriginalCompanyMap.fromProfile(profile,profile.legacyUserId!,company);
  bool authorized()=>identical(NeonOriginalSession.auth,auth)&&map.matches(auth.profile);
  if(!authorized())throw StateError('Sessão encerrada.');
  // Stable device identifier for this QA database; never read or drain the
  // previous Apps Script queue, and never derive the ID from a private path.
  final device=await db.transaction((tx)async{
   await tx.execute('CREATE TABLE IF NOT EXISTS neon_original_device_v1(slot INTEGER PRIMARY KEY CHECK(slot=1),device_id TEXT NOT NULL)');
   final existing=await tx.query('neon_original_device_v1',where:'slot=1',limit:1);
   if(existing.isNotEmpty)return existing.single['device_id'] as String;
   final value=const Uuid().v4();
   await tx.insert('neon_original_device_v1',{'slot':1,'device_id':value});
   return value;
  });
  final outbox=NeonOutbox(db,account:map.account,companyId:map.centralCompanyId,
   epoch:auth.epoch,deviceId:device,platform:_platform,newOperationId:()=>const Uuid().v4());
  return NeonOriginalSaveBridge(mapping:map,outbox:outbox,authorized:authorized,isolatedQaCopy:true);
 }
 /// Reuse the original foreground sync coordinator. Sending remains limited
 /// to explicit QA edits; receiving requires its own opt-in and an isolated
 /// database. Never scan the Apps Script queue or enroll historical rows.
 static Future<bool> synchronize(Database db)async{
  if(!neonOriginalQa||!neonOriginalSaveQa||_syncing)return false;
  final auth=NeonOriginalSession.auth,profile=auth?.profile;
  if(auth==null||profile==null||profile.legacyUserId==null)return false;
  if(!originalQaDatabaseAllowed(db.path,profile,auth.epoch,_qaDb,_platform))return false;
  _syncing=true;
  try{
   // Without explicit receive opt-in, retain the previous send-only guard.
   final exists=await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name='neon_pending_v1'");
   if(exists.isEmpty&&!neonOriginalReceiveQa)return false;
   final companies=profile.companies.where((company)=>company.legacyId!=null&&
    const ['technician','auditar_admin'].contains(company.role));
   return await runScopedSyncRound(companies,
    isCurrent:()=>identical(NeonOriginalSession.auth,auth)&&identical(auth.profile,profile),
    synchronize:(company)async{
     final bridge=await _attach(db,auth,company.legacyId!);
     try{
      await bridge.initialize();
      return await bridge.synchronizeOnce(auth.transportFor(company.id),
       receive:neonOriginalReceiveQa,
       signatureSender:neonOriginalSignatureQa&&neonOriginalSignatureUploadQa
        ?originalSignatureSender(auth.epoch):null);
     }finally{bridge.close();}
    });
  }finally{_syncing=false;}
 }

 /// Authorized entry points for the original application's future conflict
 /// review screen. No legacy queue, automatic winner or cross-company lookup.
 static Future<List<Map<String,Object?>>> listConflicts(Database db,String company)async{
  _requireQaSave();
  final auth=NeonOriginalSession.auth;
  if(!neonOriginalQa||auth==null)throw StateError('Sessão de homologação necessária.');
  final bridge=await _attach(db,auth,company);
  try{await bridge.initialize();return await bridge.listConflicts();}
  finally{bridge.close();}
 }
 static Future<void> resolveTextConflict(Database db,String company,{
  required String table,required String id,required String expectedLocal,
  required String expectedRemote,required bool keepLocal})async{
  _requireQaSave();
  final auth=NeonOriginalSession.auth;
  if(!neonOriginalQa||auth==null)throw StateError('Sessão de homologação necessária.');
  final bridge=await _attach(db,auth,company);
  try{
   await bridge.initialize();
   await bridge.resolveTextConflict(table:table,id:id,expectedLocal:expectedLocal,
    expectedRemote:expectedRemote,keepLocal:keepLocal);
  }finally{bridge.close();}
 }

 // Preserve the original finalization update and its exact SQLite options.
 // Never write an unreviewed row, scan historical data or clear signatures.
 static Future<int> updateFinalData(Database db,String table,Map<String,Object?> values,{
  String? where,List<Object?>? whereArgs,ConflictAlgorithm? conflictAlgorithm,
 })async{
  Future<int> originalWrite(DatabaseExecutor executor)=>executor.update(table,values,
   where:where,whereArgs:whereArgs,conflictAlgorithm:conflictAlgorithm);
  _requireQaSave();
  if(!neonOriginalQa)return originalWrite(db);
  if(table!='inspections'||where?.replaceAll(' ','')!='id=?'||whereArgs==null||
     whereArgs.length!=1||whereArgs.single is! String||values.containsKey('id')||
     values.containsKey('company_id'))throw StateError('Finalização fora do escopo de homologação.');
  final id=whereArgs.single as String;
  final rows=await db.query(table,where:'id=?',whereArgs:[id],limit:1);
  final auth=NeonOriginalSession.auth;
  if(rows.length!=1||auth==null||rows.single['company_id'] is! String)throw StateError('Vistoria não autorizada.');
  final bridge=await _attach(db,auth,rows.single['company_id'] as String);
  try{
   await bridge.initialize();
   final merged=<String,Object?>{...rows.single,...values};
   late int count;
   Future<void> write(Transaction tx)async{
    // Refuse to use bytes selected from a stale inspection snapshot.
    final current=await tx.query(table,where:'id=?',whereArgs:[id],limit:1);
    if(current.length!=1||rows.single.entries.any((e)=>current.single[e.key]!=e.value)){
     throw StateError('Vistoria alterada durante a finalização.');
    }
    count=await originalWrite(tx);
    if(count!=1)throw StateError('Finalização não confirmada.');
   }
   final bytes=neonOriginalSignatureQa?await readOriginalInspectionSignatures(merged):null;
   if(bytes!=null&&bytes.isNotEmpty){
    final signatures=NeonOriginalInspectionSignatures(companyId:bridge.mapping.centralCompanyId,recordId:id,selected:bytes);
    await bridge.saveSignedInspection(id:id,signatures:signatures,write:write);
   }else{
    // A populated signature must not be silently omitted during finalization.
    if(const ['technician','responsible'].any((role){
      final value=merged[role+'_signature_path'];return value is String&&value.trim().isNotEmpty;
    }))throw StateError('Assinaturas ainda não habilitadas para esta homologação.');
    await bridge.save(table:'inspections',id:id,write:write);
   }
   return count;
  }finally{bridge.close();}
 }

 // The existing answer, finding and action writers keep their SQL and IDs.
 // A child can only be queued under a reviewed inspection of the same company.
 static Future<int> insertChild(Database db,String table,Map<String,Object?> row,
  Future<int> Function(DatabaseExecutor executor,Map<String,Object?> values) originalWrite)async{
  _requireQaSave();
  if(!neonOriginalQa)return originalWrite(db,row);
  final id=row['id'],parentId=row['inspection_id'],auth=NeonOriginalSession.auth;
  if(!const ['answers','non_conformities','action_plans'].contains(table)||
     id is! String||id.trim().isEmpty||parentId is! String||auth==null){
   throw StateError('Registro da vistoria fora do escopo de homologação.');
  }
  final parents=await db.query('inspections',where:'id=?',whereArgs:[parentId],limit:1);
  if(parents.length!=1||parents.single['company_id'] is! String)throw StateError('Vistoria não autorizada.');
  final company=parents.single['company_id'] as String;
  final bridge=await _attach(db,auth,company);
  try{
   await bridge.initialize();
   late int count;
   await bridge.save(table:table,id:id,write:(tx)async{
    final current=await tx.query('inspections',where:'id=?',whereArgs:[parentId],limit:1);
    if(current.length!=1||current.single['company_id']!=company)throw StateError('Vistoria alterada.');
    final existing=await tx.query(table,where:'id=?',whereArgs:[id],limit:1);
    if(existing.isNotEmpty&&existing.single['inspection_id']!=parentId)throw StateError('Vínculo da vistoria alterado.');
    // Do not enqueue a child of an historical parent not enrolled in Neon.
    final args=[bridge.outbox.scope,'inspections',parentId];
    const where='scope=? AND table_name=? AND record_id=?';
    final known=await tx.query('neon_known_v1',where:where,whereArgs:args,limit:1);
    final pending=await tx.query('neon_pending_v1',where:where,whereArgs:args,limit:1);
    if(known.isEmpty&&pending.isEmpty)throw StateError('Vistoria ainda não migrada.');
    if(pending.isNotEmpty&&pending.single['conflict_json']!=null)throw StateError('Vistoria com conflito de sincronização.');
    count=await originalWrite(tx,row);
    final saved=await tx.query(table,where:'id=?',whereArgs:[id],limit:1);
    if(saved.length!=1||saved.single['inspection_id']!=parentId)throw StateError('Registro da vistoria não confirmado.');
   });
   return count;
  }finally{bridge.close();}
 }

 static Future<int> insert(Database db,Map<String,Object?> row,
    Future<int> Function(DatabaseExecutor executor,Map<String,Object?> values) originalWrite,
    {NeonOriginalInspectionSignatures? signatures})async{
  _requireQaSave();
  if(!neonOriginalQa)return originalWrite(db,row);
  final auth=NeonOriginalSession.auth,id=row['id'],company=row['company_id'];
  if(auth==null||id is! String||company is! String)throw StateError('Vistoria sem empresa autorizada.');
  final bridge=await _attach(db,auth,company);
  try{
   await bridge.initialize();
   late int result;
   Future<void> write(Transaction tx)async{
    // Keep the original SQL expression and options.
    result=await originalWrite(tx,row);
   }
   var selected=signatures;
   if(selected==null&&neonOriginalSignatureQa){
    final bytes=await readOriginalInspectionSignatures(row);
    if(bytes.isNotEmpty){
     selected=NeonOriginalInspectionSignatures(companyId:bridge.mapping.centralCompanyId,recordId:id,selected:bytes);
    }
   }
   if(selected!=null){
    await bridge.saveSignedInspection(id:id,signatures:selected,write:write);
   }else{
    await bridge.save(table:'inspections',id:id,write:write);
   }
   return result;
  }finally{bridge.close();}
 }
}
