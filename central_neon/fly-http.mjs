// Fly.io HTTP adapter, derived from self-host-http.mjs (same API limits and header lists).
// TLS ends at the Fly proxy: client IP comes only from Fly-Client-IP, never from the socket or X-Forwarded-For.
import {isIP} from 'node:net';
import {Readable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
import {selfHostOrigin} from './self-host-http.mjs';
const LIMIT=8*1024*1024;
const inputHeaders=['authorization','accept','content-type','content-encoding','content-length','origin','if-match'];
const outputHeaders=['content-type','content-length','cache-control','content-disposition','x-content-sha256','retry-after','allow','x-content-type-options'];
const HSTS='max-age=31536000';
export function createFlyHttp({origin,health,api,statics,peers=new WeakMap(),maxBody=LIMIT}){
 const site=selfHostOrigin(origin);
 if(typeof health!=='function'||typeof api!=='function'||typeof statics!=='function'||!Number.isSafeInteger(maxBody)||maxBody<1||maxBody>LIMIT)throw Error('invalid adapter');
 const fail=(res,status,error)=>{
  if(res.headersSent){res.destroy();return;}
  res.writeHead(status,{'Content-Type':'application/json','Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Strict-Transport-Security':HSTS,'Connection':'close'});
  res.end(JSON.stringify({ok:false,error}));
 };
 async function send(req,res,response,copy){
  copy(response);
  res.setHeader('Strict-Transport-Security',HSTS);
  res.statusCode=response.status;
  if(req.method==='HEAD'||!response.body){await response.body?.cancel();res.end();return;}
  await pipeline(Readable.fromWeb(response.body),res);
 }
 async function callApi(req,res,url){
  const ip=req.headers['fly-client-ip'];
  if(typeof ip!=='string'||!isIP(ip))return fail(res,400,'invalid_peer');
  if(!['GET','HEAD','POST','PUT','DELETE','PATCH'].includes(req.method))return fail(res,405,'method_not_allowed');
  if(req.headers.origin!==undefined&&req.headers.origin!==site.origin)return fail(res,403,'invalid_origin');
  const len=req.headers['content-length'];
  if(len!==undefined&&(!/^\d+$/.test(len)||Number(len)>maxBody))return fail(res,413,'body_too_large');
  if(req.headers['content-encoding']!==undefined&&req.headers['content-encoding']!=='identity')return fail(res,415,'unsupported_encoding');
  const chunks=[];let n=0;
  for await(const chunk of req.iterator({destroyOnReturn:false})){
   n+=chunk.length;
   if(n>maxBody)return fail(res,413,'body_too_large');
   chunks.push(chunk);
  }
  if(len!==undefined&&Number(len)!==n)return fail(res,400,'invalid_length');
  if(['GET','HEAD'].includes(req.method)&&n!==0)return fail(res,400,'unexpected_body');
  const headers=new Headers();
  for(const key of inputHeaders)if(typeof req.headers[key]==='string')headers.set(key,req.headers[key]);
  const request=new Request(url,{method:req.method,headers,...(n?{body:Buffer.concat(chunks,n)}:{})});
  peers.set(request,ip);
  const response=await api(request);
  if(!(response instanceof Response))return fail(res,404,'not_found');
  await send(req,res,response,r=>{
   for(const key of outputHeaders){const value=r.headers.get(key);if(value!==null)res.setHeader(key,value);}
   res.setHeader('Cache-Control','private, no-store');res.setHeader('X-Content-Type-Options','nosniff');
  });
 }
 return async(req,res)=>{
  try{
   if((req.method==='GET'||req.method==='HEAD')&&req.url==='/api/health'){
    const body=JSON.stringify(health());
    res.writeHead(200,{'Content-Type':'application/json','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'});
    res.end(req.method==='HEAD'?undefined:body);return;
   }
   if(req.headers.host!==site.host||req.headers['x-forwarded-proto']!=='https'||typeof req.url!=='string'||!req.url.startsWith('/')||req.url.startsWith('//')||req.url.includes('\\')||/[\r\n]/.test(req.url))return fail(res,400,'invalid_request');
   const url=new URL(req.url,site);
   if(url.origin!==site.origin)return fail(res,400,'invalid_request');
   if(url.pathname.startsWith('/api/v1/'))return await callApi(req,res,url);
   if(url.pathname==='/api'||url.pathname.startsWith('/api/'))return fail(res,404,'not_found');
   if(req.method!=='GET'&&req.method!=='HEAD'){res.setHeader('Allow','GET, HEAD');return fail(res,405,'method_not_allowed');}
   const headers=new Headers();
   if(typeof req.headers['if-none-match']==='string')headers.set('if-none-match',req.headers['if-none-match']);
   const response=statics(new Request(url,{method:req.method,headers}));
   if(!(response instanceof Response))return fail(res,404,'not_found');
   await send(req,res,response,r=>{for(const [key,value] of r.headers)res.setHeader(key,value);});
  }catch{fail(res,503,'central_unavailable');}
 };
}
