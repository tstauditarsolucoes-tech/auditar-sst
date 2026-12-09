// Hosted Minha CIPA member pilot: same Neon identity and membership, closed by default.
import {createHmac} from 'node:crypto';
import {createCipaStaffRouter} from './cipa-staff-router.mjs';
import {createCipaMemberRouter} from './cipa-member-router.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers});
const validSubject=s=>typeof s==='string'&&!!s.trim()&&s.length<=512&&!s.includes('\0');
export function createHostedCipaMember({env,Pool,jose,preflight=checkNativeDatabase,makeAuth=createNeonAuthAdapter,makeDatabase=createSstDatabase}){
 return async request=>{
  const u=new URL(request.url),login=u.pathname==='/api/v1/cipa/member/login',dashboard=u.pathname==='/api/v1/cipa/member/dashboard';
  const meeting=/^\/api\/v1\/companies\/([^/]+)\/cipa\/meetings\/([^/]+)\/(attendance(?:\/([^/]+))?|minutes(?:\/validate)?|attendance-validator\/confirm-held)$/.exec(u.pathname);
  const publication=/^\/api\/v1\/companies\/([^/]+)\/cipa\/meetings\/([^/]+)\/minutes-publication(?:\/(share|pdf|receipt|ack|signature|sign|signatures))?$/.exec(u.pathname);
  const activity=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates\/([^/]+)\/(inspection-schedules|work-actions)\/([^/]+)\/(submit|progress)$/.exec(u.pathname);
  const recommendation=/^\/api\/v1\/companies\/([^/]+)\/cipa\/observations\/([^/]+)\/recommendation(?:\/(ack|submit))?$/.exec(u.pathname);
  const profilePhoto=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates\/([^/]+)\/members\/([^/]+)\/profile-photo(?:\/(remove))?$/.exec(u.pathname);
  const correctionPhoto=/^\/api\/v1\/companies\/([^/]+)\/cipa\/observations\/([^/]+)\/corrections\/([^/]+)\/photos(?:\/(before|after))?$/.exec(u.pathname);
  if(!login&&!dashboard&&!meeting&&!publication&&!activity&&!recommendation&&!profilePhoto&&!correctionPhoto)return null;
  if(u.origin!==origin||u.search||request.headers.has('origin')&&request.headers.get('origin')!==origin)return fail(403,'forbidden');
  const ids=[env.SST_CIPA_QA_COMPANY,env.SST_CIPA_QA_MANDATE,env.SST_CIPA_QA_MEMBER];
  const email=env.SST_CIPA_QA_EMAIL;
  if(env.SST_CIPA_MEMBER_HOST_QA!=='true'||env.SST_NATIVE_ENABLED!=='true'||env.SST_ENVIRONMENT!=='homologacao'||env.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||!ids.every(x=>typeof x==='string'&&uuid.test(x))||typeof email!=='string'||email!==email.trim().toLowerCase()||!(/^\S+@\S+\.\S+$/.test(email))||typeof env.SST_LOGIN_LIMIT_SECRET!=='string'||Buffer.byteLength(env.SST_LOGIN_LIMIT_SECRET)<32)return fail(503,'homologation_disabled');
  if(profilePhoto||correctionPhoto){
   if(env.SST_CIPA_PHOTO_HOST_QA!=='true')return fail(503,'photo_disabled');
   if(profilePhoto){
    if(profilePhoto[1]!==ids[0]||profilePhoto[2]!==ids[1]||profilePhoto[3]!==ids[2])return fail(403,'forbidden');
    if(!(profilePhoto[4]?['POST']:['GET','PUT']).includes(request.method))return fail(405,'method_not_allowed');
   }else{
    if(!uuid.test(env.SST_CIPA_QA_OBSERVATION??'')||!uuid.test(env.SST_CIPA_QA_CORRECTION??''))return fail(503,'photo_disabled');
    if(correctionPhoto[1]!==ids[0]||correctionPhoto[2]!==env.SST_CIPA_QA_OBSERVATION||correctionPhoto[3]!==env.SST_CIPA_QA_CORRECTION)return fail(403,'forbidden');
    if(!(correctionPhoto[4]?['GET']:['GET','PUT']).includes(request.method))return fail(405,'method_not_allowed');
   }
   if(request.method!=='GET'&&env.SST_CIPA_PHOTO_WRITE_QA!=='true')return fail(503,'photo_write_disabled');
  }else if(activity||recommendation){
   if(env.SST_CIPA_ACTIVITY_HOST_QA!=='true')return fail(503,'activity_disabled');
   if(activity){
    const schedule=activity[3]==='inspection-schedules',record=env[schedule?'SST_CIPA_QA_SCHEDULE':'SST_CIPA_QA_ACTION'];
    if(!uuid.test(record??''))return fail(503,'activity_disabled');
    if(activity[1]!==ids[0]||activity[2]!==ids[1]||activity[4]!==record||activity[5]!==(schedule?'submit':'progress'))return fail(403,'forbidden');
    if(request.method!=='PUT')return fail(405,'method_not_allowed');
   }else{
    if(!uuid.test(env.SST_CIPA_QA_OBSERVATION??''))return fail(503,'activity_disabled');
    if(recommendation[1]!==ids[0]||recommendation[2]!==env.SST_CIPA_QA_OBSERVATION)return fail(403,'forbidden');
    if(request.method!==(recommendation[3]?'POST':'GET'))return fail(405,'method_not_allowed');
   }
   if(request.method!=='GET'&&env.SST_CIPA_ACTIVITY_WRITE_QA!=='true')return fail(503,'activity_write_disabled');
  }else if(publication){
   if(env.SST_CIPA_DOCUMENT_HOST_QA!=='true'||!uuid.test(env.SST_CIPA_QA_MEETING??''))return fail(503,'document_disabled');
   if(publication[1]!==ids[0]||publication[2]!==env.SST_CIPA_QA_MEETING)return fail(403,'forbidden');
   const mode=publication[3],method=mode==='share'?'PUT':mode==='ack'||mode==='sign'?'POST':'GET';
   if(request.method!==method)return fail(405,'method_not_allowed');
   if(method!=='GET'&&env.SST_CIPA_DOCUMENT_WRITE_QA!=='true')return fail(503,'document_write_disabled');
  }else if(meeting){
   if(env.SST_CIPA_MEETING_HOST_QA!=='true'||!uuid.test(env.SST_CIPA_QA_MEETING??''))return fail(503,'meeting_disabled');
   if(meeting[1]!==ids[0]||meeting[2]!==env.SST_CIPA_QA_MEETING)return fail(403,'forbidden');
   const route=meeting[3],method=route==='attendance'||route==='minutes'?['GET',...(route==='minutes'?['PUT']:[])]:route.startsWith('attendance/')?['PUT']:['POST'];
   if(!method.includes(request.method))return fail(405,'method_not_allowed');
   if(request.method!=='GET'&&env.SST_CIPA_MEETING_WRITE_QA!=='true')return fail(503,'meeting_write_disabled');
  }else if(request.method!==(login?'POST':'GET'))return fail(405,'method_not_allowed');
  const token=request.headers.get('authorization')??'';
  if(!login&&(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(token)||token.length>8199))return fail(401,'authentication_required');
  let pool;
  try{
   const auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
   let verified;
   if(!login){try{verified=await auth.verify(token.slice(7));if(!validSubject(verified))throw Error();}catch{return fail(401,'authentication_required');}}
   const options=postgresOptions(env.SST_DATABASE_URL);
   if((await preflight({env,Pool})).ok!==true)return fail(503,'database_preflight_failed');
   pool=new Pool({...options,max:1});
   const {transaction}=makeDatabase(pool);
   // No caller-supplied IP or company; durable shared and account limits.
   const h=v=>createHmac('sha256',env.SST_LOGIN_LIMIT_SECRET).update(v).digest('hex');
   const limitLogin=async({email:candidate})=>{
    const allowed=await transaction('',async q=>(await q('SELECT auditar_sst.native_login_allow_v1($1,$2) AS allowed',[h('cipa-member-qa-shared'),h('account\0'+candidate)])).rows[0]?.allowed);
    return allowed===true&&candidate===email;
   };
   // Check the authoritative membership inside its existing transaction,
   // before returning any dashboard data or member token.
   const matches=r=>r?.ok===true&&r.memberOnly===true&&r.profile?.profileReady===true&&r.profile.companyId===ids[0]&&r.profile.mandateId===ids[1]&&r.profile.memberId===ids[2];
   const deny=()=>Object.assign(Error('forbidden'),{code:'42501'});
   const scoped=async(subject,fn)=>transaction(subject,async q=>{
    if(profilePhoto||correctionPhoto){
     const r=(await q('SELECT auditar_sst.cipa_member_portal_reminders_v1() AS result',[])).rows[0]?.result;
     if(!matches(r))throw deny();
     if(correctionPhoto&&(!Array.isArray(r.observations)||!r.observations.some(x=>x.id===correctionPhoto[2]&&x.companyId===ids[0]&&x.mandateId===ids[1]&&x.assignedMemberId===ids[2]&&x.hasScheduledRecommendation===true)))throw deny();
     // Existing SQL verifies own profile, report ownership, revision and immutable photo hashes.
     return fn(q);
    }
    if(activity||recommendation){
     const r=(await q('SELECT auditar_sst.cipa_member_portal_reminders_v1() AS result',[])).rows[0]?.result;
     if(!matches(r))throw deny();
     const section=activity?(activity[3]==='inspection-schedules'?'scheduledInspections':'actions'):'observations';
     const id=activity?activity[4]:recommendation[2];
     if(!Array.isArray(r[section]))throw deny();
     const item=r[section].find(x=>x.id===id&&x.companyId===ids[0]&&x.mandateId===ids[1]&&x.assignedMemberId===ids[2]);
     if(!item||recommendation&&item.hasScheduledRecommendation!==true)throw deny();
     // Existing SQL rechecks assignment, revision, transition and guidance acknowledgement.
     // Do not filter already submitted records here: SQL handles exact idempotent retries.
     return fn(q);
    }
    if(publication){
     const r=(await q('SELECT auditar_sst.cipa_member_portal_reminders_v1() AS result',[])).rows[0]?.result;
     if(!matches(r)||!Array.isArray(r.documents))throw deny();
     const doc=r.documents.find(d=>d.id===publication[2]&&d.companyId===ids[0]&&d.mandateId===ids[1]&&d.assignedMemberId===ids[2]&&d.canExport===true);
     if(!doc)throw deny();
     const mode=publication[3];
     if(mode==='share'||mode==='signatures'){if(doc.canManageShare!==true)throw deny();}
     else if(['receipt','ack','signature','sign'].includes(mode)){if(doc.shared!==true)throw deny();}
     else if(doc.shared!==true&&doc.canManageShare!==true)throw deny();
     // SQL independently rechecks publication, roster, revision and document fingerprint.
     return fn(q);
    }
    if(meeting){
     const r=(await q('SELECT auditar_sst.cipa_member_portal_reminders_v1() AS result',[])).rows[0]?.result;
     if(!matches(r)||!Array.isArray(r.meetings)||!r.meetings.some(m=>m.id===meeting[2]&&m.companyId===ids[0]&&m.mandateId===ids[1]&&m.assignedMemberId===ids[2]&&m.canValidate===true))throw deny();
     // Existing SQL independently enforces designated-validator authorization.
     return fn(q);
    }
    const r=await fn(q);if(!matches(r))throw deny();
    return r;
   });
   const verify=login?auth.verify:async t=>{if(t!==token.slice(7))throw Error();return verified;};
   const router=(meeting||publication||activity||recommendation||profilePhoto||correctionPhoto)?createCipaStaffRouter({verify,transaction:scoped}):createCipaMemberRouter({verify,login:async(candidate,password)=>candidate===email?auth.login(candidate,password):null,transaction:scoped,limitLogin});
   const result=await router(request);
   if(!result)return fail(404,'not_found');
   const safeHeaders=new Headers(result.headers);safeHeaders.set('X-Robots-Tag','noindex, nofollow');
   return new Response(result.body,{status:result.status,headers:safeHeaders});
  }catch{return fail(503,'central_unavailable');}finally{if(pool)try{await pool.end();}catch{}}
 };
}
