// Read-only status lookup; independent of provider credentials or send flag.
const route=/^\/api\/v1\/companies\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/reports\/email\/history$/;
const reply=(status,data)=>Response.json(data,{status,headers:{'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'}});
const bad=(status,code)=>reply(status,{ok:false,code});
const str=(x,n)=>typeof x==='string'&&x.length<=n;
const date=x=>str(x,64)&&Number.isFinite(Date.parse(x));
export function createOriginalReportEmailHistoryRouter({enabled=false,origin,verify,transaction}={}){
 return async req=>{
  const u=new URL(req.url),m=route.exec(u.pathname);
  if(!m)return null;
  if(!enabled||typeof origin!=='string'||!origin.startsWith('https://')||typeof verify!=='function'||typeof transaction!=='function')return bad(503,'EMAIL_HISTORY_NOT_CONFIGURED');
  if(u.origin!==origin||(req.headers.has('origin')&&req.headers.get('origin')!==origin))return bad(403,'ACCESS_DENIED');
  if(req.method!=='GET'||u.search||req.body)return bad(405,'INVALID_REQUEST');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return bad(401,'AUTH_REQUIRED');
  let subject;try{subject=await verify(token);}catch{return bad(401,'AUTH_REQUIRED');}
  if(!str(subject,512)||!subject.trim())return bad(401,'AUTH_REQUIRED');
  try{
   const result=await transaction(subject,async q=>{
    const p=(await q('SELECT auditar_sst.device_session() AS result',[])).rows[0]?.result;
    if(p?.ok!==true||p.account!==subject||!['admin','tecnico'].includes(p.role)||!Array.isArray(p.companies)||!p.companies.some(c=>c.id===m[1]&&['technician','auditar_admin'].includes(c.role)))throw Object.assign(Error('scope'),{code:'42501'});
    return (await q('SELECT auditar_sst.original_report_email_history_v1($1::uuid) AS result',[m[1]])).rows[0]?.result;
   });
   if(result?.ok!==true||result.companyId!==m[1]||!Array.isArray(result.items)||result.items.length>50)return bad(503,'EMAIL_HISTORY_UNAVAILABLE');
   const items=[];
   for(const x of result.items){
    if(!x||!str(x.requestId,100)||!str(x.inspectionId,120)||!str(x.to,254)||!str(x.cc,254)||!str(x.fileName,164)||!['SENDING','SENT','UNKNOWN'].includes(x.status)||!date(x.createdAt)||(x.finishedAt!==null&&!date(x.finishedAt)))return bad(503,'EMAIL_HISTORY_UNAVAILABLE');
    items.push({requestId:x.requestId,inspectionId:x.inspectionId,to:x.to,cc:x.cc,fileName:x.fileName,status:x.status,createdAt:x.createdAt,finishedAt:x.finishedAt});
   }
   return reply(200,{ok:true,companyId:m[1],items});
  }catch(e){return bad(e?.code==='42501'?403:503,e?.code==='42501'?'ACCESS_DENIED':'EMAIL_HISTORY_UNAVAILABLE');}
 };
}
