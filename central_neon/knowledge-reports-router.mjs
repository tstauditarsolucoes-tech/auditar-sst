// Shared technical knowledge and management reports; existing SQL is authoritative.
// Global library writes require explicit administrator action. No automated delivery,
// medical alerts or changes to EPI.
import {createManagementPdf} from './management-pdf.mjs';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const report=/^\/api\/v1\/companies\/([^/]+)\/reports\/(weekly|monthly|settings)(\/pdf)?$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
function numberParam(u,key,def,min,max){
 const all=u.searchParams.getAll(key);
 if(!all.length)return def;
 if(all.length!==1||!/^\d{1,5}$/.test(all[0]))return null;
 const n=Number(all[0]);return n>=min&&n<=max?n:null;
}
async function readBody(req){
 const len=req.headers.get('content-length');
 if(len!==null&&(!/^\d+$/.test(len)||Number(len)>60000))return null;
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body)return null;
 if(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity')return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;
   if(n>60000){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  if(!n||(len!==null&&Number(len)!==n))return null;
  const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
  return p&&typeof p==='object'&&!Array.isArray(p)?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
const fields={id:190,ruleId:80,title:110,description:220,risk:350,possibleConsequence:350,recommendation:650,priority:15};
function validModel(x){
 if(!x||typeof x!=='object'||Array.isArray(x)||
  Object.keys(x).some(k=>k!=='baseVersion'&&!Object.hasOwn(fields,k))||
  !Number.isSafeInteger(x.baseVersion)||x.baseVersion<0||
  typeof x.id!=='string'||!/^auto-[A-Za-z0-9_-]{10,180}$/.test(x.id)||
  typeof x.ruleId!=='string'||!/^[a-z][a-z0-9-]{1,70}$/.test(x.ruleId)||
  !['Baixa','Média','Alta','Crítica'].includes(x.priority))return false;
 for(const [key,max] of Object.entries(fields)){
  const val=x[key];
  if(val===undefined&&key==='possibleConsequence')continue;
  if(typeof val!=='string'||val.length>max||/^[=+@-]|[\x00-\x1f\x7f]|@|\b(?:cpf|cnpj|\d{11}|\d{14})\b/i.test(val.trim()))return false;
  if(['title','description','risk','recommendation'].includes(key)&&!val.trim())return false;
 }
 return true;
}
export function createKnowledgeReportsRouter({verify,transaction}){
 if(typeof verify!=='function'||typeof transaction!=='function')throw new TypeError('knowledge reports configuration required');
 return async req=>{
  const u=new URL(req.url),library=u.pathname==='/api/v1/knowledge/models',m=report.exec(u.pathname),queue=u.pathname==='/api/v1/panels/admin/notification-status';
  if(!library&&!m&&!queue)return null;
  if(req.method!=='GET'&&!(library&&req.method==='POST'))return fail(405,'method_not_allowed');
  if(m&&!uuid.test(m[1]))return fail(400,'invalid_company');
  if(m?.[3]&&m[2]==='settings')return fail(404,'not_found');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const cursor=numberParam(u,'cursor',0,0,10000),limit=numberParam(u,'limit',80,1,80);
  if(library&&(cursor===null||limit===null))return fail(400,'invalid_pagination');
  const input=req.method==='POST'?await readBody(req):null;
  if(req.method==='POST'&&!input)return fail(400,'invalid_request');
  try{
   return await transaction(subject,async q=>{
    const p=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
    if(p?.ok!==true||!['admin','tecnico'].includes(p.role))return fail(403,'forbidden');
    if((!library||req.method==='POST')&&(p.role!=='admin'||p.globalAdmin!==true))return fail(403,'forbidden');
    let sql,args;
    if(library){
     let changes=[];
     if(req.method==='POST'){
      if(Object.keys(input).some(k=>k!=='changes')||!Array.isArray(input.changes)||input.changes.length<1||input.changes.length>20||
       !input.changes.every(validModel)||new Set(input.changes.map(x=>x.id)).size!==input.changes.length)return fail(400,'invalid_models');
      changes=input.changes;
     }
     sql='SELECT auditar_sst.knowledge_sync($1::jsonb) AS result';args=[JSON.stringify({cursor,limit,changes})];
    }else if(queue){
     sql='SELECT auditar_sst.notification_queue_status() AS result';args=[];
    }else if(m[2]==='settings'){
     sql='SELECT auditar_sst.periodic_settings($1::uuid,NULL::jsonb) AS result';args=[m[1]];
    }else{
     sql='SELECT auditar_sst.periodic_report_preview($1::uuid,$2) AS result';args=[m[1],m[2]];
    }
    const result=(await q(sql,args)).rows[0]?.result;
    if(result?.ok!==true)return fail(503,'module_unavailable');
    if(m?.[3]){
     if(result.companyId!==m[1]||result.kind!==m[2])return fail(503,'module_unavailable');
     const bytes=createManagementPdf(result);
     return new Response(bytes,{status:200,headers:{...headers,'Content-Type':'application/pdf','Content-Disposition':'attachment; filename="auditar-sst-'+m[2]+'-'+result.from+'.pdf"','Content-Length':String(bytes.length)}});
    }
    // Preserve server facts: conflicts, nextCursor, currentOpenIsSnapshot,
    // pdfGenerated and deliveryConfigured. No pretend successful delivery.
    return json(200,{ok:true,data:result});
   });
  }catch(e){
   if(e?.code==='42501')return fail(403,'forbidden');
   if(e?.code==='P0002')return fail(404,'not_found');
   if(['22023','22P02'].includes(e?.code))return fail(400,'invalid_request');
   if(e?.code==='23505')return fail(409,'operation_conflict');
   return fail(503,'module_unavailable');
  }
 };
}
