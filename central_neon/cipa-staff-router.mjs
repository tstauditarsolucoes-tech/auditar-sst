// Technical CIPA overview only. Never read voter credentials or individual votes.
const path=/^\/api\/v1\/companies\/([^/]+)\/cipa\/overview$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
export function createCipaStaffRouter({verify,transaction}){
 return async req=>{
  const m=path.exec(new URL(req.url).pathname);if(!m)return null;
  if(!uuid.test(m[1]))return fail(400,'invalid_company');
  if(req.method!=='GET')return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  try{
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_staff_overview_v1($1::uuid) AS result',[m[1]])).rows[0]?.result);
   if(r?.ok!==true||!Array.isArray(r.elections)||!Array.isArray(r.mandateLinks)||r.elections.length>100||r.mandateLinks.length>100)return fail(503,'central_unavailable');
   return json(200,{ok:true,elections:r.elections,mandateLinks:r.mandateLinks,limit:100,source:'existing_neon_records'});
  }catch(e){return fail(e?.code==='42501'?403:503,e?.code==='42501'?'forbidden':'central_unavailable');}
 };
}
