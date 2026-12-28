// Separate administrative/technical QA namespace; never intercept member routes.
import {createHash} from 'node:crypto';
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
 const account=new RegExp('^mandates/('+uuid+')/member-access/('+uuid+')/(activate|revoke)$').exec(tail);
 if(account)return {company,tail,mandate:account[1],member:account[2],account:account[3],method:'POST'};
 let m=new RegExp('^mandates/('+uuid+')/(member-profiles|meetings|work-actions|inspection-schedules)$').exec(tail);
 if(m)return {company,tail,mandate:m[1],method:'GET'};
 m=new RegExp('^mandates/('+uuid+')/(member-profiles|meetings)/('+uuid+')$').exec(tail);
 if(m)return {company,tail,mandate:m[1],method:'PUT'};
 m=new RegExp('^mandates/('+uuid+')/(work-actions|inspection-schedules)/('+uuid+')/(create|review|cancel)$').exec(tail);
 if(m&&((m[2]==='work-actions'&&['create','review'].includes(m[4]))||(m[2]==='inspection-schedules'&&['create','cancel'].includes(m[4]))))return {company,tail,mandate:m[1],method:'PUT'};
 m=new RegExp('^meetings/('+uuid+')/(attendance|attendance-validator|minutes|minutes-publication(?:/signatures|/pdf)?)$').exec(tail);
 if(m)return {company,tail,meeting:m[1],method:'GET',alternate:m[2]==='attendance-validator'?'PUT':null};
 m=new RegExp('^observations/('+uuid+')/recommendation(?:/(review|validate))?$').exec(tail);
 if(m)return {company,tail:m[2]==='validate'?tail.replace(/validate$/,'review'):tail,observation:m[1],review:m[2],method:m[2]?'POST':'GET'};
 m=new RegExp('^observations/('+uuid+')/corrections/('+uuid+')/photos(?:/(before|after))?$').exec(tail);
 if(m)return {company,tail,observation:m[1],correction:m[2],method:'GET'};
 m=new RegExp('^observations/('+uuid+')/corrections/('+uuid+')/photos/(before|after)/content$').exec(tail);
 if(m)return {company,tail:tail.slice(0,-8),observation:m[1],correction:m[2],phase:m[3],method:'GET'};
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
  if(r.account&&(env.SST_CIPA_ACCOUNT_WRITE_QA!=='true'||!validId.test(env.SST_CIPA_QA_ACCOUNT_MEMBER??'')||!validId.test(env.SST_CIPA_QA_ACCOUNT_SUBJECT??'')))return fail(503,'account_write_disabled');
  if(r.account&&r.member!==env.SST_CIPA_QA_ACCOUNT_MEMBER)return fail(403,'forbidden');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let pool;
  try{
   let validation=null,reviewBody=null,accountBody=null;
   if(r.account){
    if(!request.headers.get('content-type')?.startsWith('application/json'))return fail(400,'invalid_account');
    const raw=await request.text();if(raw.length>5000)return fail(400,'invalid_account');
    try{accountBody=JSON.parse(raw);}catch{return fail(400,'invalid_account');}
    const b=accountBody,roles=['Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado'];
    if(!b||typeof b!=='object'||Array.isArray(b)||b.confirmed!==true)return fail(400,'invalid_account');
    if(r.account==='activate'){
     if(Object.keys(b).some(k=>!['subject','workerId','role','representation','jobTitle','confirmed'].includes(k))||b.subject!==env.SST_CIPA_QA_ACCOUNT_SUBJECT||typeof b.workerId!=='string'||b.workerId.trim()!==b.workerId||b.workerId.length<1||b.workerId.length>200||!roles.includes(b.role)||!['Empregador','Empregados','Designado'].includes(b.representation)||(b.role==='Membro designado')!==(b.representation==='Designado')||typeof b.jobTitle!=='string'||b.jobTitle.length>160)return fail(400,'invalid_account');
    }else if(Object.keys(b).some(k=>!['reason','confirmed'].includes(k))||typeof b.reason!=='string'||b.reason.trim().length<8||b.reason.trim().length>500)return fail(400,'invalid_account');
   }
   if(r.review){
    const raw=await request.text();if(raw.length>10000)return fail(400,'invalid_review');
    try{reviewBody=JSON.parse(raw);}catch{return fail(400,'invalid_review');}
    if(!reviewBody||typeof reviewBody!=='object'||Array.isArray(reviewBody))return fail(400,'invalid_review');
    if(r.review==='validate'){
     if(env.SST_CIPA_STAFF_PHOTO_VALIDATE_QA!=='true')return fail(503,'photo_validation_disabled');
     const b=reviewBody,keys=['status','feedback','expectedReviewId','expectedEvidenceId','beforeSha256','afterSha256','confirmed'];
     if(Object.keys(b).some(k=>!keys.includes(k))||b.status!=='Validado'||b.confirmed!==true||typeof b.feedback!=='string'||b.feedback.trim().length<8||b.feedback.trim().length>1600||!validId.test(b.expectedReviewId??'')||!validId.test(b.expectedEvidenceId??'')||b.expectedEvidenceId!==env.SST_CIPA_QA_CORRECTION||!(/^[a-f0-9]{64}$/).test(b.beforeSha256??'')||!(/^[a-f0-9]{64}$/).test(b.afterSha256??'')||b.beforeSha256===b.afterSha256)return fail(400,'invalid_photo_validation');
     validation=b;reviewBody={status:b.status,feedback:b.feedback,expectedReviewId:b.expectedReviewId,expectedEvidenceId:b.expectedEvidenceId};
    }else if(reviewBody.status==='Validado')return fail(400,'photo_validation_required');
   }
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
    if(validation){
     const b=validation;
     const result=(await q('SELECT auditar_sst.cipa_correction_photos_v1($1::uuid,$2::uuid,$3::uuid,$4,$5::jsonb) AS result',[r.company,r.observation,b.expectedEvidenceId,'list',null])).rows[0]?.result;
     const pair=result?.photos;
     if(result?.ok!==true||result.reportId!==b.expectedEvidenceId||result.reviewId!==b.expectedReviewId||!Array.isArray(pair)||pair.length!==2||!['before','after'].every(phase=>pair.filter(p=>p.phase===phase&&p.sha256===b[phase+'Sha256']).length===1))throw Object.assign(Error('photo conflict'),{code:'23514'});
    }
    return fn(q);
   });
   if(r.account){
    try{
     const b=accountBody,activate=r.account==='activate';
     const result=await scoped(subject,async q=>(await q(activate?'SELECT auditar_sst.cipa_member_account_prepare_v1($1::uuid,$2::uuid,$3::uuid,$4::uuid,$5,$6,$7,$8,$9::boolean) AS result':'SELECT auditar_sst.cipa_member_access_revoke_v1($1::uuid,$2::uuid,$3::uuid,$4,$5::boolean) AS result',activate?[r.company,r.mandate,r.member,b.subject,b.workerId,b.role,b.representation,b.jobTitle,true]:[r.company,r.mandate,r.member,b.reason.trim(),true])).rows[0]?.result);
     if(result?.ok!==true||result.companyId!==r.company||result.mandateId!==r.mandate||result.memberId!==r.member||result.active!==activate)return fail(503,'invalid_account_response');
     return Response.json(result,{status:200,headers});
    }catch(e){return fail(e?.code==='42501'?403:['23505','23514'].includes(e?.code)?409:e?.code==='22023'?400:503,'account_unavailable');}
   }
   const translated=new URL(u);translated.pathname='/api/v1/companies/'+r.company+'/cipa/'+r.tail;
   const router=createCipaStaffRouter({verify:async t=>{if(t!==token)throw deny();return subject;},transaction:scoped});
   const reviewHeaders=new Headers(request.headers);reviewHeaders.delete('content-length');
   const result=await router(reviewBody===null?new Request(translated,request):new Request(translated,{method:request.method,headers:reviewHeaders,body:JSON.stringify(reviewBody)}));
   if(!result)return fail(404,'not_found');
   if(r.phase&&result.status===200){
    const mime=result.headers.get('content-type'),hash=result.headers.get('x-content-sha256'),length=Number(result.headers.get('content-length'));
    if(!['image/jpeg','image/png'].includes(mime)||!Number.isSafeInteger(length)||length<16||length>1048576||!(/^[a-f0-9]{64}$/).test(hash??''))return fail(503,'invalid_stored_photo');
    const bytes=Buffer.from(await result.arrayBuffer());
    if(bytes.length!==length||createHash('sha256').update(bytes).digest('hex')!==hash)return fail(503,'invalid_stored_photo');
    return Response.json({ok:true,reportId:r.correction,phase:r.phase,mime,sha256:hash,base64:bytes.toString('base64')},{status:200,headers});
   }
   const safe=new Headers(result.headers);for(const [k,v] of Object.entries(headers))safe.set(k,v);
   return new Response(result.body,{status:result.status,headers:safe});
  }catch{return fail(503,'central_unavailable');}finally{if(pool)try{await pool.end();}catch{}}
 };
}

// Same route table for the Fly homologation stage (fly_sst_prod/cipa-staff-runtime.mjs).
export const cipaStaffHostedRoute=route;
