// Fixed, synthetic infrastructure diagnostic; no arbitrary input, no data access.
import {Buffer} from 'node:buffer';
import {createHash} from 'node:crypto';
import {createR2BridgeStorage} from './cloudflare-r2-media-v1.mjs';
const body=Buffer.from('%PDF-1.4 Auditar SST synthetic worker QA v1');
const hash=createHash('sha256').update(body).digest('hex');
const key='companies/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/external-reports/cccccccc-cccc-4ccc-8ccc-cccccccccccc/'+hash+'.pdf';
const bucket='auditar-sst-homologacao';
const headers={'Cache-Control':'no-store','X-Robots-Tag':'noindex, nofollow','X-Content-Type-Options':'nosniff'};
const reply=(status,data)=>Response.json(data,{status,headers});
export default {async fetch(request,env){
 const u=new URL(request.url);
 if(request.method!=='GET'||u.pathname!=='/api/qa/r2-binding'||u.search)return reply(404,{ok:false});
 const expires=Number(env.SST_QA_EXPIRES);
 if(!Number.isSafeInteger(expires)||expires<=Date.now()||env.SST_QA_ENABLED!=='true')return reply(410,{ok:false});
 try{
  const storage=createR2BridgeStorage(env.SST_MEDIA);
  const req={bucket,key,body,contentType:'application/pdf',ifNoneMatch:'*'};
  try{await storage.put(req);}catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
  let blocked=false;
  try{await storage.put(req);}catch(e){blocked=e?.$metadata?.httpStatusCode===412;}
  const read=await storage.get({bucket,key,maxBytes:body.length});
  if(!blocked||!read.equals(body))throw Error('failed integrity');
  return reply(200,{ok:true,syntheticOnly:true,r2Binding:true,immutable:true,integrity:true});
 }catch{return reply(503,{ok:false,syntheticOnly:true});}
}};
