// Shared follow-up for the existing technical, management and client panels.
const route=/^\/api\/v1\/companies\/([0-9a-f-]+)\/followup$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(s,r)=>Response.json(r,{status:s,headers});
const fail=(s,error)=>json(s,{ok:false,error});
export function createCompanyFollowupRouter({verify,transaction}){
 return async req=>{
  const u=new URL(req.url),m=route.exec(u.pathname);
  if(!m)return null;
  if(!uuid.test(m[1]))return fail(400,'invalid_company');
  if(req.method!=='GET')return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const p={},keys=['from','to','site','classification','status','source','limit','offset'];
  for(const [k,v] of u.searchParams){
   if(!keys.includes(k)||Object.hasOwn(p,k)||!v.trim()||v.length>(k==='site'?500:80))return fail(400,'invalid_filters');
   p[k]=v;
  }
  for(const k of ['from','to'])if(p[k]!==undefined&&!/^\d{4}-\d{2}-\d{2}$/.test(p[k]))return fail(400,'invalid_filters');
  for(const k of ['limit','offset'])if(p[k]!==undefined){
   if(!/^\d{1,6}$/.test(p[k]))return fail(400,'invalid_filters');
   p[k]=Number(p[k]);
   if(k==='limit'?(p[k]<1||p[k]>200):p[k]>100000)return fail(400,'invalid_filters');
  }
  if(p.status!==undefined&&!['open','awaiting_validation','resolved','overdue'].includes(p.status))return fail(400,'invalid_filters');
  if(p.source!==undefined&&!['inspection','external_report'].includes(p.source))return fail(400,'invalid_filters');
  try{
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.company_followup_v1($1::uuid,$2::jsonb) AS result',[m[1],JSON.stringify(p)])).rows[0]?.result);
   if(r?.ok!==true||r.companyId!==m[1]||r.protocol!=='company-followup-v1'||!Array.isArray(r.items)||r.items.length>200||!Number.isSafeInteger(r.total)||r.total<0)return fail(503,'followup_unavailable');
   return json(200,r);
  }catch(e){
   const s=e?.code==='42501'?403:['22023','22P02','22007','22008'].includes(e?.code)?400:503;
   return fail(s,s===403?'forbidden':s===400?'invalid_filters':'followup_unavailable');
  }
 };
}
