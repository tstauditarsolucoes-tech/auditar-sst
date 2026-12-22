// Restricted production stage: reuse existing central routers and original
// individual-client protocol. No admin, registration, reviews, group portals,
// or mail delivery in this stage. Evidence bytes have a separate gate.
import {createPanelRouter} from '../central_neon/panel-router.mjs';
import {createCompanyFollowupRouter} from '../central_neon/company-followup-router.mjs';
import {createFindingActionRouter} from '../central_neon/finding-action-router.mjs';
import {createTreatmentRouter} from '../central_neon/treatment-router.mjs';
import {createNotificationsRouter} from '../central_neon/notifications-router.mjs';
import {createClientPanelMedia,clientMediaIsPath,clientMediaRouteMethod} from './client-panel-media-runtime.mjs';
import {createCorrectionEvidenceRouter} from '../central_neon/correction-evidence-router.mjs';
const id='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const paths=[
 ['^/api/v1/panels/client/companies(?:/'+id+')?$', ['GET'],'panel'],
 ['^/api/v1/companies/'+id+'/followup$', ['GET'],'followup'],
 ['^/api/v1/companies/'+id+'/findings/'+id+'/action$', ['GET'],'action'],
 ['^/api/v1/companies/'+id+'/treatments/topics$', ['GET'],'treatment'],
 ['^/api/v1/companies/'+id+'/treatments/(?:GERAL|'+id+')/events$', ['GET','POST'],'treatment'],
 ['^/api/v1/companies/'+id+'/findings/'+id+'/corrections$', ['POST'],'treatment'],
 ['^/api/v1/companies/'+id+'/findings/'+id+'/correction-evidence$', ['GET'],'evidence'],
 ['^/api/v1/companies/'+id+'/notifications/preferences$', ['GET','POST'],'notifications']
].map(([pattern,methods,router])=>({pattern:new RegExp(pattern),methods,router}));
const companyScope=new RegExp('^/api/v1/(?:panels/client/)?companies/('+id+')(?:/|$)');
const match=path=>paths.find(p=>p.pattern.test(path));
export const clientPanelRouteMethod=(path,method,allowMedia=false)=>{if(allowMedia&&clientMediaIsPath(path))return clientMediaRouteMethod(path,method);const p=match(path);return p?(p.methods.includes(method)?method:p.methods[0]):null;};
export const clientPanelIsPath=(path,allowMedia=false)=>!!match(path)||allowMedia&&clientMediaIsPath(path);
export const clientPanelBodyLimit=path=>clientMediaIsPath(path)?1410000:match(path)?.router==='notifications'?4096:32768;
export const validClientPanelQuery=u=>match(u.pathname)?.router==='followup'||!u.search;
const fail=(status,error)=>Response.json({ok:false,error},{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export function createClientPanelStage({verify,transaction,mediaOptions=null}){
 if(typeof verify!=='function'||typeof transaction!=='function')throw TypeError('client_panel_configuration_required');
 return async req=>{
  const u=new URL(req.url),path=match(u.pathname),media=mediaOptions!==null&&clientMediaIsPath(u.pathname);
  if(!path&&!media)return null;
  if(media?clientMediaRouteMethod(u.pathname,req.method)!==req.method:!path.methods.includes(req.method))return fail(405,'method_not_allowed');
  if(!validClientPanelQuery(u))return fail(400,'invalid_request');
  // Shared endpoint routers retain their existing database-enforced company,
  // publication, role and permission rules. For the first stage admit only
  // an active individual client to these endpoints; technical/admin stages
  // are deliberately gated separately.
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  try{
   // Enforce role again inside the same DB transaction as each original
   // operation, not in a separate, potentially stale authorization check.
   const scoped=(s,run)=>transaction(s,async q=>{
    if(s!==subject)throw Object.assign(Error('forbidden'),{code:'42501'});
    const p=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
    if(p?.ok!==true||p.role!=='cliente')throw Object.assign(Error('forbidden'),{code:'42501'});
    const company=companyScope.exec(u.pathname)?.[1];
    if(company){
     const visible=(await q('SELECT auditar_sst.client_panel_visible_v1($1::uuid) AS result',[company])).rows[0]?.result;
     if(visible!==true)throw Object.assign(Error('forbidden'),{code:'42501'});
    }
    return run(q);
   });
   const scopedInput={verify:async t=>t===token?subject:null,transaction:scoped};
   if(media)return createClientPanelMedia({...mediaOptions,...scopedInput})(req,subject);
   const routers={panel:createPanelRouter,followup:createCompanyFollowupRouter,action:createFindingActionRouter,treatment:createTreatmentRouter,notifications:createNotificationsRouter,evidence:createCorrectionEvidenceRouter};
   return await routers[path.router](scopedInput)(req)??fail(404,'not_found');
  }catch(e){return fail(e?.code==='42501'?403:503,e?.code==='42501'?'forbidden':'panel_unavailable');}
 };
}
