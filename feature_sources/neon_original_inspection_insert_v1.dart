// Actual original database insert seam. Explicit opt-in for a disposable
// copy of the original user database only; no new UI, no historical scan.
import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';
import 'neon_original_session_v1.dart';
import 'neon_original_company_map_v1.dart';
import 'neon_original_save_bridge_v1.dart';
import 'neon_sync_outbox_v1.dart';

const neonOriginalSaveQa=bool.fromEnvironment('SST_NEON_ORIGINAL_SAVE_QA',defaultValue:false);
const _qaDb=String.fromEnvironment('SST_NEON_ORIGINAL_SAVE_DB_NAME');
const _platform=String.fromEnvironment('SST_NEON_ORIGINAL_SAVE_PLATFORM');
class NeonOriginalInspectionInsert {
 static Future<int> insert(Database db,Map<String,Object?> row,
    Future<int> Function(DatabaseExecutor executor,Map<String,Object?> values) originalWrite)async{
  if(!neonOriginalQa||!neonOriginalSaveQa)return originalWrite(db,row);
  final name=db.path.replaceAll('\\','/').split('/').last;
  if(_qaDb.isEmpty||_qaDb!=name||!_qaDb.startsWith('sst-neon-qa-')||
     !const ['android','windows','web'].contains(_platform)){
   throw StateError('Banco descartável de homologação não autorizado.');
  }
  final auth=NeonOriginalSession.auth,profile=auth?.profile;
  final id=row['id'],company=row['company_id'];
  if(auth==null||profile==null||profile.legacyUserId==null||id is! String||company is! String){
   throw StateError('Vistoria sem empresa autorizada.');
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
  final bridge=NeonOriginalSaveBridge(mapping:map,outbox:outbox,authorized:authorized,isolatedQaCopy:true);
  try{
   await bridge.initialize();
   late int result;
   await bridge.save(table:'inspections',id:id,write:(tx)async{
    // The original INSERT expression and options are executed unchanged,
    // on the same transaction as the Neon outbox.
    result=await originalWrite(tx,row);
   });
   return result;
  }finally{bridge.close();}
 }
}
