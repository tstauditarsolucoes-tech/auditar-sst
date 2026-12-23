// Original Central ADM queries and narrowly scoped client permission writes.
// Existing native company registration is admitted separately by exact route.
import {createCorrectionEvidenceRouter} from '../central_neon/correction-evidence-router.mjs';
import {createClientPanelMedia} from './client-panel-media-runtime.mjs';
const UUID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const reads=new Map([
 ['/api/v1/panels/admin/overview','SELECT auditar_sst.admin_overview() AS result'],
 ['/api/v1/panels/admin/business','SELECT auditar_sst.business_catalog() AS result'],
 ['/api/v1/panels/admin/client-users','SELECT auditar_sst.legacy_client_users() AS result'],
 ['/api/v1/panels/admin/pending','SELECT auditar_sst.original_admin_pending_v1() AS result'],
 ['/api/v1/panels/admin/archived','SELECT auditar_sst.original_panel_archived_v1() AS result'],
 ['/api/v1/panels/admin/stats','SELECT auditar_sst.legacy_portal_admin_stats() AS result']
]);
const evidence=new RegExp('^/api/v1/panels/admin/companies/('+UUID+')/findings/('+UUID+')/correction-evidence(?:/('+UUID+')/(before|after|review))?$');
export const adminEvidencePath=p=>evidence.test(p);
export const adminEvidenceBinary=p=>['before','after'].includes(evidence.exec(p)?.[4]);
const company=new RegExp('^/api/v1/panels/admin/companies/('+UUID+')$');
const edit=new RegExp('^/api/v1/device/companies/'+UUID+'$');
const archive=new RegExp('^/api/v1/panels/admin/companies/('+UUID+')/archive$');
const clientPermissionEdit=new RegExp('^/api/v1/panels/admin/client-users/('+UUID+')/permissions$');
const technician=new RegExp('^/api/v1/device/admin/technicians/'+UUID+'$');
export const CLIENT_PERMISSION_KEYS=['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas'];
const validPermissions=b=>b&&typeof b==='object'&&!Array.isArray(b)&&Object.keys(b).length===CLIENT_PERMISSION_KEYS.length&&CLIENT_PERMISSION_KEYS.every(k=>Object.hasOwn(b,k)&&typeof b[k]==='boolean');
const directory=new Set(['/api/v1/device/admin/company-directory','/api/v1/device/admin/users']);
export const adminPanelPath=p=>reads.has(p)||company.test(p)||clientPermissionEdit.test(p)||archive.test(p)||adminEvidencePath(p);
export const adminNativePath=p=>directory.has(p)||p==='/api/v1/device/companies'||edit.test(p)||technician.test(p);
export const adminJsonPut=p=>edit.test(p)||technician.test(p)||clientPermissionEdit.test(p)||archive.test(p);
export const adminRouteMethod=(p,requested='GET')=>adminEvidencePath(p)?(evidence.exec(p)?.[4]==='review'?'POST':'GET'):(clientPermissionEdit.test(p)||archive.test(p))?'PUT':technician.test(p)?(requested==='PUT'?'PUT':'GET'):adminPanelPath(p)||directory.has(p)?'GET':p==='/api/v1/device/companies'?'POST':edit.test(p)?'PUT':null;
export const validAdminQuery=u=>directory.has(u.pathname)?[...u.searchParams.keys()].every(k=>['limit','offset'].includes(k))&&['limit','offset'].every(k=>u.searchParams.getAll(k).length<=1):!u.search;
const fail=(status,error)=>Response.json({ok:false,error},{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
const result=(status,data)=>Response.json(data,{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
export async function requireAdminProfile(q,subject){
 const p=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
 if(p?.ok!==true||p.role!=='admin'||p.globalAdmin!==true)throw Object.assign(Error('forbidden'),{code:'42501'});
 const d=(await q('SELECT auditar_sst.device_session() AS result',[])).rows[0]?.result;
 if(d?.ok!==true||d.account!==subject||d.role!=='admin'||d.globalLegacyAccess!==true||typeof d.name!=='string')throw Object.assign(Error('forbidden'),{code:'42501'});
 return {role:'admin',name:d.name,globalAdmin:true};
}
export function createAdminPanelStage({verify,transaction,mediaOptions=null}){
 return async req=>{
  const u=new URL(req.url),m=company.exec(u.pathname),edit=clientPermissionEdit.exec(u.pathname),archiveMatch=archive.exec(u.pathname),evidenceMatch=evidence.exec(u.pathname),sql=reads.get(u.pathname);
  if(!m&&!sql&&!edit&&!archiveMatch&&!evidenceMatch)return null;
  if(req.method!==adminRouteMethod(u.pathname,req.method))return fail(405,'method_not_allowed');
  if(u.search||(req.method==='GET'&&req.body!==null))return fail(400,'invalid_request');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  try{
   if(evidenceMatch){
    // Only the exact administrative alias is admitted; the original router
    // still verifies company/finding/correction and enforces review rules.
    const scoped=(s,run)=>transaction(s,async q=>{
     if(s!==subject)throw Object.assign(Error('forbidden'),{code:'42501'});
     await requireAdminProfile(q,subject);
     return run(q);
    });
    const input={verify:async t=>t===token?subject:null,transaction:scoped};
    const target=new URL(u.pathname.replace('/api/v1/panels/admin/','/api/v1/'),u.origin);
    const forwarded=new Request(target,{method:req.method,headers:req.headers,...(req.body?{body:req.body,duplex:'half'}:{})});
    if(adminEvidenceBinary(u.pathname)){
     if(!mediaOptions)return fail(503,'media_unavailable');
     return createClientPanelMedia({...mediaOptions,...input})(forwarded,subject);
    }
    return createCorrectionEvidenceRouter(input)(forwarded);
   }
   return await transaction(subject,async q=>{
    await requireAdminProfile(q,subject);
    if(edit||archiveMatch){
     if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||req.body===null)return fail(400,'invalid_request');
     // Bound the raw stream before decoding; stage HTTP applies the same bound.
     const reader=req.body.getReader(),parts=[];let size=0,b;
     try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>4096){await reader.cancel();return fail(413,'payload_too_large');}parts.push(Buffer.from(value));}
      b=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(parts,size)));
     }catch{return fail(400,'invalid_request');}finally{reader.releaseLock();}
     if(archiveMatch){
      if(!b||typeof b!=='object'||Array.isArray(b)||Object.keys(b).length!==2||typeof b.archived!=='boolean'||typeof b.reason!=='string'||b.reason.length>1000||/[\x00-\x1f\x7f]/.test(b.reason))return fail(400,'invalid_request');
      const d=(await q('SELECT auditar_sst.original_panel_archive_change_v1($1::uuid,$2::boolean,$3::text) AS result',[archiveMatch[1],b.archived,b.reason.trim()])).rows[0]?.result;
      if(d?.ok!==true||d.archived!==b.archived||typeof d.changed!=='boolean')return fail(503,'admin_unavailable');
      return result(200,{ok:true,companyId:archiveMatch[1],archived:d.archived,changed:d.changed});
     }
     if(!validPermissions(b))return fail(400,'invalid_permissions');
     const d=(await q('SELECT auditar_sst.original_client_permissions_edit_v1($1::uuid,$2::jsonb) AS result',[edit[1],JSON.stringify(b)])).rows[0]?.result;
     if(d?.ok!==true||d.id!==edit[1]||!CLIENT_PERMISSION_KEYS.every(k=>d.clientPermissions?.[k]===b[k]))return fail(503,'admin_unavailable');
     return result(200,{ok:true,id:d.id,clientPermissions:Object.fromEntries(CLIENT_PERMISSION_KEYS.map(k=>[k,d.clientPermissions[k]]))});
    }
    const d=(await q(m?'SELECT auditar_sst.legacy_portal_catalog($1::uuid,true) AS result':sql,m?[m[1]]:[])).rows[0]?.result;
    if(m){
     if(d?.ok!==true||d.company?.id!==m[1]||!Array.isArray(d.company.nonConformities)||!Array.isArray(d.company.inspections))return fail(503,'admin_unavailable');
    }else if(u.pathname.endsWith('/client-users')){
     if(!Array.isArray(d)||d.length>500)return fail(503,'admin_unavailable');
    }else if(!d||typeof d!=='object'||Array.isArray(d)||d.ok===false)return fail(503,'admin_unavailable');
    return result(200,{ok:true,data:d});
   });
  }catch(e){return fail(e?.code==='42501'?403:e?.code==='P0002'?404:e?.code==='22023'?400:503,e?.code==='42501'?'forbidden':e?.code==='P0002'?'not_found':e?.code==='22023'?'invalid_request':'admin_unavailable');}
 };
}
