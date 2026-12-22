// Public adapter for strictly scoped identity + sync release stage.
// No cookie auth, no CORS wildcard, no forwarding raw proxy headers or secrets.
import {isIP} from 'node:net';
import {ORIGIN} from './config.mjs';
import {stageRouteMethod,stageBodyLimit} from './identity-runtime.mjs';
const allowedHeaders=new Set(['accept','authorization','content-type','content-length','content-encoding','origin','host','fly-client-ip']);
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
export function createStageHttpHandler(handle,clientIps){
 if(typeof handle!=='function'||typeof clientIps?.set!=='function')throw TypeError('invalid_stage');
 let active=0;
 return async(req,res)=>{
  const fail=(status,error)=>{
   res.setHeader('Cache-Control','private, no-store');res.setHeader('Content-Type','application/json; charset=utf-8');
   res.setHeader('Connection','close');res.statusCode=status;res.end(JSON.stringify({ok:false,error}));
  };
  if(active>=2)return fail(503,'busy');
  const u=target(req.url);if(!u)return fail(404,'not_found');
  const method=stageRouteMethod(u.pathname,true);
  if(!method)return fail(503,'operational_api_disabled');
  if(req.method!==method)return fail(405,'method_not_allowed');
  let source;try{source=headers(req);}catch{return fail(400,'invalid_headers');}
  if(source.get('host')!==host)return fail(403,'forbidden');
  if(source.has('origin')&&source.get('origin')!==ORIGIN)return fail(403,'forbidden');
  // Fly's HTTP service supplies this client-IP header. Reject missing or
  // malformed values and never use user-controlled X-Forwarded-For.
  const ip=source.get('fly-client-ip');if(!ip||!isIP(ip))return fail(403,'forbidden');
  const encoding=source.get('content-encoding');if(encoding&&encoding!=='identity')return fail(415,'encoding_unsupported');
  const limit=stageBodyLimit(u.pathname),length=source.get('content-length');
  if(length!==undefined&&(!/^\d+$/.test(length)||Number(length)>limit))return fail(413,'payload_too_large');
  if(method==='GET'&&(req.headers['transfer-encoding']!==undefined||length!==undefined&&Number(length)!==0))return fail(400,'invalid_request');
  if(method==='POST'&&source.get('content-type')?.split(';')[0].trim()!=='application/json')return fail(415,'invalid_content_type');
  active++;
  try{
   let body;
   if(method==='POST'){
    const chunks=[];let size=0;
    for await(const chunk of req){
     size+=chunk.length;if(size>limit)return fail(413,'payload_too_large');
     chunks.push(Buffer.from(chunk));
    }
    if(!size||length!==undefined&&Number(length)!==size)return fail(400,'invalid_request');
    body=Buffer.concat(chunks,size);
   }
   const h=new Headers();
   for(const key of ['accept','authorization','content-type','origin'])if(source.has(key))h.set(key,source.get(key));
   if(body)h.set('content-length',String(body.length));
   const request=new Request(u,{method,headers:h,...(body?{body}:{})});
   clientIps.set(request,ip);
   const result=await handle(request);
   if(!(result instanceof Response))return fail(503,'central_unavailable');
   res.setHeader('Cache-Control','private, no-store');res.setHeader('Content-Type','application/json; charset=utf-8');
   res.statusCode=result.status;res.end(Buffer.from(await result.arrayBuffer()));
  }catch{if(!res.headersSent)fail(503,'central_unavailable');else res.destroy();}
  finally{active--;}
 };
}
