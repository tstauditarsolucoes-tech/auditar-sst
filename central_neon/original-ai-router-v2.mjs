// Transport boundary for the existing 16-mode SST AI, shared by Android, Windows and web.
// No credentials, provider calls, or database writes unless explicitly supplied by hosting.
const modes=new Set(['checklist_photo','safety_observation_photo','report_conclusion','report_review_chat','report_template_import','company_priorities','training_management','training_document_import','employee_pdf_import','medical_pdf_import','pgr_extract','pgr_question','checklist_builder','dds_suggestions','dds_generate','prevention_suggestions']);
const route=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/ai\/assistant$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,code,message)=>json(status,{ok:false,code,message});
const secretFields=/^(?:authToken|sessionToken|accessToken|syncKey|apiKey|password|authorization|token|credential|credentials)$/i;
async function read(req,max){
 if(!req.body||req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const len=req.headers.get('content-length');
 if(len!==null&&(!/^\d{1,9}$/.test(len)||Number(len)>max))return null;
 const reader=req.body.getReader(),chunks=[];let size=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>max){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  if(len!==null&&Number(len)!==size)return null;
  const b=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
  return b&&typeof b==='object'&&!Array.isArray(b)?b:null;
 }catch{return null;}finally{reader.releaseLock();}
}
function safeTree(value,depth=0){
 if(depth>20)return false;
 if(value===null||typeof value==='boolean'||typeof value==='number'||typeof value==='string')return true;
 if(Array.isArray(value))return value.length<=10000&&value.every(v=>safeTree(v,depth+1));
 return typeof value==='object'&&Object.keys(value).length<=300&&Object.entries(value).every(([k,v])=>!secretFields.test(k)&&!['__proto__','constructor','prototype'].includes(k)&&safeTree(v,depth+1));
}
export function createOriginalAiRouter({enabled=false,verify,transaction,allowRequest,approvePayload,runOriginal,origin,maxBody=18050000}={}){
 const ready=enabled===true&&[verify,transaction,allowRequest,approvePayload,runOriginal].every(x=>typeof x==='function')&&typeof origin==='string'&&origin.startsWith('https://')&&Number.isSafeInteger(maxBody)&&maxBody>0&&maxBody<=18050000;
 return async req=>{
  const u=new URL(req.url),m=route.exec(u.pathname);
  if(!m)return null;
  if(!ready)return fail(503,'AI_NOT_CONFIGURED','IA em homologação.');
  if(u.origin!==origin||(req.headers.has('origin')&&req.headers.get('origin')!==origin))return fail(403,'AI_FORBIDDEN','Origem não autorizada.');
  if(u.search||req.method!=='POST')return fail(405,'AI_INVALID_REQUEST','Solicitação inválida.');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'AI_AUTH_REQUIRED','Sessão inválida.');
  let subject;try{subject=await verify(token);}catch{return fail(401,'AI_AUTH_REQUIRED','Sessão inválida.');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'AI_AUTH_REQUIRED','Sessão inválida.');
  const company=m[1];
  try{
   const p=await transaction(subject,async q=>{
    await q('SET TRANSACTION READ ONLY',[]);
    return (await q('SELECT auditar_sst.device_session() AS result',[])).rows[0]?.result;
   });
   if(p?.ok!==true||p.account!==subject||!['admin','tecnico'].includes(p.role)||!Array.isArray(p.companies)||!p.companies.some(c=>c.id===company&&['technician','auditar_admin'].includes(c.role)))return fail(403,'AI_FORBIDDEN','Empresa não autorizada.');
   const body=await read(req,maxBody);
   if(!body||!modes.has(body.mode)||body.companyId!==company||!safeTree(body))return fail(400,'AI_INVALID_REQUEST','Dados inválidos.');
   // A server-owned privacy policy is mandatory; the client's confirmation alone is insufficient.
   if(await approvePayload({subject,company,mode:body.mode,payload:body})!==true)return fail(403,'AI_PRIVACY_REVIEW_REQUIRED','Análise ainda não autorizada.');
   // Must be backed by a shared, atomic server budget. No in-memory-only rate limiter.
   if(await allowRequest({subject,company,mode:body.mode})!==true)return fail(429,'AI_RATE_LIMIT','Limite de análises atingido.');
   // Contract and prompts remain in the original AI implementation.
   const result=await runOriginal({subject,company,payload:body});
   if(!result||typeof result!=='object'||typeof result.ok!=='boolean')return fail(503,'AI_INVALID_RESPONSE','Resposta da IA indisponível.');
   const encoded=JSON.stringify(result);if(Buffer.byteLength(encoded)>2000000)return fail(503,'AI_INVALID_RESPONSE','Resposta acima do limite.');
   return json(200,result);
  }catch(e){return fail(e?.code==='42501'?403:503,e?.code==='42501'?'AI_FORBIDDEN':'AI_TEMPORARILY_UNAVAILABLE','Análise indisponível; registro preservado.');}
 };
}
