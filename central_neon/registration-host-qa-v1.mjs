// Dedicated registration test adapter for the ORIGINAL API, not a second app.
// Must be mounted by an explicitly reviewed QA host. Never use production.
import {createNativeRouter} from './native-router.mjs';
import {createSstDatabase,createLoginLimiter} from './native-infrastructure.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
const branch='br-nameless-hat-beir83ow';
const hosts=new Set(['ep-ancient-wave-beqycn5y.c-9.us-east-2.aws.neon.tech','ep-ancient-wave-beqycn5y-pooler.c-9.us-east-2.aws.neon.tech']);
const id='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const routes=new Map([
 ['/api/v1/auth/device-login',['POST']],
 ['/api/v1/device/session',['GET']],
 ['/api/v1/device/companies',['POST']],
 ['/api/v1/device/admin/users',['GET']],
 ['/api/v1/device/admin/company-directory',['GET']],
 ['/api/v1/device/admin/technicians/by-email',['POST']],
 ['/api/v1/device/admin/technician-invites',['GET','POST']]
]);
const patterns=[
 [new RegExp('^/api/v1/device/companies/'+id+'$'),['PUT']],
 [new RegExp('^/api/v1/device/admin/company-directory/'+id+'/status$'),['PUT']],
 [new RegExp('^/api/v1/device/admin/technicians/'+id+'$'),['GET','PUT']],
 [new RegExp('^/api/v1/device/admin/technician-invites/'+id+'$'),['POST']]
];
const reply=(status,error)=>Response.json({ok:false,error},{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export function registrationQaOptions(env){
 if(env.NEON_BRANCH_ID!==branch||env.SST_ENVIRONMENT!=='homologacao'||env.SST_REGISTRATION_HOST_QA!=='true'||env.VERCEL_ENV==='production')throw Error('registration QA disabled');
 const u=new URL(env.SST_DATABASE_URL);
 if(!['postgres:','postgresql:'].includes(u.protocol)||!hosts.has(u.hostname)||decodeURIComponent(u.username)!=='auditar_sst_native_login'||u.pathname!=='/neondb'||!u.password||(u.port&&u.port!=='5432')||u.hash)throw Error('invalid registration QA database');
 return {host:u.hostname,port:5432,user:'auditar_sst_native_login',password:decodeURIComponent(u.password),database:'neondb',ssl:{rejectUnauthorized:true},max:2,connectionTimeoutMillis:8000,idleTimeoutMillis:10000,allowExitOnIdle:true};
}
// Database preflight reads only role/grant metadata, never business or user rows.
export async function registrationQaPreflight(env,Pool){
 let pool,client;
 try{
  const options=registrationQaOptions({...env,SST_REGISTRATION_HOST_QA:'true'});
  if(env.SST_REGISTRATION_DB_CHECK_QA!=='true'||typeof Pool!=='function')return {connected:false,grantsReady:false};
  pool=new Pool({...options,max:1});
  client=await pool.connect();
  await client.query('BEGIN READ ONLY');
  await client.query('SET LOCAL ROLE auditar_sst_api');
  await client.query("SET LOCAL statement_timeout = '5s'");
  const r=await client.query(`SELECT current_user='auditar_sst_api' AND session_user='auditar_sst_native_login'
   AND current_database()='neondb' AND has_schema_privilege(current_user,'auditar_sst','USAGE')
   AND NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname IN(current_user,session_user) AND (rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb))
   AND NOT has_table_privilege(current_user,'auditar_sst.original_technician_invites_v1','SELECT,INSERT,UPDATE,DELETE')
   AND NOT has_table_privilege(current_user,'auditar_sst.original_company_enrollment_v1','SELECT,INSERT,UPDATE,DELETE')
   AND NOT has_table_privilege(current_user,'auditar_sst.original_technician_enrollment_v1','SELECT,INSERT,UPDATE,DELETE')
   AND NOT has_function_privilege(current_user,'auditar_sst.original_technician_prepare_v1(uuid,text,text,uuid[])','EXECUTE')
   AS restricted,
   (SELECT count(*)=10 AND bool_and(has_function_privilege(current_user,p.oid,'EXECUTE') AND NOT has_function_privilege('public',p.oid,'EXECUTE'))
      FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='auditar_sst' AND p.proname IN ('original_company_create_v3','original_company_edit_v1','original_company_directory_v1','original_company_set_active_v1','original_technician_prepare_email_v1','original_technician_detail_v1','original_technician_edit_v1','original_technician_invite_v1','original_technician_invites_v1','original_technician_invite_finish_v1')) AS granted`);
  await client.query('ROLLBACK');
  return {connected:r.rows[0]?.restricted===true,grantsReady:r.rows[0]?.restricted===true&&r.rows[0]?.granted===true};
 }catch{return {connected:false,grantsReady:false};}
 finally{if(client){try{await client.query('ROLLBACK');}catch{}client.release();}if(pool)try{await pool.end();}catch{}}
}
export function registrationQaRoute(request){
 const path=new URL(request.url).pathname;
 const methods=routes.get(path)??patterns.find(([p])=>p.test(path))?.[1];
 return !methods?404:methods.includes(request.method)?200:405;
}
export function createRegistrationQaHandler({env,Pool,jose,trustedClientIp,fetcher}){
 let handler,pool;
 return async request=>{
  try{
   // Validate branch and connection independently on every request.
   const options=registrationQaOptions(env);
   const origin=new URL(env.SST_REGISTRATION_QA_ORIGIN);
   const u=new URL(request.url);
   if(origin.protocol!=='https:'||origin.pathname!=='/'||origin.search||origin.hash||origin.username||origin.password||u.origin!==origin.origin||(request.headers.has('origin')&&request.headers.get('origin')!==origin.origin))return reply(403,'invalid_origin');
   const allowed=registrationQaRoute(request);
   if(allowed!==200)return reply(allowed,allowed===404?'not_found':'method_not_allowed');
   if(!handler){
    if(typeof Pool!=='function'||typeof trustedClientIp!=='function')throw Error('QA hosting not configured');
    pool=new Pool(options);
    try{
     const {transaction}=createSstDatabase(pool);
     const auth=createNeonAuthAdapter({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose,fetcher});
     const limitLogin=createLoginLimiter({transaction,secret:env.SST_LOGIN_LIMIT_SECRET,trustedClientIp});
     handler=createNativeRouter({...auth,transaction,limitLogin,syncEpoch:env.SST_SYNC_EPOCH,allowCompanyCreate:true,allowUserRead:true,allowRegistrationWrite:true});
    }catch(e){await pool.end();pool=null;throw e;}
   }
   return await handler(request)??reply(404,'not_found');
  }catch{return reply(503,'registration_qa_unavailable');}
 };
}
