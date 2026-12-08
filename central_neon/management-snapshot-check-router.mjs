// Opt-in homologation only. Validates a prepared, privacy-filtered snapshot.
// Draft storage separately opt-in, no public rendering or publication.
import {createHash} from 'node:crypto';
import {inspectManagementPayload,serializeManagementData} from './management-original-template.mjs';
const route=/^\/api\/v1\/companies\/([0-9a-f-]+)\/management-snapshot\/(check|draft)$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
const object=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
async function readBody(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||
  (req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>2097152){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 }catch{return null;}finally{reader.releaseLock();}
}
export function createManagementSnapshotCheckRouter({verify,transaction,enabled=false,draftEnabled=false}){
 return async req=>{
  const m=route.exec(new URL(req.url).pathname);if(!m)return null;
  const draft=m[2]==='draft';
  if(draft?draftEnabled!==true:enabled!==true)return fail(503,'management_check_disabled');
  const company=m[1];if(!uuid.test(company))return fail(400,'invalid_company');
  if(draft?!['GET','PUT'].includes(req.method):req.method!=='POST')return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  try{
   // Require device profile and explicit active staff membership, even for ADM.
   const allowed=await transaction(subject,async q=>{
    const p=(await q('SELECT auditar_sst.device_session() AS result',[])).rows[0]?.result;
    return p?.ok===true&&p.account===subject&&['admin','tecnico'].includes(p.role)&&
     Array.isArray(p.companies)&&p.companies.some(c=>c.id===company&&['technician','auditar_admin'].includes(c.role));
   });
   if(!allowed)return fail(403,'forbidden');
   const draftCall=async(mode,base,raw)=>transaction(subject,async q=>(await q('SELECT auditar_sst.management_snapshot_draft_v1($1::uuid,$2,$3::bigint,$4) AS result',[company,mode,base,raw])).rows[0]?.result);
   const validResult=r=>r?.companyId===company&&r.published===false&&Number.isSafeInteger(r.revision)&&r.revision>=0;
   if(draft&&req.method==='GET'){
    const r=await draftCall('metadata',null,null);
    if(!validResult(r)||r.ok!==true||(r.revision>0&&!/^[a-f0-9]{64}$/.test(r.sha256)))return fail(503,'invalid_response');
    return json(200,{ok:true,companyId:company,revision:r.revision,sha256:r.sha256??null,updatedAt:r.updatedAt??null,published:false});
   }
   const b=await readBody(req);
   if(!object(b)||Object.keys(b).some(k=>!(draft?['snapshot','confirmed','reviewedForPrivacy','baseRevision']:['snapshot','confirmed','reviewedForPrivacy']).includes(k))||
    b.confirmed!==true||b.reviewedForPrivacy!==true||!object(b.snapshot))return fail(400,'invalid_snapshot');
   if(draft&&(!Number.isSafeInteger(b.baseRevision)||b.baseRevision<0||b.baseRevision>=Number.MAX_SAFE_INTEGER))return fail(400,'invalid_revision');
   // Require canonical company ID. No automatic legacy ID conversion or remapping.
   const check=inspectManagementPayload(company,b.snapshot);
   if(!check.ok)return json(422,{ok:false,error:'management_contract_incomplete',missing:check.missing,invalid:check.invalid});
   if(!Object.hasOwn(b.snapshot,'trainingAlerts')||!Array.isArray(b.snapshot.trainingAlerts)||b.snapshot.trainingAlerts.some(x=>!object(x)))return fail(422,'management_contract_incomplete');
   const bytes=Buffer.from(serializeManagementData(b.snapshot),'utf8');
   if(bytes.length>2097152)return fail(413,'snapshot_too_large');
   const sha256=createHash('sha256').update(bytes).digest('hex');
   if(draft){
    const r=await draftCall('save',b.baseRevision,bytes.toString('utf8'));
    if(!validResult(r))return fail(503,'invalid_response');
    if(r.ok===false&&r.code==='DRAFT_CONFLICT')return json(409,{ok:false,error:'draft_conflict',companyId:company,revision:r.revision,published:false});
    if(r.ok!==true||r.revision<1||r.sha256!==sha256)return fail(503,'invalid_response');
    return json(200,{ok:true,companyId:company,revision:r.revision,sha256,size:bytes.length,validation:'minimum_contract_only',stored:true,published:false});
   }
   return json(200,{ok:true,companyId:company,sha256,size:bytes.length,validation:'minimum_contract_only',stored:false,published:false});
  }catch(e){return fail(e?.code==='42501'?403:['22023','22P02'].includes(e?.code)?400:503,e?.code==='42501'?'forbidden':['22023','22P02'].includes(e?.code)?'invalid_snapshot':'central_unavailable');}
 };
}
