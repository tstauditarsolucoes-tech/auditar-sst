// Neon Functions HTTP entry: same SST API, explicit release and restricted DB.
// Never use automatically injected DATABASE_URL or storage credentials here.
import {createNativeRuntimeCore} from './native-runtime-core.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
import {createHmac,timingSafeEqual} from 'node:crypto';
import {isIP} from 'node:net';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const json=(status,body)=>Response.json(body,{status,headers});
const loginRoutes=new Set(['/api/v1/auth/device-login','/api/v1/panels/client/login']);
const MAX_BODY=8*1024*1024;
// Signed proxy IP is optional; direct login stays disabled until proxy is tested.
// The trusted proxy must derive the client IP from its own platform metadata.
export function trustedNeonProxyIp(request,secret,now=Date.now()){
 const ip=request.headers.get('x-sst-proxy-ip'),at=request.headers.get('x-sst-proxy-time'),sig=request.headers.get('x-sst-proxy-signature');
 if(typeof secret!=='string'||Buffer.byteLength(secret)<32||!ip||!isIP(ip)||!at||!/^\d{13}$/.test(at)||Math.abs(now-Number(at))>15000||!sig||!/^[a-f0-9]{64}$/.test(sig))return null;
 const url=new URL(request.url);
 const expected=createHmac('sha256',secret).update([request.method,url.pathname,url.search,ip,at].join('\n')).digest();
 return timingSafeEqual(expected,Buffer.from(sig,'hex'))?ip:null;
}
async function boundedRequest(request){
 if(request.headers.has('content-encoding')&&request.headers.get('content-encoding')!=='identity')return null;
 const len=request.headers.get('content-length');
 if(len!==null&&(!/^\d+$/.test(len)||Number(len)>MAX_BODY))return null;
 if(!request.body)return request;
 const reader=request.body.getReader(),chunks=[];let size=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX_BODY){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 }finally{reader.releaseLock();}
 if(len!==null&&Number(len)!==size)return null;
 return new Request(request.url,{method:request.method,headers:request.headers,body:Buffer.concat(chunks,size),redirect:'error'});
}
export function createNeonFunctionsAdapter({env,Pool,jose,releaseEnabled=false,makeRuntime=createNativeRuntimeCore,preflight=checkNativeDatabase}){
 const enabled=()=>releaseEnabled===true&&env.SST_NEON_FUNCTIONS_ENABLED==='true'&&env.SST_NATIVE_ENABLED==='true'&&env.SST_ENVIRONMENT==='homologacao';
 let runtime,pool,initializing;
 async function initialize(){
  if(runtime)return runtime;
  if(!initializing)initializing=(async()=>{
   const options=postgresOptions(env.SST_DATABASE_URL);
   const ready=await preflight({env,Pool});
   if(!ready?.ok)throw Error('database_preflight_failed');
   pool=new Pool(options);
   try{
    runtime=makeRuntime({env:{...env,SST_MANAGEMENT_CHECK:'false',SST_MANAGEMENT_DRAFT:'false',SST_PDF_TEXT_EXTRACTION:'false'},pool,jose,extractPdf:null,trustedClientIp:req=>trustedNeonProxyIp(req,env.SST_PROXY_IP_SECRET)});
    return runtime;
   }catch(e){await pool.end();pool=undefined;throw e;}
  })();
  try{return await initializing;}finally{initializing=undefined;}
 }
 return async request=>{
  try{
   const url=new URL(request.url);
   if(['/', '/api/health','/api/v1/health'].includes(url.pathname)&&request.method==='GET'&&!url.search)return json(200,{ok:true,service:'auditar-sst',host:'neon-functions',environment:'homologacao',apiEnabled:enabled(),runtimeInitialized:!!runtime,storageEnabled:false});
   if(!enabled())return json(503,{ok:false,error:'homologation_disabled'});
   if(url.protocol!=='https:'||url.origin!==env.SST_NEON_FUNCTION_ORIGIN)return json(403,{ok:false,error:'invalid_origin'});
   // CIPA stays paused and no legacy/client UI route is exposed by this adapter.
   if(!url.pathname.startsWith('/api/v1/')||/(?:^|\/)(?:cipa|cipatr)(?:[\/-]|$)/i.test(url.pathname))return json(404,{ok:false,error:'not_found'});
   if(loginRoutes.has(url.pathname)&&!trustedNeonProxyIp(request,env.SST_PROXY_IP_SECRET))return json(403,{ok:false,error:'trusted_proxy_required'});
   const bounded=await boundedRequest(request);
   if(!bounded)return json(413,{ok:false,error:'invalid_body'});
   const handle=await initialize();
   return await handle(bounded)??json(404,{ok:false,error:'not_found'});
  }catch{return json(503,{ok:false,error:'central_unavailable'});}
 };
}
