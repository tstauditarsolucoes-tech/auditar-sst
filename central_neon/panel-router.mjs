// Read-only panel routes using existing SST SQL functions and verified JWT.
// No writes, EPI, or CIPA changes. No mock numbers returned.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const clientPath=/^\/api\/v1\/panels\/client\/companies(?:\/([^/]+))?$/;
const companyPath=/^\/api\/v1\/panels\/companies\/([^/]+)\/overview$/;
const adminRoutes={
 '/api/v1/panels/admin/overview':'SELECT auditar_sst.admin_overview() AS result',
 '/api/v1/panels/admin/business':'SELECT auditar_sst.business_catalog() AS result',
 '/api/v1/panels/admin/supervision':'SELECT auditar_sst.technician_supervision($1::integer,$2::integer) AS result'
};
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
function integer(url,key,defaultValue,max){
 const all=url.searchParams.getAll(key);
 if(all.length===0)return defaultValue;
 if(all.length!==1||!/^\d{1,3}$/.test(all[0])||Number(all[0])<1||Number(all[0])>max)return null;
 return Number(all[0]);
}
export function createPanelRouter({verify,transaction}){
 if(typeof verify!=='function'||typeof transaction!=='function')throw TypeError('panel configuration required');
 return async request=>{
  const url=new URL(request.url),m=companyPath.exec(url.pathname),client=clientPath.exec(url.pathname),admin=Object.hasOwn(adminRoutes,url.pathname);
  if(!m&&!admin&&!client)return null;
  if(request.method!=='GET')return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  if((m&&!uuid.test(m[1]))||(client?.[1]&&!uuid.test(client[1])))return fail(400,'invalid_company');
  const days=integer(url,'days',30,90),limit=integer(url,'limit',50,200);
  if(url.pathname.endsWith('/supervision')&&(days===null||limit===null))return fail(400,'invalid_filters');
  try{
   return await transaction(subject,async q=>{
    const p=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
    if(p?.ok!==true||!['admin','tecnico','cliente'].includes(p.role))return fail(403,'forbidden');
    if(admin&&(p.role!=='admin'||p.globalAdmin!==true))return fail(403,'forbidden');
    if(client){
     if(p.role!=='cliente')return fail(403,'forbidden');
     const result=(await q('SELECT auditar_sst.client_panel_catalog_v1($1::uuid) AS result',[client[1]??null])).rows[0]?.result;
     if(result?.ok!==true||result.protocol!=='client-panel-v1'||(client[1]?result.company?.id!==client[1]:!Array.isArray(result.companies)))return fail(503,'panel_unavailable');
     return json(200,result);
    }
    const sql=m?'SELECT auditar_sst.portal_overview($1::uuid) AS result':adminRoutes[url.pathname];
    const args=m?[m[1]]:url.pathname.endsWith('/supervision')?[days,limit]:[];
    const result=(await q(sql,args)).rows[0]?.result;
    if(!result||typeof result!=='object'||Array.isArray(result)||result.ok===false)return fail(503,'panel_unavailable');
    return json(200,{ok:true,data:result});
   });
  }catch(e){return fail(e?.code==='42501'?403:503,e?.code==='42501'?'forbidden':'panel_unavailable');}
 };
}
