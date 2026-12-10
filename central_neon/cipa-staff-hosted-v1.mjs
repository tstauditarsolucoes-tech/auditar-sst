// Separate administrative/technical QA namespace; never intercept member routes.
import {createCipaStaffRouter} from './cipa-staff-router.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const prefix='/api/v1/cipa/staff/companies/';
const uuid='[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}';
const validId=new RegExp('^'+uuid+'$');
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers});
const deny=()=>Object.assign(Error('forbidden'),{code:'42501'});
function route(path){
 const parts=path.split('/');
 const [company,...rest]=parts;
 if(!validId.test(company))return null;
 const tail=rest.join('/');
 if(tail==='overview'||tail==='mandates')return {company,tail,method:'GET'};
 let m=new RegExp('^mandates/('+uuid+')/(member-profiles|meetings|work-actions|inspection-schedules)$').exec(tail);
 if(m)return {company,tail,mandate:m[1],method:'GET'};
 m=new RegExp('^mandates/('+uuid+')/(member-profiles|meetings)/('+uuid+')$').exec(tail);
 if(m)return {company,tail,mandate:m[1],method:'PUT'};
 m=new RegExp('^mandates/('+uuid+')/(work-actions|inspection-schedules)/('+uuid+')/(create|review|cancel)$').exec(tail);
 if(m&&((m[2]==='work-actions'&&['create','review'].includes(m[4]))||(m[2]==='inspection-schedules'&&['create','cancel'].includes(m[4]))))return {company,tail,mandate:m[1],method:'PUT'};
 m=new RegExp('^meetings/('+uuid+')/(attendance|attendance-validator|minutes|minutes-publication(?:/signatures|/pdf)?)$').exec(tail);
 if(m)return {company,tail,meeting:m[1],method:'GET',alternate:m[2]==='attendance-validator'?'PUT':null};
 m=new RegExp('^observations/('+uuid+')/recommendation(?:/(review))?$').exec(tail);
 if(m)return {company,tail,observation:m[1],method:m[2]?'POST':'GET'};
 m=new RegExp('^observations/('+uuid+')/corrections/('+uuid+')/photos(?:/(before|after))?$').exec(tail);
 if(m)return {company,tail,observation:m[1],correction:m[2],method:'GET'};
 return null;
}
export function createHostedCipaStaff({env,Pool,jose,preflight=checkNativeDatabase,makeAuth=createNeonAuthAdapter,makeDatabase=createSstDatabase}){
 return async request=>{
  const u=new URL(request.url);
  if(!u.pathname.startsWith(prefix))return null;
  if(u.origin!==origin||u.search||request.headers.has('origin')&&request.headers.get('origin')!==origin)return fail(403,'forbidden');
  const r=route(u.pathname.slice(prefix.length));
  if(!r)return fail(404,'not_found');
  if(env.SST_CIPA_STAFF_HOST_QA!=='true'||env.SST_NATIVE_ENABLED!=='true'||env.SST_ENVIRONMENT!=='homologacao'||env.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||!validId.test(env.SST_CIPA_QA_COMPANY??'')||!validId.test(env.SST_CIPA_QA_MANDATE??''))return fail(503,'homologation_disabled');
  if(r.company!==env.SST_CIPA_QA_COMPANY||r.mandate&&r.mandate!==env.SST_CIPA_QA_MANDATE||r.meeting&&r.meeting!==env.SST_CIPA_QA_MEETING||r.observation&&r.observation!==env.SST_CIPA_QA_OBSERVATION||r.correction&&r.correction!==env.SST_CIPA_QA_CORRECTION)return fail(403,'forbidden');
  if(request.method!==r.method&&request.method!==r.alternate)return fail(405,'method_not_allowed');
  if(request.method!=='GET'&&env.SST_CIPA_STAFF_WRITE_QA!=='true')return fail(503,'write_disabled');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let pool;
  try{
   const auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
   let subject;
   try{subject=await auth.verify(token);if(typeof subject!=='string'||!subject.trim()||subject.length>512||subject.includes('\0'))throw Error();}catch{return fail(401,'authentication_required');}
   const options=postgresOptions(env.SST_DATABASE_URL);
   if((await preflight({env,Pool})).ok!==true)return fail(503,'database_preflight_failed');
   pool=new Pool({...options,max:1});
   const {transaction}=makeDatabase(pool);
   const scoped=async(s,fn)=>transaction(s,async q=>{
    // Authoritative staff scope in the SAME transaction; no role from client.
    const allowed=(await q('SELECT auditar_sst.cipa_staff_overview_v1($1::uuid) AS result',[r.company])).rows[0]?.result;
    if(allowed?.ok!==true)throw deny();
    return fn(q);
   });
   const translated=new URL(u);translated.pathname='/api/v1/companies/'+r.company+'/cipa/'+r.tail;
   const router=createCipaStaffRouter({verify:async t=>{if(t!==token)throw deny();return subject;},transaction:scoped});
   const result=await router(new Request(translated,request));
   if(!result)return fail(404,'not_found');
   const safe=new Headers(result.headers);for(const [k,v] of Object.entries(headers))safe.set(k,v);
   return new Response(result.body,{status:result.status,headers:safe});
  }catch{return fail(503,'central_unavailable');}finally{if(pool)try{await pool.end();}catch{}}
 };
}
