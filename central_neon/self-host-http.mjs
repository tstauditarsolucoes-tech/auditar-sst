// Direct HTTPS adapter for the existing native API; no new UI or routes.
import {isIP} from 'node:net';
import {Readable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
const LIMIT=8*1024*1024;
const inputHeaders=['authorization','accept','content-type','content-encoding','content-length','origin','if-match'];
const outputHeaders=['content-type','content-length','cache-control','content-disposition','x-content-sha256','retry-after','allow','x-content-type-options'];
export function selfHostOrigin(value){
 const u=new URL(value);
 if(u.protocol!=='https:'||u.username||u.password||u.pathname!=='/'||u.search||u.hash)throw Error('invalid self-host origin');
 return u;
}
export function createSelfHostHttp({origin,handler,peerAddresses=new WeakMap(),maxBody=LIMIT}){
 const site=selfHostOrigin(origin);
 if(typeof handler!=='function'||!Number.isSafeInteger(maxBody)||maxBody<1||maxBody>LIMIT)throw Error('invalid adapter');
 const fail=(res,status,error)=>{
  if(res.headersSent){res.destroy();return;}
  res.writeHead(status,{'Content-Type':'application/json','Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','Connection':'close'});
  res.end(JSON.stringify({ok:false,error}));
 };
 return async(req,res)=>{
  try{
   const ip=req.socket.remoteAddress;
   if(!ip||!isIP(ip))return fail(res,400,'invalid_peer');
   // Only direct TLS; never derive URL or client IP from forwarding headers.
   if(req.headers.host!==site.host||typeof req.url!=='string'||!req.url.startsWith('/')||req.url.startsWith('//')||req.url.includes('\\')||/[\r\n]/.test(req.url))return fail(res,400,'invalid_request');
   const url=new URL(req.url,site);
   if(url.origin!==site.origin||(!url.pathname.startsWith('/api/v1/')&&url.pathname!=='/api/health'))return fail(res,404,'not_found');
   if(!['GET','HEAD','POST','PUT','DELETE','PATCH'].includes(req.method))return fail(res,405,'method_not_allowed');
   if(req.headers.origin!==undefined&&req.headers.origin!==site.origin)return fail(res,403,'invalid_origin');
   const len=req.headers['content-length'];
   if(len!==undefined&&(!/^\d+$/.test(len)||Number(len)>maxBody))return fail(res,413,'body_too_large');
   if(req.headers['content-encoding']!==undefined&&req.headers['content-encoding']!=='identity')return fail(res,415,'unsupported_encoding');
   const chunks=[];let n=0;
   // Do not destroy the socket before the error response can be sent.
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
   peerAddresses.set(request,ip);
   const response=await handler(request);
   if(!(response instanceof Response))return fail(res,404,'not_found');
   for(const key of outputHeaders){const value=response.headers.get(key);if(value!==null)res.setHeader(key,value);}
   res.setHeader('Cache-Control','private, no-store');
   res.setHeader('X-Content-Type-Options','nosniff');
   res.setHeader('Strict-Transport-Security','max-age=31536000');
   res.statusCode=response.status;
   if(req.method==='HEAD'||!response.body){await response.body?.cancel();res.end();return;}
   await pipeline(Readable.fromWeb(response.body),res);
  }catch{fail(res,503,'central_unavailable');}
 };
}
