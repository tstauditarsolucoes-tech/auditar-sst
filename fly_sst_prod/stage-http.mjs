// Public adapter for strictly scoped identity + sync + gated media release stage.
// No cookie auth, no CORS wildcard, no forwarding raw proxy headers or secrets.
import {createHash} from 'node:crypto';
import {clientMediaIsBinary} from './client-panel-media-runtime.mjs';
import {adminJsonPut,adminEvidenceBinary} from './admin-panel-runtime.mjs';
import {isIP} from 'node:net';
import {ORIGIN} from './config.mjs';
import {isOriginalMediaPath} from './production-media-runtime.mjs';
import {stageRouteMethod,stageBodyLimit} from './identity-runtime.mjs';
import {CIPA_STAFF_PREFIX,CIPA_STAFF_MAX_BODY,cipaStaffRouteMethod} from './cipa-staff-runtime.mjs';
import {TECHNICAL_DOCUMENTS_PREFIX,technicalDocumentsRouteMethod,technicalDocumentsBodyLimit} from './technical-documents-runtime.mjs';
import {TECHNICIAN_LEGACY_PREFIX,technicianLegacyRouteMethod,technicianLegacyBodyLimit,technicianLegacyErrorBody} from './technician-legacy-runtime.mjs';
import {originalAiPath,ORIGINAL_AI_MAX_BODY} from './original-ai-runtime.mjs';
import {cipaMemberPath,cipaMemberRouteMethod,cipaMemberBodyLimit,cipaMemberBinary} from './cipa-member-runtime.mjs';
const allowedHeaders=new Set(['accept','authorization','content-type','content-length','content-encoding','origin','host','fly-client-ip','x-content-sha256']);
const maxPath=4096;
const host=new URL(ORIGIN).host;
function target(raw){
 if(typeof raw!=='string'||raw.length>maxPath||!raw.startsWith('/api/v1/')||/[\\\x00-\x20\x7f#]/.test(raw))return null;
 const path=raw.split('?')[0];
 if(/%(?:2f|5c|2e|00|25)/i.test(path)||path.split('/').some(x=>x==='.'||x==='..'))return null;
 try{const u=new URL(raw,ORIGIN);return u.origin===ORIGIN?u:null;}catch{return null;}
}
function headers(req){
 const result=new Map();
 for(let i=0;i<req.rawHeaders.length;i+=2){
  const key=req.rawHeaders[i].toLowerCase();
  if(!allowedHeaders.has(key))continue;
  if(result.has(key))throw Error('duplicate_header');
  result.set(key,req.rawHeaders[i+1]);
 }
 return result;
}
export function createStageHttpHandler(handle,clientIps,{allowMedia=false,allowClientPanel=false,allowClientMedia=false,allowAdmin=false,allowFirstAccess=false,allowPublication=false,allowPublicationMedia=false,allowCipaStaff=false,allowTechnicalDocuments=false,allowCipaMember=false,allowTechnicianLegacy=false,allowOriginalAi=false}={}){
 if(typeof handle!=='function'||typeof clientIps?.set!=='function')throw TypeError('invalid_stage');
 let active=0;
 return async(req,res)=>{
  const fail=(status,error)=>{
   res.setHeader('Cache-Control','private, no-store');res.setHeader('Content-Type','application/json; charset=utf-8');
   res.setHeader('Connection','close');res.statusCode=status;res.end(JSON.stringify(technicianLegacyErrorBody(target(req.url)?.pathname,error)));
  };
  if(active>=2)return fail(503,'busy');
  const u=target(req.url);if(!u)return fail(404,'not_found');
  // QA only: CIPA management by the technician, with its own route table.
  const cipaPath=allowCipaStaff===true&&u.pathname.startsWith(CIPA_STAFF_PREFIX);
  // QA only: the technician's own documents between devices, JSON only.
  const documentsPath=allowTechnicalDocuments===true&&u.pathname.startsWith(TECHNICAL_DOCUMENTS_PREFIX);
  // QA only: the Minha CIPA member's own area (dashboard and member routes).
  const memberPath=allowCipaMember===true&&cipaMemberPath(u.pathname);
  // QA only: the technician app's old actions, POST JSON per allowed action.
  const legacyPath=allowTechnicianLegacy===true&&u.pathname.startsWith(TECHNICIAN_LEGACY_PREFIX);
  // QA only: the app's AI analyses, POST JSON (photos inside) up to the router's limit.
  const aiPath=allowOriginalAi===true&&originalAiPath(u.pathname);
  const method=aiPath?'POST':legacyPath?technicianLegacyRouteMethod(u.pathname,req.method):memberPath?cipaMemberRouteMethod(u.pathname,req.method):documentsPath?technicalDocumentsRouteMethod(u.pathname,req.method):cipaPath?cipaStaffRouteMethod(u.pathname,req.method):stageRouteMethod(u.pathname,true,allowMedia===true,req.method,allowClientPanel===true,allowClientMedia===true,allowAdmin===true,allowFirstAccess===true,allowPublication===true,allowPublicationMedia===true&&allowMedia===true&&allowClientMedia===true&&allowClientPanel===true);
  if(!method)return fail(503,'operational_api_disabled');
  if(req.method!==method)return fail(405,'method_not_allowed');
  let source;try{source=headers(req);}catch{return fail(400,'invalid_headers');}
  if(source.get('host')!==host)return fail(403,'forbidden');
  if(source.has('origin')&&source.get('origin')!==ORIGIN)return fail(403,'forbidden');
  // Fly's HTTP service supplies this client-IP header. Reject missing or
  // malformed values and never use user-controlled X-Forwarded-For.
  const ip=source.get('fly-client-ip');if(!ip||!isIP(ip))return fail(403,'forbidden');
  const encoding=source.get('content-encoding');if(encoding&&encoding!=='identity')return fail(415,'encoding_unsupported');
  const limit=aiPath?ORIGINAL_AI_MAX_BODY:legacyPath?technicianLegacyBodyLimit(u.pathname):memberPath?cipaMemberBodyLimit(u.pathname):documentsPath?technicalDocumentsBodyLimit(u.pathname):cipaPath?CIPA_STAFF_MAX_BODY:stageBodyLimit(u.pathname),length=source.get('content-length');
  if(length!==undefined&&(!/^\d+$/.test(length)||Number(length)>limit))return fail(413,'payload_too_large');
  if(method==='GET'&&(req.headers['transfer-encoding']!==undefined||length!==undefined&&Number(length)!==0))return fail(400,'invalid_request');
  const jsonPut=method==='PUT'&&(cipaPath||memberPath||allowAdmin&&adminJsonPut(u.pathname));
  if(method==='PUT'&&!jsonPut&&(!/^[0-9a-f]{64}$/.test(source.get('x-content-sha256')??'')||!['application/pdf','image/jpeg','image/png','image/webp'].includes(source.get('content-type'))))return fail(400,'invalid_media');
  if((method==='POST'||jsonPut)&&source.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'invalid_content_type');
  active++;
  try{
   let body;
   if(method==='POST'||method==='PUT'){
    const chunks=[];let size=0;
    for await(const chunk of req){
     size+=chunk.length;if(size>limit)return fail(413,'payload_too_large');
     chunks.push(Buffer.from(chunk));
    }
    if(!size||length!==undefined&&Number(length)!==size)return fail(400,'invalid_request');
    body=Buffer.concat(chunks,size);
   }
   const h=new Headers();
   for(const key of ['accept','authorization','content-type','origin','x-content-sha256'])if(source.has(key))h.set(key,source.get(key));
   if(body)h.set('content-length',String(body.length));
   const request=new Request(u,{method,headers:h,...(body?{body}:{})});
   clientIps.set(request,ip);
   const result=await handle(request);
   if(!(result instanceof Response))return fail(503,'central_unavailable');
   const bytes=Buffer.from(await result.arrayBuffer());
   const type=result.headers.get('content-type');
   if(allowMedia&&isOriginalMediaPath(u.pathname)&&method==='GET'&&result.status===200&&['image/jpeg','image/png','image/webp','application/pdf'].includes(type)){
    const digest=result.headers.get('x-content-sha256'),size=result.headers.get('content-length'),disposition=result.headers.get('content-disposition');
    if(!/^[0-9a-f]{64}$/.test(digest??'')||size!==String(bytes.length)||bytes.length<1||bytes.length>3145728||!/^attachment; filename="auditar-media\.(jpg|png|webp|pdf)"$/.test(disposition??''))return fail(503,'media_unavailable');
    res.setHeader('Content-Type',type);res.setHeader('Content-Length',size);
    res.setHeader('X-Content-SHA256',digest);res.setHeader('Content-Disposition',disposition);
   }else if(allowClientMedia&&(clientMediaIsBinary(u.pathname)||allowAdmin&&adminEvidenceBinary(u.pathname))&&method==='GET'&&result.status===200){
    const digest=result.headers.get('x-content-sha256'),size=result.headers.get('content-length'),disposition=result.headers.get('content-disposition');
    if(!['application/octet-stream','image/jpeg','image/png','image/webp','application/pdf'].includes(type)||!/[a-f0-9]{64}/.test(digest??'')||createHash('sha256').update(bytes).digest('hex')!==digest||size!==String(bytes.length)||bytes.length<1||bytes.length>3145728||!/^attachment; filename="(?:auditar-evidencia\.(jpg|png|webp|pdf)|evidencia-adequacao\.jpg|evidencia-relatorio\.jpg)"$/.test(disposition??''))return fail(503,'media_unavailable');
    res.setHeader('Content-Type',type);res.setHeader('Content-Length',size);
    res.setHeader('X-Content-SHA256',digest);res.setHeader('Content-Disposition',disposition);
   }else if(memberPath&&cipaMemberBinary(u.pathname)&&method==='GET'&&result.status===200){
    // The minutes PDF or one correction photo, checked before it leaves the stage.
    const photo=!u.pathname.endsWith('/pdf'),digest=result.headers.get('x-content-sha256'),size=result.headers.get('content-length'),disposition=result.headers.get('content-disposition');
    if(size!==String(bytes.length)||bytes.length<1||bytes.length>8388608)return fail(503,'central_unavailable');
    if(photo?!['image/jpeg','image/png'].includes(type)||!/^[a-f0-9]{64}$/.test(digest??'')||createHash('sha256').update(bytes).digest('hex')!==digest||bytes.length>1048576:
     type!=='application/pdf'||!/^attachment; filename="ata-cipa-[a-f0-9-]{36}\.pdf"$/.test(disposition??''))return fail(503,'central_unavailable');
    res.setHeader('Content-Type',type);res.setHeader('Content-Length',size);
    if(photo){res.setHeader('X-Content-SHA256',digest);res.setHeader('Content-Security-Policy',"default-src 'none'; sandbox");}
    else res.setHeader('Content-Disposition',disposition);
   }else{
    if(!type?.startsWith('application/json'))return fail(503,'central_unavailable');
    res.setHeader('Content-Type','application/json; charset=utf-8');
   }
   res.setHeader('Cache-Control','private, no-store');
   res.statusCode=result.status;res.end(bytes);
  }catch{if(!res.headersSent)fail(503,'central_unavailable');else res.destroy();}
  finally{active--;}
 };
}
