// Cloudflare adaptation of the existing API. Restricted pilot, no new website.
import {isIP} from 'node:net';
import {createNativeRuntimeCore} from './native-runtime-core.mjs';
import {matchesR2ExternalPath} from './cloudflare-r2-external-read-v1.mjs';
import {validR2DatabaseConfig,verifyR2Database} from './cloudflare-r2-db-preflight-v1.mjs';
import {matchesR2QaMediaPath} from './cloudflare-r2-private-route-v1.mjs';
const routes=new Map([
 ['/api/v1/auth/device-login','POST'],
 ['/api/v1/device/session','GET'],
 ['/api/v1/panels/client/login','POST']
]);
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const reply=(status,data)=>Response.json(data,{status,headers});
export function createCloudflareAdapter({Pool,jose,makeRuntime=createNativeRuntimeCore}){
 return async(request,env)=>{
  const url=new URL(request.url);
  const enabled=env.SST_CLOUDFLARE_ENABLED==='true'&&env.SST_NATIVE_ENABLED==='true'&&env.SST_ENVIRONMENT==='homologacao'&&env.SST_HYPERDRIVE_CACHE_DISABLED_CONFIRMED==='true';
  if(url.pathname==='/api/health'&&request.method==='GET')return reply(200,{ok:true,service:'auditar-sst',environment:'homologacao',host:'cloudflare',pilotEnabled:enabled,scope:'authentication-pilot'});
  const media=matchesR2QaMediaPath(url.pathname,env),external=matchesR2ExternalPath(url.pathname,env,request.method);
  if(!routes.has(url.pathname)&&!media&&!external)return reply(404,{ok:false,error:'pilot_route_not_available'});
  if(!enabled)return reply(503,{ok:false,error:'homologation_disabled'});
  if(media?!['GET','PUT'].includes(request.method):external?!['GET','PUT'].includes(request.method):routes.get(url.pathname)!==request.method)return reply(405,{ok:false,error:'method_not_allowed'});
  if((media||external)&&!validR2DatabaseConfig(env))return reply(503,{ok:false,error:'media_preflight_failed'});
  let pool;
  try{
   if(url.protocol!=='https:'||url.origin!==env.SST_AUTH_ORIGIN||(media?(url.searchParams.getAll('epoch').length!==1||[...url.searchParams.keys()].some(k=>k!=='epoch')):Boolean(url.search))||request.headers.get('origin')&&request.headers.get('origin')!==url.origin)return reply(403,{ok:false,error:'invalid_origin'});
   // Origin IP is injected by the Cloudflare edge; never accept an arbitrary forwarding header.
   const ip=request.headers.get('CF-Connecting-IP');
   if(!ip||!isIP(ip))return reply(403,{ok:false,error:'invalid_peer'});
   if(typeof env.SST_DB?.connectionString!=='string'||!env.SST_DB.connectionString||typeof Pool!=='function')return reply(503,{ok:false,error:'database_unavailable'});
   // Per-request pool; no reuse of request-bound sockets across Worker invocations.
   pool=new Pool({connectionString:env.SST_DB.connectionString,max:1,connectionTimeoutMillis:8000});
   // No password, token or connection string returned. Binding origin must also
   // be checked by the operator against the real homologation branch.
   const c=await pool.connect();
   try{
    const result=(await c.query("SELECT session_user='auditar_sst_native_login' AS expected_login,current_database()='neondb' AS expected_db,NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=session_user AND (rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb)) AS restricted")).rows[0];
    if(!result?.expected_login||!result?.expected_db||!result?.restricted)return reply(503,{ok:false,error:'database_preflight_failed'});
    if((media||external)&&!await verifyR2Database(c,env))return reply(503,{ok:false,error:'media_preflight_failed'});
   }finally{c.release();}
   const runtime=makeRuntime({env:{...env,SST_MANAGEMENT_CHECK:'false',SST_MANAGEMENT_DRAFT:'false',SST_PDF_TEXT_EXTRACTION:'false'},pool,jose,extractPdf:null,trustedClientIp:r=>r===request?ip:null});
   return await runtime(request)??reply(404,{ok:false,error:'not_found'});
  }catch{return reply(503,{ok:false,error:'central_unavailable'});}
  finally{if(pool)try{await pool.end();}catch{}}
 };
}
