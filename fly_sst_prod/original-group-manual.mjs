// Manual visits, reports and corrective evidence in the original group panel.
// The existing QA-only full panel injects the private bucket binding. Database
// functions authorize every operation, reserve quota and store manifests only.
import {createHash} from 'node:crypto';
export const manualGroupMethods=Object.freeze(['agSaveVisit','agSaveAction','agUploadFile','agPublishVisit','agVerifyEvidence','agGetFile']);
export const GROUP_MANUAL_BODY_LIMIT=2850000;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const sha=/^[0-9a-f]{64}$/;
const isId=v=>typeof v==='string'&&uuid.test(v);
const object=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
const exact=(p,keys)=>object(p)&&Object.keys(p).length===keys.length&&keys.every(k=>Object.hasOwn(p,k));
const hash=b=>createHash('sha256').update(b).digest('hex');
const SQL='SELECT auditar_sst.original_group_manual_v1($1,$2::jsonb) AS result';
const hasBinding=b=>typeof b?.get==='function'&&typeof b?.put==='function';
const maxBytes=kind=>kind==='report'?2097152:500000;
const mimeFor=kind=>kind==='report'?'application/pdf':'image/jpeg';
const extFor=kind=>kind==='report'?'.pdf':'.jpg';
function validBytes(bytes,kind){
 if(!Buffer.isBuffer(bytes)||bytes.length<16||bytes.length>maxBytes(kind))return false;
 if(kind==='report')return bytes.subarray(0,5).toString()==='%PDF-'&&bytes.subarray(Math.max(0,bytes.length-2048)).includes(Buffer.from('%%EOF'));
 return bytes[0]===255&&bytes[1]===216&&bytes[2]===255&&bytes.at(-2)===255&&bytes.at(-1)===217;
}
async function db(transaction,subject,mode,payload,read=false){
 return transaction(subject,async q=>{
  if(read)await q('SET TRANSACTION READ ONLY',[]);
  const profile=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
  if(profile?.ok!==true||profile.role!=='admin'||profile.globalAdmin!==true)throw Object.assign(Error('forbidden'),{code:'42501'});
  return (await q(SQL,[mode,JSON.stringify(payload)])).rows[0]?.result;
 });
}
// Before the QA migration exists the existing group directory still loads,
// but the manual actions are visibly unavailable. All other errors fail closed.
export async function readGroupManualCatalog({transaction,subject,binding}){
 if(!hasBinding(binding))return {manualAvailable:false,visits:[],actions:[]};
 try{
  const r=await db(transaction,subject,'list',{},true);
  if(r?.ok!==true||!Array.isArray(r.visits)||!Array.isArray(r.actions)||r.visits.length+r.actions.length>500)
   throw Error('invalid manual catalog');
  return {manualAvailable:true,visits:r.visits,actions:r.actions};
 }catch(e){
  if(e?.code==='42883')return {manualAvailable:false,visits:[],actions:[]};
  throw e;
 }
}
export function createGroupManualActions({transaction,binding,fail,mapError}){
 const need=(ok)=>{if(!ok)throw fail(400,'Confira os dados ou o arquivo.');};
 const unavailable=()=>fail(503,'Arquivos manuais indisponíveis neste ambiente.');
 const integrity=()=>fail(503,'Não foi possível verificar o arquivo privado. Tente novamente.');
 const call=async(subject,mode,payload,read=false)=>{
  try{return await db(transaction,subject,mode,payload,read);}
  catch(e){if(e?.code==='42883')throw unavailable();throw mapError(e);}
 };
 const manifest=(r,unitId,entityId,kind,verified=false)=>{
  if(r?.ok!==true||r.id!==entityId||r.unitId!==unitId||!isId(r.groupId)||!isId(r.mediaId)||r.kind!==kind
   ||r.mime!==mimeFor(kind)||typeof r.sha256!=='string'||!sha.test(r.sha256)||!Number.isSafeInteger(r.size)||r.size<16||r.size>maxBytes(kind)
   ||typeof r.filename!=='string'||r.filename.length<1||r.filename.length>160||/[\x00-\x1f\x7f/\\]/.test(r.filename)
   ||typeof r.verified!=='boolean'||verified&&!r.verified
   ||r.objectKey!=='groups/'+r.groupId+'/units/'+unitId+'/manual/'+entityId+'/'+kind+'/'+r.sha256+extFor(kind))
   throw integrity();
  return r;
 };
 const readBytes=async(m)=>{
  let obj,bytes;
  try{
   obj=await binding.get(m.objectKey);
   if(!obj||obj.key!==m.objectKey||obj.size!==m.size||obj.httpMetadata?.contentType!==m.mime||typeof obj.arrayBuffer!=='function')throw integrity();
   bytes=Buffer.from(await obj.arrayBuffer());
  }catch{throw integrity();}
  if(bytes.length!==m.size||hash(bytes)!==m.sha256||!validBytes(bytes,m.kind))throw integrity();
  return bytes;
 };
 const verifySame=(a,b)=>{
  if(['id','unitId','groupId','mediaId','kind','filename','mime','sha256','size','objectKey'].some(k=>a[k]!==b[k]))throw integrity();
 };
 const record=(r,p)=>{
  if(r?.ok!==true||r.id!==p.id||r.unitId!==p.unitId)throw unavailable();
  return r;
 };
 return async({method,args,subject})=>{
  if(!hasBinding(binding))throw unavailable();
  const [a,b,c,d]=args;
  if(method==='agSaveVisit'||method==='agSaveAction'){
   const visit=method==='agSaveVisit',keys=visit?['id','unitId','date','type','technician','summary','publish']:['id','unitId','title','description','recommendation','normative','priority','responsible','due'];
   need(args.length===1&&exact(a,keys)&&isId(a.id)&&isId(a.unitId)&&keys.every(k=>typeof a[k]==='string'));
   const {publish,...p}=a;
   if(visit)need(['yes','no'].includes(publish)&&/^20\d{2}-\d{2}-\d{2}$/.test(p.date)&&p.type.trim().length>0&&p.type.length<=120&&p.technician.length<=150&&p.summary.length<=1500);
   else need(p.title.trim().length>0&&p.title.length<=200&&p.description.length<=1000&&p.recommendation.length<=1000&&p.normative.length<=160&&['baixa','media','alta'].includes(p.priority)&&p.responsible.length<=150&&(!p.due||/^20\d{2}-\d{2}-\d{2}$/.test(p.due)));
   const r=record(await call(subject,visit?'save_visit':'save_action',p),p);
   if(visit&&!['draft','published'].includes(r.status)||!visit&&!['em_aberto','aguardando_verificacao','concluida'].includes(r.status))throw unavailable();
   return {ok:true,id:r.id,unitId:r.unitId,status:r.status};
  }
  if(method==='agUploadFile'){
   const keys=['kind','entityId','unitId','fileName','mimeType','base64','reviewedForPrivacy'];
   need(args.length===1&&exact(a,keys)&&['report','evidence'].includes(a.kind)&&isId(a.unitId)&&isId(a.entityId)&&typeof a.fileName==='string'&&a.fileName.length>=1&&a.fileName.length<=160
    &&!/[\x00-\x1f\x7f/\\]/.test(a.fileName)&&a.mimeType===mimeFor(a.kind)&&typeof a.base64==='string'&&a.base64.length<=Math.ceil(maxBytes(a.kind)/3)*4
    &&a.base64.length%4===0&&/^[A-Za-z0-9+/]+={0,2}$/.test(a.base64)&&typeof a.reviewedForPrivacy==='boolean'&&(a.kind==='report'||a.reviewedForPrivacy===true));
   need(a.kind==='report'?/\.pdf$/i.test(a.fileName):/\.jpe?g$/i.test(a.fileName));
   const bytes=Buffer.from(a.base64,'base64');
   need(bytes.toString('base64')===a.base64&&validBytes(bytes,a.kind));
   const p={id:a.entityId,unitId:a.unitId,kind:a.kind,filename:a.fileName,mime:a.mimeType,sha256:hash(bytes),size:bytes.length};
   const m=manifest(await call(subject,'reserve',p),p.unitId,p.id,p.kind);
   if(m.sha256!==p.sha256||m.size!==p.size||m.filename!==p.filename)throw integrity();
   // Reservation counts toward quota, including interrupted writes. Never
   // overwrite an object, and only register verified bytes after reading back.
   if(!m.verified){
    let put;try{put=await binding.put(m.objectKey,bytes,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType:m.mime,cacheControl:'private, no-store'}});}catch{throw integrity();}
    if(put!==null&&(put?.key!==m.objectKey||put.size!==m.size))throw integrity();
   }
   await readBytes(m);
   const saved=manifest(await call(subject,'verify',{id:p.id,unitId:p.unitId,mediaId:m.mediaId,sha256:m.sha256}),p.unitId,p.id,p.kind,true);
   verifySame(m,saved);
   return {ok:true,id:p.id,unitId:p.unitId,mediaId:saved.mediaId,kind:saved.kind,verified:true};
  }
  if(method==='agGetFile'){
   need(args.length===3&&['report','evidence'].includes(a)&&isId(b)&&isId(c));
   const p={kind:a,unitId:b,id:c},m=manifest(await call(subject,'metadata',p,true),b,c,a,true);
   const bytes=await readBytes(m);
   // Re-check live authorization/current manifest after reading. No object
   // key or bytes are exposed when the unit is relinked or permission revoked.
   verifySame(m,manifest(await call(subject,'metadata',p,true),b,c,a,true));
   return {ok:true,fileName:m.filename,mimeType:m.mime,base64:bytes.toString('base64')};
  }
  if(method==='agPublishVisit'||method==='agVerifyEvidence'){
   const publish=method==='agPublishVisit';
   need(args.length===4&&isId(a)&&isId(b)&&isId(c)&&(publish?d===true:['approved','rejected'].includes(d)));
   const kind=publish?'report':'evidence',p={unitId:a,id:b};
   const m=manifest(await call(subject,publish?'publish_metadata':'metadata',publish?p:{...p,kind},true),a,b,kind,true);
   if(m.mediaId!==c)throw fail(409,'O arquivo mudou. Atualize a lista antes de continuar.');
   await readBytes(m);
   const r=record(await call(subject,publish?'publish':'review',{...p,mediaId:m.mediaId,sha256:m.sha256,...(publish?{}:{verdict:d})}),p);
   if(publish?r.status!=='published':r.evidenceStatus!==d)throw unavailable();
   return {ok:true,id:r.id,unitId:r.unitId,...(publish?{status:r.status}:{evidenceStatus:r.evidenceStatus})};
  }
  throw fail(404,'Função indisponível.');
 };
}
