// Operational agenda and worksite follow-up. Reuses existing SQL authorization.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const date=/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,3})?)?(Z|[+-]\d{2}:\d{2})$/;
const multi=/^\/api\/v1\/companies\/([^/]+)\/worksites(?:\/([^/]+)\/followup)?$/;
const site=/^\/api\/v1\/companies\/([^/]+)\/worksite-followup$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
async function readBody(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body)return null;
 if(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity')return null;
 const len=req.headers.get('content-length');
 if(len!==null&&(!/^\d+$/.test(len)||Number(len)>100000))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;
   if(n>100000){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  if(!n||(len!==null&&Number(len)!==n))return null;
  const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
  return p&&typeof p==='object'&&!Array.isArray(p)?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
const only=(p,keys)=>Object.keys(p).every(k=>keys.includes(k));
const text=(v,max,min=0)=>typeof v==='string'&&v.trim().length>=min&&v.length<=max;
const isUuid=v=>typeof v==='string'&&uuid.test(v);
const validDate=v=>typeof v==='string'&&date.test(v)&&Number.isFinite(Date.parse(v));
export function createOperationsRouter({verify,transaction}){
 if(typeof verify!=='function'||typeof transaction!=='function')throw new TypeError('operations configuration required');
 return async req=>{
  const u=new URL(req.url),m=site.exec(u.pathname),w=multi.exec(u.pathname),agenda=u.pathname==='/api/v1/operations/agenda';
  if(!m&&!w&&!agenda)return null;
  if(w&&(!isUuid(w[1])||(w[2]&&!/^[A-Za-z0-9_-]{1,120}$/.test(w[2]))))return fail(400,'invalid_scope');
  if(w&&!w[2]&&req.method!=='GET')return fail(405,'method_not_allowed');
  if(!['GET','POST'].includes(req.method))return fail(405,'method_not_allowed');
  if(m&&!isUuid(m[1]))return fail(400,'invalid_company');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const input=req.method==='POST'?await readBody(req):null;
  if(req.method==='POST'&&!input)return fail(400,'invalid_request');
  try{
   return await transaction(subject,async q=>{
    const profile=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
    if(profile?.ok!==true||!['admin','tecnico'].includes(profile.role))return fail(403,'forbidden');
    let sql,args,p;
    if(agenda){
     sql='SELECT auditar_sst.agenda_operate($1::jsonb) AS result';
     if(req.method==='GET'){
      const company=u.searchParams.getAll('companyId');
      if(company.length>1||(company.length===1&&!isUuid(company[0])))return fail(400,'invalid_company');
      p={operation:'list',...(company.length?{companyId:company[0]}:{})};
     }else if(input.operation==='create'){
      if(profile.role!=='admin')return fail(403,'forbidden');
      if(!only(input,['operation','companyId','technicianId','title','description','scheduledAt','dueAt','requestId'])||
       !isUuid(input.companyId)||!isUuid(input.technicianId)||!text(input.title,140,4)||!text(input.description??'',1800)||
       !validDate(input.scheduledAt)||((input.dueAt??'')!==''&&(!validDate(input.dueAt)||Date.parse(input.dueAt)<Date.parse(input.scheduledAt)))||
       typeof input.requestId!=='string'||!/^[A-Za-z0-9_-]{8,120}$/.test(input.requestId))return fail(400,'invalid_task');
      p=input;
     }else if(input.operation==='status'){
      if(!only(input,['operation','taskId','status','reason'])||!isUuid(input.taskId)||
       !['in_progress','blocked','done','cancelled'].includes(input.status)||!text(input.reason??'',500,['blocked','done'].includes(input.status)?5:0))return fail(400,'invalid_status');
      if(input.status==='cancelled'&&profile.role!=='admin')return fail(403,'forbidden');
      p=input;
     }else return fail(400,'invalid_operation');
     args=[JSON.stringify(p)];
    }else{
     sql=w?'SELECT auditar_sst.worksite_multi_v1($1::uuid,$2::jsonb) AS result':'SELECT auditar_sst.worksite_followup_operate($1::uuid,$2::jsonb) AS result';
     if(req.method==='GET')p={mode:'read'};
     else{
      const r=input.record;
      if(!only(input,['baseVersion','record'])||!Number.isSafeInteger(input.baseVersion)||input.baseVersion<0||
       !r||typeof r!=='object'||Array.isArray(r)||!['Planejamento','Fundação','Estrutura','Alvenaria','Instalações','Acabamento','Entrega','Outros'].includes(r.phase)||
       !['Não iniciada','Em andamento','Pausada','Concluída'].includes(r.status)||
       !Number.isInteger(r.progress)||r.progress<0||r.progress>100||!Array.isArray(r.log)||r.log.length>80||
       Buffer.byteLength(JSON.stringify(r))>80000)return fail(400,'invalid_worksite');
      p={mode:'save',baseVersion:input.baseVersion,record:r};
     }
     if(w){
      if(w[2])p={...p,worksiteId:w[2]};
      else{
       const after=u.searchParams.getAll('after'),limit=u.searchParams.getAll('limit');
       if(after.length>1||limit.length>1||! /^[A-Za-z0-9_-]{0,120}$/.test(after[0]??'')||! /^\d{1,3}$/.test(limit[0]??'50')||Number(limit[0]??50)<1||Number(limit[0]??50)>100)return fail(400,'invalid_pagination');
       p={mode:'list',after:after[0]??'',limit:Number(limit[0]??50)};
      }
     }
     args=[(w??m)[1],JSON.stringify(p)];
    }
    const result=(await q(sql,args)).rows[0]?.result;
    if(result?.ok===false&&result.code==='WORKSITE_CONFLICT')return json(409,{ok:false,error:'worksite_conflict',data:result});
    if(result?.ok!==true)return fail(503,'operations_unavailable');
    return json(200,{ok:true,data:result});
   });
  }catch(e){
   const c=e?.code;
   if(c==='42501')return fail(403,'forbidden');
   if(c==='P0002')return fail(404,'not_found');
   if(c==='23505'||c==='23514')return fail(409,'operation_conflict');
   if(['22023','22007','22008','22P02'].includes(c))return fail(400,'invalid_request');
   return fail(503,'operations_unavailable');
  }
 };
}
