// Private QA contract only. Never trust identity, scope or cursor mapping from HTTP.
// The repository must lock the global watermark and persist the plan atomically
// with the underlying company records, audit and retry receipt before replying.
const tables=new Set('companies company_units worksites sectors workers training_controls training_requirements pgr_documents company_roles checklist_templates checklist_items cipa_elections cipa_candidates cipa_voters inspections answers non_conformities action_plans sst_records evidence_photos completion_photos media_assets'.split(' '));
const shared=new Set(['checklist_templates','checklist_items']);
function requireValue(ok,code='invalid_request'){if(!ok)throw Error(code);}
function version(n){requireValue(Number.isSafeInteger(n)&&n>=0,'invalid_version');return n;}
function key(table,id){
 requireValue(tables.has(table)&&typeof id==='string'&&id.trim()===id&&id.length>0&&id.length<=200);
 return JSON.stringify([table,id]);
}
function wire(r){
 const {table,id,deleted,serverVersion,sourceDevice,sourcePlatform,updatedAt,payload,companyId,updatedByUser}=r;
 return {table,id,deleted,serverVersion,sourceDevice,sourcePlatform,updatedAt,payload:deleted?null:payload,companyId,updatedByUser};
}
// Only server-side enrollment can attest a clean installation. A zero cursor
// alone does not prove that the offline queue is empty. No automatic reset.
export function planLegacySync(request,actor,snapshot,now=new Date().toISOString()){
 const binding=actor?.verifiedInstallation;
 requireValue(typeof snapshot?.generation==='string'&&snapshot.generation.trim().length>=16&&
  binding?.generation===snapshot.generation&&binding.actorId===actor.id&&
  binding.deviceId===request.deviceId&&binding.cleanStartVerified===true,
  'clean_installation_required');
 return planBatch(request,actor,snapshot,now);
}
function planBatch(request,actor,snapshot,now=new Date().toISOString()){
 requireValue(actor?.id&&actor.companyIds instanceof Set,'authentication_required');
 const deviceId=request.deviceId?.trim();
 requireValue(deviceId&&deviceId.length<=200);
 let high=version(snapshot.version);
 const index=new Map(),seen=new Set();
 const rows=[...snapshot.rows].sort((a,b)=>a.serverVersion-b.serverVersion);
 const permitted=r=>r.companyId?actor.companyIds.has(r.companyId):shared.has(r.table)&&actor.readShared===true;
 for(const r of rows){
  const k=key(r.table,r.id),v=version(r.serverVersion);
  requireValue(v>0&&v<=high&&!seen.has(v)&&!index.has(k),'ambiguous_legacy_index');
  requireValue(typeof r.companyId==='string'&&(r.companyId||shared.has(r.table)),'unmapped_company');
  requireValue(!r.payload?.company_id||r.payload.company_id===r.companyId,'scope_mismatch');
  seen.add(v);index.set(k,r);
 }
 if(request.action==='device_sync_pull'){
  const since=version(request.sinceVersion??0),limit=version(request.limit??300);
  requireValue(limit>0&&limit<=500);
  requireValue(since<=high,'migration_watermark_behind_device');
  let nextVersion=since,hasMore=false;
  const changes=[];
  for(const r of rows){
   if(r.serverVersion<=since)continue;
   if(changes.length===limit){hasMore=true;break;}
   nextVersion=r.serverVersion;
   if(permitted(r))changes.push(wire(r));
  }
  if(changes.length<limit||nextVersion===since)nextVersion=high;
  return {writes:[],response:{ok:true,version:high,nextVersion,hasMore,changes}};
 }
 const {changes,platform}=request;
 requireValue(request.action==='device_sync_push'&&['android','windows'].includes(platform)&&Array.isArray(changes)&&changes.length<=250);
 requireValue(request.syncProtocol===2,'unsupported_sync_protocol');
 const writes=[],conflicts=[],acceptedChanges=[],batch=new Set();
 for(const x of changes){
  const {table,id,deleted=false}=x,k=key(table,id),old=index.get(k);
  requireValue(!batch.has(k),'duplicate_change');batch.add(k);
  const companyId=x.companyId||x.payload?.company_id||(deleted?old?.companyId:'');
  requireValue(typeof companyId==='string'&&(!old||old.companyId===companyId)&&(!x.payload?.company_id||x.payload.company_id===companyId),'scope_mismatch');
  requireValue(permitted({table,companyId})&&(companyId?actor.writeCompanyIds?.has(companyId):actor.writeShared===true),'forbidden');
  const localVersion=version(x.localVersion??0),baseServerVersion=version(x.baseServerVersion??0);
  const payload=deleted?null:x.payload;
  requireValue(typeof deleted==='boolean'&&(deleted||(payload&&typeof payload==='object'&&!Array.isArray(payload)&&JSON.stringify(payload).length<=45000)));
  requireValue(old||!baseServerVersion,'missing_baseline');
  if(old&&baseServerVersion!==old.serverVersion){
   conflicts.push({...wire(old),bootstrap:baseServerVersion===0&&localVersion<=1,localVersion,baseServerVersion});continue;
  }
  const serverVersion=version(++high);
  writes.push({table,id,deleted,serverVersion,sourceDevice:deviceId,sourcePlatform:platform,updatedAt:now,payload,companyId,updatedByUser:actor.id});
  acceptedChanges.push({table,id,localVersion,serverVersion});
 }
 return {writes,response:{ok:true,accepted:writes.length,processed:changes.length,version:high,acceptedChanges,conflicts,
  message:conflicts.length?'Alterações recebidas com conciliação de versões.':'Alterações recebidas.'}};
}
