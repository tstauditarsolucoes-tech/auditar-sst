// Neon hosting adapter: default closed, no injected owner credentials.
import {createNativeRuntimeCore} from './native-runtime-core.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
const branch='br-noisy-mode-bess53yc';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const reply=(status,data)=>Response.json(data,{status,headers});
export function createNeonFunctionsHandler({env,Pool,jose,preflight=checkNativeDatabase,makeRuntime=createNativeRuntimeCore,makeAuth=createNeonAuthAdapter}){
 let auth;
 return async request=>{
  const u=new URL(request.url);
  if(u.origin!==origin)return reply(403,{ok:false,error:'invalid_origin'});
  const enabled=env.NEON_BRANCH_ID===branch&&env.SST_ENVIRONMENT==='homologacao'&&env.SST_NATIVE_ENABLED==='true'&&env.SST_NEON_FUNCTIONS_ENABLED==='true';
  if(['/', '/api/health','/api/v1/health'].includes(u.pathname)&&!u.search&&request.method==='GET')return reply(200,{ok:true,service:'auditar-sst',environment:'homologacao',host:'neon-functions',revision:'native-qa-v1',configured:enabled,apiEnabled:false,storageEnabled:false});
  // Only read-only session verification can be tested at this stage.
  // Login endpoints remain closed until trusted peer IP is documented/tested.
  if(u.pathname!=='/api/v1/device/session'||u.search)return reply(404,{ok:false,error:'pilot_route_not_available'});
  if(!enabled)return reply(503,{ok:false,error:'homologation_disabled'});
  if(request.method!=='GET')return reply(405,{ok:false,error:'method_not_allowed'});
  if(request.headers.has('origin')&&request.headers.get('origin')!==origin)return reply(403,{ok:false,error:'invalid_origin'});
  if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(request.headers.get('authorization')??'')||(request.headers.get('authorization')??'').length>8200)return reply(401,{ok:false,error:'authentication_required'});
  let pool;
  try{
   // Reject invalid JWT before touching any database connection.
   if(!auth)auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
   try{const subject=await auth.verify(request.headers.get('authorization').slice(7));if(typeof subject!=='string'||!subject.trim()||subject.length>512)throw Error('invalid subject');}catch{return reply(401,{ok:false,error:'authentication_required'});}
   // Explicit SST_DATABASE_URL only; never DATABASE_URL provided as neondb_owner.
   const options=postgresOptions(env.SST_DATABASE_URL);
   if((await preflight({env,Pool})).ok!==true)return reply(503,{ok:false,error:'database_preflight_failed'});
   pool=new Pool({...options,max:1});
   const runtime=makeRuntime({env:{...env,SST_MANAGEMENT_DRAFT:'false',SST_MANAGEMENT_CHECK:'false',SST_PDF_TEXT_EXTRACTION:'false'},pool,jose,extractPdf:null,trustedClientIp:()=>null});
   return await runtime(request)??reply(404,{ok:false,error:'not_found'});
  }catch{return reply(503,{ok:false,error:'central_unavailable'});}
  finally{if(pool)try{await pool.end();}catch{}}
 };
}
