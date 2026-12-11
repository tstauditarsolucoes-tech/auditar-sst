// Android/Windows transition: opt-in authenticated native protocol; no legacy queue adoption.
import {createHmac} from 'node:crypto';
import {createPanelRouter} from './panel-router.mjs';
import {createNativeRouter} from './native-router.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const scope=/^\/api\/v1\/companies\/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\/sync\/(pull|push|publish-inspection)$/;
const reply=(status,error)=>Response.json({ok:false,error},{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export function createDeviceTransition({env,Pool,jose,preflight=checkNativeDatabase,makeAuth=createNeonAuthAdapter,makeDatabase=createSstDatabase,makeRouter=createNativeRouter,makePanel=createPanelRouter,writeEnabled=false,staffLoginEnabled=env.SST_DEVICE_STAFF_LOGIN_QA==='true'}){
 return async request=>{
  const u=new URL(request.url),login=u.pathname==='/api/v1/auth/device-login',profile=u.pathname==='/api/v1/device/session',cap=u.pathname==='/api/v1/sync/capabilities',createCompany=u.pathname==='/api/v1/device/companies',users=u.pathname==='/api/v1/device/admin/users',sync=scope.exec(u.pathname);
  const admin=/^\/api\/v1\/panels\/admin\/(overview|business|supervision)$/.exec(u.pathname);
  if(!login&&!profile&&!cap&&!sync&&!admin&&!createCompany&&!users)return null;
  if(env.SST_DEVICE_TRANSITION_QA!=='true')return null;
  if(u.origin!==origin||env.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||env.SST_ENVIRONMENT!=='homologacao')return reply(403,'forbidden');
  if(request.headers.has('origin')&&request.headers.get('origin')!==origin)return reply(403,'forbidden');
  // Forward only the explicitly isolated QA company to the hosted sync
  // adapter, which independently revalidates origin, token and scope.
  // Publication and every other company's sync remain blocked.
  const qaCompany=env.SST_SYNC_QA_COMPANY??'';
  if(env.SST_SYNC_HOST_QA==='true'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(qaCompany)&&
     sync&&['pull','push'].includes(sync[1])&&u.pathname==='/api/v1/companies/'+qaCompany+'/sync/'+sync[1])return null;
  if(users&&env.SST_ORIGINAL_USER_READ_QA!=='true')return reply(503,'user_read_disabled');
  if(createCompany&&env.SST_ORIGINAL_COMPANY_CREATE_QA!=='true')return reply(503,'company_create_disabled');
  if(sync&&sync[1]!=='pull'&&writeEnabled!==true)return reply(503,'write_transition_disabled');
  if(sync&&sync[1]==='pull'&&env.SST_DEVICE_PULL_QA!=='true'&&writeEnabled!==true)return reply(503,'pull_transition_disabled');
  if(request.method!==((login||createCompany||(sync&&sync[1]!=='pull'))?'POST':'GET'))return reply(405,'method_not_allowed');
  if(admin&&env.SST_DEVICE_ADMIN_READ_QA!=='true')return reply(503,'admin_read_transition_disabled');
  if(admin?.[1]==='supervision'){
   if([...u.searchParams.keys()].some(k=>!['days','limit'].includes(k))||['days','limit'].some(k=>u.searchParams.getAll(k).length>1))return reply(400,'invalid_query');
  }else if(users){
   if([...u.searchParams.keys()].some(k=>!['limit','offset'].includes(k))||['limit','offset'].some(k=>u.searchParams.getAll(k).length>1))return reply(400,'invalid_query');
  }else if(sync){
   if([...u.searchParams.keys()].some(k=>!(sync[1]==='pull'?['epoch','sinceVersion','limit']:['epoch']).includes(k))||['epoch','sinceVersion','limit'].some(k=>u.searchParams.getAll(k).length>1))return reply(400,'invalid_query');
  }else if(u.search)return reply(400,'invalid_query');
  if(!login&&!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(request.headers.get('authorization')??''))return reply(401,'authentication_required');
  if((request.headers.get('authorization')??'').length>8200)return reply(401,'authentication_required');
  let pool;
  try{
   const auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
   if(!login){try{const s=await auth.verify(request.headers.get('authorization').slice(7));if(typeof s!=='string'||!s.trim()||s.length>512)throw Error();}catch{return reply(401,'authentication_required');}}
   if((await preflight({env,Pool})).ok!==true)return reply(503,'database_preflight_failed');
   pool=new Pool({...postgresOptions(env.SST_DATABASE_URL),max:1});
   const {transaction}=makeDatabase(pool);
   // Limit all candidate logins before testing eligibility; no automatic account creation.
   // Reuse the shared durable limiter from the browser pilot; no client IP header trusted.
   const limitLogin=async({email})=>{
    if(typeof env.SST_ADMIN_QA_EMAIL!=='string'||(!staffLoginEnabled&&email!==env.SST_ADMIN_QA_EMAIL)||Buffer.byteLength(env.SST_LOGIN_LIMIT_SECRET??'')<32)return false;
    const h=v=>createHmac('sha256',env.SST_LOGIN_LIMIT_SECRET).update(v).digest('hex');
    return await transaction('',async q=>(await q('SELECT auditar_sst.native_login_allow_v1($1,$2) AS allowed',[h('admin-qa-shared'),h('account\0'+email)])).rows[0]?.allowed)===true;
   };
   const verify=auth.verify;
   const eligible=async email=>email===env.SST_ADMIN_QA_EMAIL||(staffLoginEnabled===true&&(await transaction('',async q=>(await q('SELECT auditar_sst.native_device_login_eligible_v1($1) AS allowed',[email])).rows[0]?.allowed))===true);
   if(admin)return await makePanel({verify,transaction})(request)??reply(404,'not_found');
   // Token issuance remains with the provider, and native profile requires an active identity.
   const native=makeRouter({verify,login:async(email,password)=>await eligible(email)?auth.login(email,password):null,transaction,limitLogin,syncEpoch:env.SST_SYNC_EPOCH,allowCompanyCreate:env.SST_ORIGINAL_COMPANY_CREATE_QA==='true',allowUserRead:env.SST_ORIGINAL_USER_READ_QA==='true'});
   return await native(request)??reply(404,'not_found');
  }catch{return reply(503,'central_unavailable');}finally{if(pool)try{await pool.end();}catch{}}
 };
}
