// CIPA management by the Auditar technician in the Fly homologation.
// Same route table and translation as the hosted Neon pilot (cipa-staff-hosted-v1),
// without its fixed fixtures: every request re-checks, in the same transaction,
// that the caller is staff of that company (cipa_staff_overview_v1), and the
// original router and SQL functions decide the rest. Member accounts and photo
// validation stay closed here.
import {createHash} from 'node:crypto';
import {createCipaStaffRouter} from '../central_neon/cipa-staff-router.mjs';
import {cipaStaffHostedRoute} from '../central_neon/cipa-staff-hosted-v1.mjs';
export const CIPA_STAFF_PREFIX='/api/v1/cipa/staff/companies/';
const QA_APP='auditar-sst-qa';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers});
const deny=()=>Object.assign(Error('forbidden'),{code:'42501'});
export const CIPA_STAFF_MAX_BODY=32000;
const MAX_BODY=CIPA_STAFF_MAX_BODY;
// Method admitted by the public stage for a CIPA staff path, or null.
export function cipaStaffRouteMethod(path,requestedMethod){
 if(typeof path!=='string'||!path.startsWith(CIPA_STAFF_PREFIX))return null;
 const r=cipaStaffHostedRoute(path.slice(CIPA_STAFF_PREFIX.length));
 if(!r)return null;
 return requestedMethod===r.method||requestedMethod===r.alternate?requestedMethod:r.method;
}
export function cipaStaffConfiguration(env,app){
 const flag=env.SST_CIPA_STAFF_QA,write=env.SST_CIPA_STAFF_WRITE_QA;
 if(flag===undefined&&write===undefined)return null;
 if(flag!=='true'||app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao'||(write!==undefined&&write!=='true'))throw Error('cipa_staff_not_configured');
 return {allowWrite:write==='true'};
}
export function createFlyCipaStaff({verify,transaction,origin,allowWrite=false}){
 if(typeof verify!=='function'||typeof transaction!=='function'||typeof origin!=='string')throw TypeError('cipa staff configuration required');
 return async request=>{
  const u=new URL(request.url);
  if(!u.pathname.startsWith(CIPA_STAFF_PREFIX))return null;
  if(u.origin!==origin||u.search||u.hash||request.headers.has('origin')&&request.headers.get('origin')!==origin)return fail(403,'forbidden');
  const r=cipaStaffHostedRoute(u.pathname.slice(CIPA_STAFF_PREFIX.length));
  if(!r)return fail(404,'not_found');
  if(request.method!==r.method&&request.method!==r.alternate)return fail(405,'method_not_allowed');
  if(r.account)return fail(503,'account_write_disabled');
  if(r.review==='validate')return fail(503,'photo_validation_disabled');
  if(request.method!=='GET'&&!allowWrite)return fail(503,'write_disabled');
  if(request.method==='GET'&&request.body!==null)return fail(400,'invalid_request');
  if(request.method!=='GET'){
   const len=request.headers.get('content-length'),enc=request.headers.get('content-encoding');
   if(len!==null&&(!/^\d+$/.test(len)||Number(len)>MAX_BODY))return fail(413,'payload_too_large');
   if(enc!==null&&enc!=='identity')return fail(415,'encoding_unsupported');
  }
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;
  try{subject=await verify(token);if(typeof subject!=='string'||!subject.trim()||subject.length>512||subject.includes('\0'))throw Error();}catch{return fail(401,'authentication_required');}
  try{
   let reviewBody=null;
   if(r.review){
    const raw=await request.text();if(raw.length>10000)return fail(400,'invalid_review');
    try{reviewBody=JSON.parse(raw);}catch{return fail(400,'invalid_review');}
    if(!reviewBody||typeof reviewBody!=='object'||Array.isArray(reviewBody))return fail(400,'invalid_review');
    if(reviewBody.status==='Validado')return fail(400,'photo_validation_required');
   }
   // Authoritative staff scope in the SAME transaction; no role from the client.
   const scoped=(s,fn)=>transaction(s,async q=>{
    const allowed=(await q('SELECT auditar_sst.cipa_staff_overview_v1($1::uuid) AS result',[r.company])).rows[0]?.result;
    if(allowed?.ok!==true)throw deny();
    return fn(q);
   });
   const translated=new URL(u);translated.pathname='/api/v1/companies/'+r.company+'/cipa/'+r.tail;
   const router=createCipaStaffRouter({verify:async t=>{if(t!==token)throw deny();return subject;},transaction:scoped});
   const forwardHeaders=new Headers(request.headers);forwardHeaders.delete('content-length');
   const result=await router(reviewBody===null?new Request(translated,request):new Request(translated,{method:request.method,headers:forwardHeaders,body:JSON.stringify(reviewBody)}));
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
  }catch(e){return e?.code==='42501'?fail(403,'forbidden'):fail(503,'central_unavailable');}
 };
}
