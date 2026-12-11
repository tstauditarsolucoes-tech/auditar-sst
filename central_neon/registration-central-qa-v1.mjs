// Registration uses the already configured central QA connection. No copying
// credentials from another host, and no default release or production route.
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
import {createNativeRouter} from './native-router.mjs';
import {createSstDatabase,createLoginLimiter} from './native-infrastructure.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {registrationQaRoute} from './registration-host-qa-v1.mjs';
const branch='br-noisy-mode-bess53yc';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const reply=(status,error)=>Response.json({ok:false,error},{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
const loginPath='/api/v1/auth/device-login';
export function centralRegistrationRoute(request){
 const path=new URL(request.url).pathname;
 // Existing session endpoint remains with the existing adapter.
 // Company status is intentionally not exposed until local scope isolation is complete.
 if(path==='/api/v1/device/session'||path.endsWith('/status'))return 404;
 return registrationQaRoute(request);
}
export async function checkCentralRegistrationGrants(transaction){
 try{
  return (await transaction('',async q=>(await q(`
   SELECT current_user='auditar_sst_api' AND session_user='auditar_sst_native_login'
   AND NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN(current_user,session_user) AND (rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb))
   AND NOT has_table_privilege(current_user,'auditar_sst.original_technician_invites_v1','SELECT,INSERT,UPDATE,DELETE')
   AND NOT has_table_privilege(current_user,'auditar_sst.original_company_enrollment_v1','SELECT,INSERT,UPDATE,DELETE')
   AND NOT has_table_privilege(current_user,'auditar_sst.original_technician_enrollment_v1','SELECT,INSERT,UPDATE,DELETE')
   AND NOT has_function_privilege(current_user,'auditar_sst.original_technician_prepare_v1(uuid,text,text,uuid[])','EXECUTE')
   AND NOT has_function_privilege(current_user,'auditar_sst.original_registration_lock_scope_v1(uuid,uuid[],boolean)','EXECUTE')
   AND (SELECT count(*)=10 AND bool_and(has_function_privilege(current_user,p.oid,'EXECUTE') AND NOT has_function_privilege('public',p.oid,'EXECUTE'))
     FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
     WHERE n.nspname='auditar_sst' AND p.proname IN ('admin_users','original_company_create_v3','original_company_edit_v1','original_company_directory_v1','original_technician_prepare_email_v1','original_technician_detail_v1','original_technician_edit_v1','original_technician_invite_v1','original_technician_invites_v1','original_technician_invite_finish_v1'))
   AS ready`,[])).rows[0]?.ready))===true;
 }catch{return false;}
}
export function createCentralRegistrationHandler({env,Pool,jose,preflight=checkNativeDatabase,makeAuth=createNeonAuthAdapter,makeDatabase=createSstDatabase,checkGrants=checkCentralRegistrationGrants,makeRouter=createNativeRouter}){
 let auth;
 return async request=>{
  const u=new URL(request.url),allowed=centralRegistrationRoute(request);
  if(allowed===404)return null;
  if(env.SST_CENTRAL_REGISTRATION_QA!=='true')return reply(404,'pilot_route_not_available');
  if(env.NEON_BRANCH_ID!==branch||env.SST_ENVIRONMENT!=='homologacao'||env.SST_NATIVE_ENABLED!=='true'||env.SST_NEON_FUNCTIONS_ENABLED!=='true'||env.VERCEL_ENV==='production')return reply(503,'homologation_disabled');
  if(u.origin!==origin||(request.headers.has('origin')&&request.headers.get('origin')!==origin))return reply(403,'invalid_origin');
  if(allowed!==200)return reply(allowed,'method_not_allowed');
  const login=u.pathname===loginPath;
  if(login&&(env.SST_CENTRAL_REGISTRATION_LOGIN_QA!=='true'||u.search))return reply(503,'homologation_disabled');
  let pool;
  try{
   if(!auth)auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
   // Never open database for invalid JWT. Login is the sole exception, using
   // the existing durable account/global limiter and one conservative QA bucket.
   if(!login){
    const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
    if(!token||token.length>8192)return reply(401,'authentication_required');
    try{const sub=await auth.verify(token);if(typeof sub!=='string'||!sub.trim()||sub.length>512)throw Error('invalid subject');}catch{return reply(401,'authentication_required');}
   }
   const options=postgresOptions(env.SST_DATABASE_URL);
   if((await preflight({env,Pool})).ok!==true)return reply(503,'database_preflight_failed');
   pool=new Pool({...options,max:1});
   const {transaction}=makeDatabase(pool);
   if(!await checkGrants(transaction))return reply(503,'registration_grants_not_ready');
   const limitLogin=createLoginLimiter({transaction,secret:env.SST_LOGIN_LIMIT_SECRET,trustedClientIp:()=> '127.0.0.1'});
   const handle=makeRouter({...auth,transaction,limitLogin,syncEpoch:env.SST_SYNC_EPOCH,allowCompanyCreate:true,allowUserRead:true,allowRegistrationWrite:true});
   return await handle(request)??reply(404,'not_found');
  }catch{return reply(503,'central_registration_unavailable');}
  finally{if(pool)try{await pool.end();}catch{}}
 };
}
