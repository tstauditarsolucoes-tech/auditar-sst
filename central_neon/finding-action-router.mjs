const route=/^\/api\/v1\/companies\/([^/]+)\/findings\/([^/]+)\/action$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function read(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>12000){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 return p&&typeof p==='object'&&!Array.isArray(p)?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
export function createFindingActionRouter({verify,transaction}){
 return async req=>{
  const m=route.exec(new URL(req.url).pathname);if(!m)return null;
  const [,c,f]=m;if(!uuid.test(c)||!uuid.test(f))return fail(400,'invalid_scope');
  if(!['GET','PUT'].includes(req.method))return fail(405,'method_not_allowed');
  if(req.method==='GET'&&req.body!==null)return fail(400,'unexpected_body');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const save=req.method==='PUT',p=save?await read(req):null;
  if(save&&(!p||Object.keys(p).some(k=>!['operationId','baseRevision','responsible','action','dueDate','reason','confirmed'].includes(k))||!uuid.test(p.operationId??'')||!Number.isSafeInteger(p.baseRevision)||p.baseRevision<1||p.confirmed!==true||typeof p.dueDate!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(p.dueDate)||[['responsible',1,120],['action',1,2000],['reason',5,500]].some(([k,min,max])=>typeof p[k]!=='string'||p[k].trim().length<min||p[k].length>max)))return fail(400,'invalid_action');
  try{
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.finding_action_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[c,f,save?'save':'read',p===null?null:JSON.stringify(p)])).rows[0]?.result);
   if(r?.ok!==true||r.companyId!==c||r.findingId!==f||!Number.isSafeInteger(r.revision)||r.revision<1||!Array.isArray(r.history)||r.history.length>30||typeof r.canEdit!=='boolean')return fail(503,'action_unavailable');
   return json(200,r);
  }catch(e){const s=e?.code==='42501'?403:e?.code==='P0002'?404:['23505','23514'].includes(e?.code)?409:['22023','22007','22008','22P02'].includes(e?.code)?400:503;return fail(s,s===403?'forbidden':s===404?'not_found':s===409?'action_conflict':s===400?'invalid_action':'action_unavailable');}
 };
}
