// Private operational draft snapshots. Never authorize work or entry.
import {createHash} from 'node:crypto';
const route=/^\/api\/v1\/companies\/([^/]+)\/operational-drafts\/(apr|ar|pt|pet|incident)\/([^/]+)$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function body(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||
  (req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>420000){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 }catch{return null;}finally{reader.releaseLock();}
}
export function createOperationalDraftRouter({verify,transaction}){
 return async req=>{
  const m=route.exec(new URL(req.url).pathname);if(!m)return null;
  const [,company,kind,id]=m;
  if(!uuid.test(company)||!/^[A-Za-z0-9_-]{5,80}$/.test(id))return fail(400,'invalid_scope');
  if(!['GET','PUT'].includes(req.method))return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  let base=null,snapshot=null;
  if(req.method==='PUT'){
   const b=await body(req);
   if(!b||typeof b!=='object'||Array.isArray(b)||Object.keys(b).some(k=>!['baseVersion','snapshot'].includes(k))||!Number.isSafeInteger(b.baseVersion)||b.baseVersion<0||typeof b.snapshot!=='string'||Buffer.byteLength(b.snapshot)>200000)return fail(400,'invalid_draft');
   base=b.baseVersion;snapshot=b.snapshot;
   try{const d=JSON.parse(snapshot);if(d?.id!==id||d?.companyId!==company||d?.version!==1||(kind==='pet'?d.userId!==subject:d.kind!==kind))return fail(400,'invalid_scope');}catch{return fail(400,'invalid_draft');}
  }
  try{
   const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.operational_draft_v1($1::uuid,$2,$3,$4,$5::bigint,$6) AS result',[company,kind,id,req.method==='PUT'?'save':'read',base,snapshot])).rows[0]?.result);
   if(!result||result.kind!==kind||result.draftId!==id||result.status!=='draft'||result.authorizesWork!==false||!Number.isSafeInteger(result.revision)||result.revision<0)return fail(503,'invalid_response');
   if(result.revision>0&&(typeof result.snapshot!=='string'||Buffer.byteLength(result.snapshot)>200000||createHash('sha256').update(result.snapshot).digest('hex')!==result.fingerprint))return fail(503,'invalid_response');
   if(result.ok===false&&result.code==='DRAFT_CONFLICT')return json(409,result);
   return result.ok===true?json(200,result):fail(503,'central_unavailable');
  }catch(e){return fail(e?.code==='42501'?403:['22023','22P02'].includes(e?.code)?400:e?.code==='23514'?409:503,e?.code==='42501'?'forbidden':['22023','22P02'].includes(e?.code)?'invalid_draft':e?.code==='23514'?'pilot_limit':'central_unavailable');}
 };
}
