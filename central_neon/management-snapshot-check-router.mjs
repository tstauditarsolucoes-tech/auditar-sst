// Opt-in homologation only. Validates a prepared, privacy-filtered snapshot.
// No storage, public rendering, publication or legacy sync-key authentication.
import {createHash} from 'node:crypto';
import {inspectManagementPayload,serializeManagementData} from './management-original-template.mjs';
const route=/^\/api\/v1\/companies\/([0-9a-f-]+)\/management-snapshot\/check$/;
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
export function createManagementSnapshotCheckRouter({verify,transaction,enabled=false}){
 return async req=>{
  const m=route.exec(new URL(req.url).pathname);if(!m)return null;
  if(enabled!==true)return fail(503,'management_check_disabled');
  const company=m[1];if(!uuid.test(company))return fail(400,'invalid_company');
  if(req.method!=='POST')return fail(405,'method_not_allowed');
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
   const b=await readBody(req);
   if(!object(b)||Object.keys(b).some(k=>!['snapshot','confirmed','reviewedForPrivacy'].includes(k))||
    b.confirmed!==true||b.reviewedForPrivacy!==true||!object(b.snapshot))return fail(400,'invalid_snapshot');
   // Require canonical company ID. No automatic legacy ID conversion or remapping.
   const check=inspectManagementPayload(company,b.snapshot);
   if(!check.ok)return json(422,{ok:false,error:'management_contract_incomplete',missing:check.missing,invalid:check.invalid});
   if(!Object.hasOwn(b.snapshot,'trainingAlerts')||!Array.isArray(b.snapshot.trainingAlerts)||b.snapshot.trainingAlerts.some(x=>!object(x)))return fail(422,'management_contract_incomplete');
   const bytes=Buffer.from(serializeManagementData(b.snapshot),'utf8');
   if(bytes.length>2097152)return fail(413,'snapshot_too_large');
   return json(200,{ok:true,companyId:company,sha256:createHash('sha256').update(bytes).digest('hex'),size:bytes.length,validation:'minimum_contract_only',stored:false,published:false});
  }catch(e){return fail(e?.code==='42501'?403:503,e?.code==='42501'?'forbidden':'central_unavailable');}
 };
}
