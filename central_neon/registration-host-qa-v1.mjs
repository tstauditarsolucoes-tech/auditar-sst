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
