// Original report_email_send transport. Disabled unless the host supplies
// an explicit authorization/privacy policy, durable budget and real sender.
import {createHash} from 'node:crypto';
import {createOriginalReportEmail} from './original-report-email-v1.mjs';
import {createOriginalReportEmailLedger} from './original-report-email-ledger-v1.mjs';
const route=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/reports\/email$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,body)=>Response.json(body,{status,headers});
const fail=(status,code,message)=>json(status,{ok:false,code,message});
const max=10010000;
async function read(req){
 if(!req.body||req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const len=req.headers.get('content-length');
 if(len!==null&&(!/^\d{1,9}$/.test(len)||Number(len)>max))return null;
 const reader=req.body.getReader(),chunks=[];let size=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>max){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  if(len!==null&&Number(len)!==size)return null;
  const b=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
  const allowed=['companyId','companyName','inspectionId','requestId','to','cc','fileName','pdfBase64'];
  return b&&typeof b==='object'&&!Array.isArray(b)&&Object.entries(b).every(([k,v])=>allowed.includes(k)&&typeof v==='string')?b:null;
 }catch{return null;}finally{reader.releaseLock();}
}
export function createOriginalReportEmailRouter({enabled=false,origin,verify,transaction,approvePayload,allowRequest,send}={}){
 const ready=enabled===true&&typeof origin==='string'&&origin.startsWith('https://')&&[verify,transaction,approvePayload,allowRequest,send].every(f=>typeof f==='function');
 return async req=>{
  const u=new URL(req.url),m=route.exec(u.pathname);
  if(!m)return null;
  if(!ready)return fail(503,'EMAIL_NOT_CONFIGURED','Envio de e-mail ainda indisponível.');
  if(u.origin!==origin||(req.headers.has('origin')&&req.headers.get('origin')!==origin))return fail(403,'ACCESS_DENIED','Origem não autorizada.');
  if(u.search||req.method!=='POST')return fail(405,'INVALID_REQUEST','Solicitação inválida.');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'AUTH_REQUIRED','Entre novamente no sistema.');
  let subject;try{subject=await verify(token);}catch{return fail(401,'AUTH_REQUIRED','Sessão inválida.');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'AUTH_REQUIRED','Sessão inválida.');
  try{
   const profile=await transaction(subject,async q=>(await q('SELECT auditar_sst.device_session() AS result',[])).rows[0]?.result);
   const company=Array.isArray(profile?.companies)?profile.companies.find(c=>c.id===m[1]&&['technician','auditar_admin'].includes(c.role)):null;
   if(profile?.ok!==true||profile.account!==subject||!['admin','tecnico'].includes(profile.role)||!company)return fail(403,'ACCESS_DENIED','Empresa não autorizada.');
   const b=await read(req);
   if(!b||typeof b.companyId!=='string'||!(b.companyId===company.id||(typeof company.legacyId==='string'&&b.companyId===company.legacyId)))return fail(400,'INVALID_REQUEST','Dados inválidos.');
   const payload={...b,companyId:company.id};
   if(await approvePayload({subject,company:company.id,payload})!==true)return fail(403,'EMAIL_PRIVACY_REVIEW_REQUIRED','Envio não autorizado.');
   if(await allowRequest({subject,company:company.id})!==true)return fail(429,'EMAIL_RATE_LIMIT','Limite de envios atingido.');
   const ledger=createOriginalReportEmailLedger({subject,transaction});
   const service=createOriginalReportEmail({enabled:true,...ledger,authorize:async()=>({ok:true,companyId:company.id,companyName:company.name}),
    send:async message=>{
     // Provider idempotency must be scoped like the database reservation.
     const key=createHash('sha256').update(JSON.stringify([subject,company.id,message.idempotencyKey])).digest('hex');
     return send({...message,idempotencyKey:key});
    }});
   const result=await service({id:subject,role:profile.role},payload);
   if(result.ok)return json(200,result);
   const messages={ACCESS_DENIED:'Empresa não autorizada.',INVALID_REQUEST_ID:'Identificador do envio inválido.',INVALID_RECIPIENT:'Confira os e-mails da empresa.',INVALID_FILENAME:'Nome do PDF inválido.',INVALID_PDF:'PDF inválido ou acima do limite.',SEND_ALREADY_REGISTERED:'Confira o histórico antes de repetir o envio.',EMAIL_LOG_FAILED:'Não foi possível registrar o envio.',EMAIL_SEND_UNCONFIRMED:'Envio não confirmado; confira o histórico antes de repetir.'};
   return fail(result.code==='ACCESS_DENIED'?403:result.code==='SEND_ALREADY_REGISTERED'?409:result.code?.startsWith('INVALID_')?400:503,result.code,messages[result.code]??'Envio indisponível.');
  }catch(e){return fail(e?.code==='42501'?403:503,e?.code==='42501'?'ACCESS_DENIED':'EMAIL_TEMPORARILY_UNAVAILABLE','Envio indisponível.');}
 };
}
