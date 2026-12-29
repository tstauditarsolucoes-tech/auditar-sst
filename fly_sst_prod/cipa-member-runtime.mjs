// Minha CIPA member area in the Fly homologation (QA only, 20261228).
// The member signs in with their own Neon Auth account through the existing
// member login. Every request here re-reads, in the SAME transaction, the
// member's own scope (cipa_member_portal_reminders_v1) and admits only their
// company, mandate, own profile and the items assigned to them, as the hosted
// Neon pilot did with fixed fixtures. The original router and SQL decide the rest.
import {createCipaStaffRouter} from '../central_neon/cipa-staff-router.mjs';
import {createCipaMemberRouter} from '../central_neon/cipa-member-router.mjs';
export const CIPA_MEMBER_DASHBOARD='/api/v1/cipa/member/dashboard';
const QA_APP='auditar-sst-qa';
const U='[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}';
const base='^/api/v1/companies/('+U+')/cipa/';
const patterns={
 meeting:new RegExp(base+'meetings/('+U+')/(attendance(?:/('+U+'))?|minutes(?:/validate)?|attendance-validator/confirm-held)$'),
 publication:new RegExp(base+'meetings/('+U+')/minutes-publication(?:/(share|pdf|receipt|ack|signature|sign|signatures))?$'),
 activity:new RegExp(base+'mandates/('+U+')/(inspection-schedules|work-actions)/('+U+')/(submit|progress)$'),
 recommendation:new RegExp(base+'observations/('+U+')/recommendation(?:/(ack|submit))?$'),
 profilePhoto:new RegExp(base+'mandates/('+U+')/members/('+U+')/profile-photo(?:/(remove))?$'),
 correctionPhoto:new RegExp(base+'observations/('+U+')/corrections/('+U+')/photos(?:/(before|after))?$')
};
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const fail=(status,error)=>Response.json({ok:false,error},{status,headers});
const deny=()=>Object.assign(Error('forbidden'),{code:'42501'});
function route(path){
 if(path===CIPA_MEMBER_DASHBOARD)return {kind:'dashboard',methods:['GET']};
 if(typeof path!=='string')return null;
 for(const [kind,re] of Object.entries(patterns)){
  const m=re.exec(path);if(!m)continue;
  let methods;
  if(kind==='meeting')methods=m[3]==='attendance'?['GET']:m[3].startsWith('attendance/')?['PUT']:m[3]==='minutes'?['GET','PUT']:['POST'];
  else if(kind==='publication')methods=m[3]==='share'?['PUT']:['ack','sign'].includes(m[3])?['POST']:['GET'];
  else if(kind==='activity'){if(m[5]!==(m[3]==='inspection-schedules'?'submit':'progress'))return null;methods=['PUT'];}
  else if(kind==='recommendation')methods=m[3]?['POST']:['GET'];
  else if(kind==='profilePhoto')methods=m[4]?['POST']:['GET','PUT'];
  else methods=m[4]?['GET']:['GET','PUT'];
  return {kind,m,methods,company:m[1]};
 }
 return null;
}
export const cipaMemberPath=path=>route(path)!==null;
// Method admitted by the public stage for a member path, or null.
export function cipaMemberRouteMethod(path,requestedMethod){
 const r=route(path);
 if(!r)return null;
 return r.methods.includes(requestedMethod)?requestedMethod:r.methods[0];
}
export function cipaMemberBodyLimit(path){
 const r=route(path);
 return r?.kind==='correctionPhoto'?2800000:r?.kind==='profilePhoto'?350000:32000;
}
// Binary responses: the minutes PDF and one correction photo.
export function cipaMemberBinary(path){
 const r=route(path);
 return r?.kind==='publication'&&r.m[3]==='pdf'||r?.kind==='correctionPhoto'&&!!r.m[4];
}
export function cipaMemberConfiguration(env,app){
 const flag=env.SST_CIPA_MEMBER_QA,write=env.SST_CIPA_MEMBER_WRITE_QA;
 if(flag===undefined&&write===undefined)return null;
 if(flag!=='true'||app!==QA_APP||env.FLY_APP_NAME!==QA_APP||env.SST_ENVIRONMENT!=='homologacao'||(write!==undefined&&write!=='true'))throw Error('cipa_member_not_configured');
 return {allowWrite:write==='true'};
}
const assigned=(list,id,p,extra=()=>true)=>Array.isArray(list)&&list.some(x=>x&&x.id===id&&x.companyId===p.companyId&&x.mandateId===p.mandateId&&x.assignedMemberId===p.memberId&&extra(x));
// The member's own scope for one route, from the dashboard read in this transaction.
function inScope(r,view){
 const p=view?.profile;
 if(view?.ok!==true||view.memberOnly!==true||!p||p.profileReady!==true||p.companyId!==r.company)return false;
 const m=r.m;
 if(r.kind==='profilePhoto')return m[2]===p.mandateId&&m[3]===p.memberId;
 if(r.kind==='activity')return m[2]===p.mandateId&&assigned(view[m[3]==='inspection-schedules'?'scheduledInspections':'actions'],m[4],p);
 if(r.kind==='recommendation'||r.kind==='correctionPhoto')return assigned(view.observations,m[2],p,x=>x.hasScheduledRecommendation===true);
 if(r.kind==='meeting')return assigned(view.meetings,m[2],p,x=>x.canValidate===true);
 if(r.kind==='publication'){
  const mode=m[3];
  return assigned(view.documents,m[2],p,x=>x.canExport===true&&(mode==='share'||mode==='signatures'?x.canManageShare===true:
   ['receipt','ack','signature','sign'].includes(mode)?x.shared===true:x.shared===true||x.canManageShare===true));
 }
 return false;
}
export function createFlyCipaMember({verify,transaction,origin,allowWrite=false}){
 if(typeof verify!=='function'||typeof transaction!=='function'||typeof origin!=='string')throw TypeError('cipa member configuration required');
 return async request=>{
  const u=new URL(request.url),r=route(u.pathname);
  if(!r)return null;
  if(u.origin!==origin||u.search||u.hash||request.headers.has('origin')&&request.headers.get('origin')!==origin)return fail(403,'forbidden');
  if(!r.methods.includes(request.method))return fail(405,'method_not_allowed');
  if(request.method!=='GET'&&!allowWrite)return fail(503,'write_disabled');
  if(request.method==='GET'&&request.body!==null)return fail(400,'invalid_request');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;
  try{subject=await verify(token);if(typeof subject!=='string'||!subject.trim()||subject.length>512||subject.includes('\0'))throw Error();}catch{return fail(401,'authentication_required');}
  const verified=async t=>{if(t!==token)throw deny();return subject;};
  try{
   let result;
   if(r.kind==='dashboard'){
    // Same member router as the login; never a login here.
    result=await createCipaMemberRouter({verify:verified,login:async()=>null,transaction,limitLogin:async()=>false})(request);
   }else{
    const scoped=(s,fn)=>transaction(s,async q=>{
     const view=(await q('SELECT auditar_sst.cipa_member_portal_reminders_v1() AS result',[])).rows[0]?.result;
     if(!inScope(r,view))throw deny();
     // Existing SQL rechecks assignment, revision, transitions and stored hashes.
     return fn(q);
    });
    result=await createCipaStaffRouter({verify:verified,transaction:scoped})(request);
   }
   if(!result)return fail(404,'not_found');
   const safe=new Headers(result.headers);for(const [k,v] of Object.entries(headers))safe.set(k,v);
   return new Response(result.body,{status:result.status,headers:safe});
  }catch(e){return e?.code==='42501'?fail(403,'forbidden'):fail(503,'central_unavailable');}
 };
}
