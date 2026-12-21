// Node HTTP -> existing Fetch API runtime. This pilot is loopback-only.
// Never attach this server to Fly's public port until identity/data isolation is approved.
import http from 'node:http';
import {Readable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
import {createNativeRuntime} from '../central_neon/native-runtime.mjs';
import {postgresOptions} from '../central_neon/native-hosting.mjs';
const CANONICAL_ORIGIN='https://auditar-sst-qa.fly.dev';
const AUTH_BASE='https://ep-divine-butterfly-bea0o7k0.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth';
const QA_BRANCH='br-noisy-mode-bess53yc';
const MAX_BODY=20_000_000, MAX_PATH=4096;
const allowedMethods=new Set(['GET','POST','PUT','PATCH','DELETE']);
const requestHeaders=new Set(['accept','authorization','content-type','content-length','content-encoding','origin','if-match','if-none-match','x-content-sha256','x-filename','x-file-name','x-idempotency-key']);
const responseHeaders=new Set(['content-type','content-length','content-disposition','x-content-sha256','etag','retry-after','www-authenticate','allow']);
const invalid=(status,error)=>Response.json({ok:false,error},{status});
export function privateQaConfig(env){
 if(env.SST_ENVIRONMENT!=='homologacao'||env.SST_NATIVE_ENABLED!=='false'||env.NEON_BRANCH_ID!==QA_BRANCH||env.SST_FLY_PRIVATE_NATIVE_QA!=='true')throw Error('private_qa_only');
 if(env.SST_AUTH_BASE_URL!==AUTH_BASE||env.SST_AUTH_JWKS_URL!==AUTH_BASE+'/.well-known/jwks.json'||env.SST_AUTH_ORIGIN!==CANONICAL_ORIGIN)throw Error('wrong_auth_environment');
 if(!env.SST_AUTH_ISSUER||!env.SST_AUTH_AUDIENCE||!env.SST_AUTH_ALGORITHMS||!env.SST_LOGIN_LIMIT_SECRET||!env.SST_SYNC_EPOCH)throw Error('private_qa_not_configured');
 return {options:postgresOptions(env.SST_DATABASE_URL),runtimeEnv:{
  SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'true',SST_FLY_PRIVATE_NATIVE_QA:'true',NEON_BRANCH_ID:QA_BRANCH,
  SST_AUTH_BASE_URL:env.SST_AUTH_BASE_URL,SST_AUTH_JWKS_URL:env.SST_AUTH_JWKS_URL,SST_AUTH_ORIGIN:env.SST_AUTH_ORIGIN,
  SST_AUTH_ISSUER:env.SST_AUTH_ISSUER,SST_AUTH_AUDIENCE:env.SST_AUTH_AUDIENCE,SST_AUTH_ALGORITHMS:env.SST_AUTH_ALGORITHMS,
  SST_LOGIN_LIMIT_SECRET:env.SST_LOGIN_LIMIT_SECRET,SST_SYNC_EPOCH:env.SST_SYNC_EPOCH,
  // Existing feature flags default OFF. No new external side effects.
  SST_WEB_SYNC_QA:'false',SST_R2_MEDIA_HTTP_QA:'false',SST_ORIGINAL_AI_QA:'false',
  SST_ORIGINAL_REPORT_EMAIL_QA:'false',SST_PDF_TEXT_EXTRACTION:'false',
  SST_MANAGEMENT_CHECK:'false',SST_MANAGEMENT_DRAFT:'false',
 }};
}
function requestTarget(raw){
 // Reject absolute, escaped path separators, dot segments and control bytes.
 if(typeof raw!=='string'||raw.length>MAX_PATH||!raw.startsWith('/api/v1/')||/[\\\x00-\x20\x7f#]/.test(raw))return null;
 const path=raw.split('?')[0];
 if(/%(?:2f|5c|2e|00|25)/i.test(path)||path.split('/').some(x=>x==='.'||x==='..'))return null;
 const u=new URL(raw,CANONICAL_ORIGIN);return u.origin===CANONICAL_ORIGIN&&u.pathname.startsWith('/api/v1/')?u:null;
}
function requestHeaderMap(req){
 const h=new Headers();const seen=new Set();
 for(let i=0;i<req.rawHeaders.length;i+=2){
  const name=req.rawHeaders[i].toLowerCase(),value=req.rawHeaders[i+1];
  if(!requestHeaders.has(name))continue;
  if(seen.has(name))throw Error('duplicate_header');
  seen.add(name);h.set(name,value);
 }
 // A browser origin must be the candidate origin; no wildcard CORS.
 if(h.has('origin')&&h.get('origin')!==CANONICAL_ORIGIN)throw Error('bad_origin');
 return h;
}
async function writeResponse(res,result,head=false){
 if(!(result instanceof Response))result=invalid(404,'not_found');
 res.statusCode=result.status;
 res.setHeader('Cache-Control','private, no-store');
 res.setHeader('X-Content-Type-Options','nosniff');
 res.setHeader('Referrer-Policy','no-referrer');
 for(const [name,value] of result.headers){if(responseHeaders.has(name))res.setHeader(name,value);}
 if(!res.hasHeader('Content-Type'))res.setHeader('Content-Type','application/json; charset=utf-8');
 if(!result.body||head){res.end();return;}
 await pipeline(Readable.fromWeb(result.body),res);
}
export function createPrivateHttpBridge(handle,{maxBody=MAX_BODY,maxConcurrent=2}={}){
 if(typeof handle!=='function'||!Number.isSafeInteger(maxBody)||maxBody<1||maxBody>MAX_BODY||!Number.isSafeInteger(maxConcurrent)||maxConcurrent<1||maxConcurrent>2)throw Error('invalid_bridge');
 let active=0;
 const server=http.createServer({maxHeaderSize:16384,headersTimeout:5000,requestTimeout:30000,keepAliveTimeout:3000},async(req,res)=>{
  const fail=async(status,error)=>{res.setHeader('Connection','close');await writeResponse(res,invalid(status,error));};
  if(req.socket.remoteAddress!=='127.0.0.1')return fail(403,'private_only');
  if(active>=maxConcurrent)return fail(503,'busy');
  if(!allowedMethods.has(req.method))return fail(405,'method_not_allowed');
  const u=requestTarget(req.url);if(!u)return fail(404,'not_found');
  let h;try{h=requestHeaderMap(req);}catch{return fail(400,'invalid_headers');}
  const len=h.get('content-length'),transfer=req.headers['transfer-encoding'];
  if(len!==null&&(!/^\d+$/.test(len)||Number(len)>maxBody))return fail(413,'payload_too_large');
  // Original clients use fixed-length requests. Reject chunked uploads to bound memory.
  if(transfer!==undefined)return fail(411,'length_required');
  if(req.method==='GET'&&len!==null&&Number(len)!==0)return fail(400,'invalid_request');
  if(req.method!=='GET'&&len===null)return fail(411,'length_required');
  const encoding=h.get('content-encoding');if(encoding&&encoding!=='identity')return fail(415,'encoding_unsupported');
  active++;
  try{
   const abort=new AbortController();
   req.on('aborted',()=>abort.abort());res.on('close',()=>{if(!res.writableEnded)abort.abort();});
   const input={method:req.method,headers:h,signal:abort.signal};
   if(req.method!=='GET'&&Number(len)>0){input.body=Readable.toWeb(req);input.duplex='half';}
   const request=new Request(u,input);
   const result=await handle(request);
   await writeResponse(res,result);
  }catch{if(!res.headersSent)await fail(503,'central_unavailable');else res.destroy();}
  finally{active--;if(!req.complete)req.destroy();}
 });
 server.maxConnections=4;
 return server;
}
// Construct a real native runtime only with separately verified QA configuration.
// In the private pilot, the socket itself is trusted; forwarded IP headers are ignored.
export function createNativePrivateCandidate({env,Pool,jose,fetcher}){
 const {options,runtimeEnv}=privateQaConfig(env);
 const pool=new Pool(options);
 let handle;
 try{handle=createNativeRuntime({env:runtimeEnv,pool,jose,fetcher,privateRegistration:true,trustedClientIp:()=> '127.0.0.1'});}
 catch(e){void pool.end();throw e;}
 return {server:createPrivateHttpBridge(handle),close:async()=>{await pool.end();}};
}
export function startLoopback(server,port=0){
 if(!Number.isInteger(port)||port<0||port>65535)throw Error('invalid_private_port');
 return new Promise((resolve,reject)=>{server.once('error',reject);server.listen(port,'127.0.0.1',()=>{server.off('error',reject);resolve(server.address().port);});});
}
