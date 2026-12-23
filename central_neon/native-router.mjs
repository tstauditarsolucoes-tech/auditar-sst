// Auditar SST native API integration module. Mount alongside existing routes.
// No environment secrets here. Requires verified JWT, rate limiter, and
// transaction(subject, callback) which sets auditar.subject locally per tx.
import {createHash} from 'node:crypto';
import {deviceLogin,deviceProfile} from './device-auth.mjs';
import {syncEpochGate,hasDuplicateChanges} from './sync_epoch.mjs';
import {createPostgresMediaRoute} from './private-media-postgres.mjs';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const epoch=/^[A-Za-z0-9_-]{16,100}$/;
const route=/^\/api\/v1\/companies\/([^/]+)\/sync\/(pull|push|publish-inspection|publication-preview)$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const error=(status,code)=>json(status,{ok:false,error:code});
async function readJson(request,max){
 const len=request.headers.get('content-length');
 if(len!==null&&(!/^\d+$/.test(len)||Number(len)>max))return null;
 if(request.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!request.body)return null;
 if(request.headers.has('content-encoding')&&request.headers.get('content-encoding')!=='identity')return null;
 const reader=request.body.getReader(),chunks=[];let n=0;
 try{
  while(true){
   const {done,value}=await reader.read();if(done)break;
   n+=value.byteLength;
   if(n>max){await reader.cancel();return null;}
   chunks.push(Buffer.from(value));
  }
  if(n===0||(len!==null&&Number(len)!==n))return null;
  const raw=Buffer.concat(chunks,n);
  const body=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(raw));
  return {body,raw};
 }catch{return null;}finally{reader.releaseLock();}
}
function validPush(b,c,allowWebSync=false){
 if(!b||typeof b!=='object'||Array.isArray(b)||!uuid.test(b.operation_id??'')||
  typeof b.deviceId!=='string'||!b.deviceId.trim()||b.deviceId.length>200||
  !(['android','windows'].includes(b.platform)||(allowWebSync===true&&b.platform==='web'))||!Array.isArray(b.changes)||
  b.changes.length<1||b.changes.length>250)return false;
 const validVersion=v=>Number.isSafeInteger(v)&&v>=0;
 if(!b.changes.every(x=>x&&typeof x==='object'&&!Array.isArray(x)&&typeof x.table==='string'&&
  typeof x.id==='string'&&x.id.trim()&&x.id.length<=200&&x.companyId===c&&
  typeof x.deleted==='boolean'&&validVersion(x.localVersion)&&validVersion(x.baseServerVersion)&&
  (x.deleted?x.payload==null:(x.payload&&typeof x.payload==='object'&&!Array.isArray(x.payload)))))return false;
 return !hasDuplicateChanges(b.changes);
}
function validPublication(b){
 const obj=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
 const keys=(v,allowed)=>Object.keys(v).every(k=>allowed.includes(k));
 const str=(v,max,min=0)=>typeof v==='string'&&v.length<=max&&v.trim().length>=min;
 const id=v=>str(v,200,1)&&v.trim()===v;
 const version=v=>Number.isSafeInteger(v)&&v>0;
 const timestamp=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,3})?)?(Z|[+-]\d{2}:\d{2})$/.test(v)&&Number.isFinite(Date.parse(v));
 if(!obj(b)||!keys(b,['recordId','serverVersion','inspection','findings','operation_id'])||
  !id(b.recordId)||!version(b.serverVersion)||typeof b.operation_id!=='string'||!uuid.test(b.operation_id)||
  !obj(b.inspection)||!keys(b.inspection,['title','site','inspectedAt'])||
  !str(b.inspection.title,500,1)||!str(b.inspection.site??'',500)||!timestamp(b.inspection.inspectedAt)||
  !Array.isArray(b.findings)||b.findings.length>100)return false;
 const seen=new Set();
 return b.findings.every(f=>obj(f)&&keys(f,['recordId','serverVersion','title','description','recommendation','priority','dueAt'])&&
  id(f.recordId)&&!seen.has(f.recordId)&&seen.add(f.recordId)&&version(f.serverVersion)&&
  str(f.title,500,1)&&str(f.description,12000,1)&&str(f.recommendation??'',12000)&&
  ['low','medium','high','critical'].includes(f.priority)&&((f.dueAt??'')===''||timestamp(f.dueAt)));
}
export function createNativeRouter({verify,login,transaction,limitLogin,syncEpoch,allowWebSync=false,allowCompanyCreate=false,allowUserRead=false,allowRegistrationWrite=false,allowWebCompanyEnrollment=false,allowPublicationPreview=false}){
 if(allowWebCompanyEnrollment&&(!allowWebSync||!allowCompanyCreate||!allowRegistrationWrite))throw new TypeError('Web enrollment configuration required');
 if(typeof verify!=='function'||typeof login!=='function'||typeof transaction!=='function'||
  typeof limitLogin!=='function'||!epoch.test(syncEpoch??''))throw new TypeError('native API configuration required');
 const media=createPostgresMediaRoute({verify,transaction,syncEpoch});
 const call=(subject,sql,args)=>transaction(subject,async q=>(await q(sql,args)).rows[0]?.result);
 return async function handle(request){
  const u=new URL(request.url),p=u.pathname,m=route.exec(p);
  if(/^\/api\/v1\/companies\/[^/]+\/media\//.test(p))return media(request);
  const loginPath=p==='/api/v1/auth/device-login',profilePath=p==='/api/v1/device/session',capPath=p==='/api/v1/sync/capabilities',createCompanyPath=p==='/api/v1/device/companies',userPath=p==='/api/v1/device/admin/users';
  const editCompany=/^\/api\/v1\/device\/companies\/([0-9a-f-]+)$/.exec(p);
  const prepareTech=p==='/api/v1/device/admin/technicians';
  const editTech=/^\/api\/v1\/device\/admin\/technicians\/([0-9a-f-]+)$/.exec(p);
  const prepareEmail=p==='/api/v1/device/admin/technicians/by-email';
  const detailTech=editTech&&request.method==='GET';
  const companyDirectory=p==='/api/v1/device/admin/company-directory';
  const companyStatus=/^\/api\/v1\/device\/admin\/company-directory\/([0-9a-f-]+)\/status$/.exec(p);
  const invitePath=p==='/api/v1/device/admin/technician-invites';
  const inviteAction=/^\/api\/v1\/device\/admin\/technician-invites\/([0-9a-f-]+)$/.exec(p);
  const inviteRead=invitePath&&request.method==='GET';
  const registrationWrite=Boolean(editCompany||prepareTech||prepareEmail||editTech||companyDirectory||companyStatus||invitePath||inviteAction);
  // Preserve unrelated portal and legacy handlers.
  if(!m&&!loginPath&&!profilePath&&!capPath&&!createCompanyPath&&!userPath&&!registrationWrite)return null;
  if(m?.[2]==='publication-preview'&&allowPublicationPreview!==true)return error(503,'publication_preview_disabled');
  if(registrationWrite&&!allowRegistrationWrite)return error(503,'registration_write_disabled');
  if(userPath&&!allowUserRead)return error(503,'user_read_disabled');
  if(createCompanyPath&&!allowCompanyCreate)return error(503,'company_create_disabled');
  if(request.method!==(detailTech||companyDirectory||inviteRead?'GET':editCompany||editTech||companyStatus?'PUT':(loginPath||createCompanyPath||prepareTech||prepareEmail||invitePath||inviteAction||['push','publish-inspection','publication-preview'].includes(m?.[2]))?'POST':'GET'))return error(405,'method_not_allowed');
  try{
   if(loginPath){
    const input=await readJson(request,8192);
    if(!input)return error(400,'invalid_credentials');
    // A shared, durable rate limiter must derive trusted client identity
    // server-side. Never trust a raw user-supplied forwarded-for value.
    if(await limitLogin({request,email:typeof input.body?.email==='string'?input.body.email.trim().toLowerCase().slice(0,254):''})!==true)return error(429,'too_many_attempts');
    const res=await deviceLogin({body:input.body,login,verify,transaction,syncEpoch});
    return json(res.status,res.data);
   }
   const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(request.headers.get('authorization')??'')?.[1];
   if(!token||token.length>8192)return error(401,'authentication_required');
   let subject;try{subject=await verify(token);}catch{return error(401,'authentication_required');}
   if(typeof subject!=='string'||!subject.trim()||subject.length>512)return error(401,'authentication_required');
   const profile=await deviceProfile({subject,transaction,syncEpoch});
   if(profile.status!==200||profilePath)return json(profile.status,profile.data);
   if(registrationWrite){
    if(profile.data.profile.role!=='admin'||profile.data.profile.globalLegacyAccess!==true)return error(403,'forbidden');
    if(companyDirectory||inviteRead){
     if([...u.searchParams.keys()].some(k=>!['limit','offset'].includes(k))||['limit','offset'].some(k=>u.searchParams.getAll(k).length>1))return error(400,'invalid_query');
     const limit=u.searchParams.get('limit')??'50',offset=u.searchParams.get('offset')??'0';
     if(!/^\d{1,3}$/.test(limit)||Number(limit)<1||Number(limit)>100||!/^\d{1,6}$/.test(offset)||Number(offset)>100000)return error(400,'invalid_query');
     const result=await call(subject,inviteRead?'SELECT auditar_sst.original_technician_invites_v1($1::integer,$2::integer) AS result':'SELECT auditar_sst.original_company_directory_v1($1::integer,$2::integer) AS result',[Number(limit),Number(offset)]);
     return result?.ok===true?json(200,result):error(503,'central_unavailable');
    }
    if(u.search)return error(400,'invalid_request');
    if(detailTech){
     if(!uuid.test(editTech[1]))return error(400,'invalid_registration');
     const result=await call(subject,'SELECT auditar_sst.original_technician_detail_v1($1::uuid) AS result',[editTech[1]]);
     return result?.ok===true?json(200,result):error(503,'central_unavailable');
    }
    const input=await readJson(request,16384),b=input?.body;
    const exact=keys=>b&&typeof b==='object'&&!Array.isArray(b)&&Object.keys(b).length===keys.length&&keys.every(k=>Object.hasOwn(b,k));
    const nameOk=(v,min)=>typeof v==='string'&&v===v.trim()&&v.length>=min&&v.length<=200&&!/[\x00-\x1f\x7f]/.test(v);
    const companiesOk=v=>Array.isArray(v)&&v.length>=1&&v.length<=100&&v.every(x=>typeof x==='string'&&uuid.test(x))&&new Set(v).size===v.length;
    let result;
    if(inviteAction){
     if(!uuid.test(inviteAction[1])||!exact(['action'])||!['complete','cancel'].includes(b.action))return error(400,'invalid_invitation');
     result=await call(subject,'SELECT auditar_sst.original_technician_invite_finish_v1($1::uuid,$2) AS result',[inviteAction[1],b.action]);
    }else if(invitePath){
     if(!exact(['email','name','companyIds'])||typeof b.email!=='string'||b.email.length>254||b.email!==b.email.trim().toLowerCase()||!/^[^\s@\x00-\x1f\x7f]+@[^\s@\x00-\x1f\x7f]+\.[^\s@\x00-\x1f\x7f]+$/.test(b.email)||!nameOk(b.name,3)||!companiesOk(b.companyIds))return error(400,'invalid_invitation');
     result=await call(subject,'SELECT auditar_sst.original_technician_invite_v1($1,$2,$3::uuid[]) AS result',[b.email,b.name,b.companyIds]);
    }else if(companyStatus){
     if(!uuid.test(companyStatus[1])||!exact(['active'])||typeof b.active!=='boolean')return error(400,'invalid_company_status');
     result=await call(subject,'SELECT auditar_sst.original_company_set_active_v1($1::uuid,$2::boolean) AS result',[companyStatus[1],b.active]);
    }else if(editCompany){
     if(!uuid.test(editCompany[1])||!exact(['name','cnpj','city','uf'])||!nameOk(b.name,1)||
       (b.cnpj!==null&&(typeof b.cnpj!=='string'||!/^\d{14}$/.test(b.cnpj)))||
       (b.city!==null&&(!nameOk(b.city,1)||b.city.length>120))||
       (b.uf!==null&&!['AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO'].includes(b.uf)))return error(400,'invalid_company');
     result=await call(subject,'SELECT auditar_sst.original_company_edit_v1($1::uuid,$2,$3,$4,$5) AS result',[editCompany[1],b.name,b.cnpj,b.city,b.uf]);
    }else if(prepareEmail){
     if(!exact(['email','name','companyIds'])||typeof b.email!=='string'||b.email.length>254||b.email!==b.email.trim().toLowerCase()||!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(b.email)||!nameOk(b.name,3)||!companiesOk(b.companyIds))return error(400,'invalid_registration');
     result=await call(subject,'SELECT auditar_sst.original_technician_prepare_email_v1($1,$2,$3::uuid[]) AS result',[b.email,b.name,b.companyIds]);
    }else if(prepareTech){
     if(!exact(['subject','legacyId','name','companyIds'])||typeof b.subject!=='string'||!uuid.test(b.subject)||typeof b.legacyId!=='string'||!/^[A-Za-z0-9_-]{1,80}$/.test(b.legacyId)||!nameOk(b.name,3)||!companiesOk(b.companyIds))return error(400,'invalid_registration');
     result=await call(subject,'SELECT auditar_sst.original_technician_prepare_v1($1::uuid,$2,$3,$4::uuid[]) AS result',[b.subject,b.legacyId,b.name,b.companyIds]);
    }else{
     if(!uuid.test(editTech[1])||!exact(['name','companyIds','active'])||!nameOk(b.name,3)||!companiesOk(b.companyIds)||typeof b.active!=='boolean')return error(400,'invalid_registration');
     result=await call(subject,'SELECT auditar_sst.original_technician_edit_v1($1::uuid,$2,$3::uuid[],$4::boolean) AS result',[editTech[1],b.name,b.companyIds,b.active]);
    }
    return result?.ok===true?json(200,result):error(503,'central_unavailable');
   }
   if(userPath){
    if(profile.data.profile.role!=='admin'||profile.data.profile.globalLegacyAccess!==true)return error(403,'forbidden');
    if([...u.searchParams.keys()].some(k=>!['limit','offset'].includes(k))||['limit','offset'].some(k=>u.searchParams.getAll(k).length>1))return error(400,'invalid_query');
    const limit=u.searchParams.get('limit')??'50',offset=u.searchParams.get('offset')??'0';
    if(!/^\d{1,3}$/.test(limit)||Number(limit)<1||Number(limit)>100||!/^\d{1,6}$/.test(offset)||Number(offset)>100000)return error(400,'invalid_query');
    const rows=await call(subject,'SELECT auditar_sst.admin_users($1::integer,$2::integer) AS result',[Number(limit),Number(offset)]);
    if(!Array.isArray(rows)||rows.length>Number(limit)||rows.some(x=>!x||!uuid.test(x.id??'')||typeof x.name!=='string'||typeof x.active!=='boolean'||typeof x.legacy_active!=='boolean'||(x.role!==null&&!['admin','tecnico','cliente'].includes(x.role))||(x.all_companies!==null&&typeof x.all_companies!=='boolean')))return error(503,'central_unavailable');
    return json(200,{ok:true,items:rows.map(x=>({id:x.id,name:x.name,active:x.active,role:x.role,legacyActive:x.legacy_active,allCompanies:x.all_companies===true})),limit:Number(limit),offset:Number(offset),readOnly:true});
   }
   if(createCompanyPath){
    if(u.search)return error(400,'invalid_request');
    if(profile.data.profile.role!=='admin'||profile.data.profile.globalLegacyAccess!==true)return error(403,'forbidden');
    const input=await readJson(request,4096),b=input?.body;
    if(!b||typeof b!=='object'||Array.isArray(b)||![3,5].includes(Object.keys(b).length)||
       !['legacyId','name','cnpj'].every(k=>Object.hasOwn(b,k))||
       !Object.keys(b).every(k=>['legacyId','name','cnpj','city','uf'].includes(k))||
       (Object.keys(b).length===5&&(!Object.hasOwn(b,'city')||!Object.hasOwn(b,'uf')))||

       typeof b.legacyId!=='string'||!/^[A-Za-z0-9_-]{1,80}$/.test(b.legacyId)||
       typeof b.name!=='string'||b.name!==b.name.trim()||b.name.length<1||b.name.length>200||
       (b.cnpj!==null&&(typeof b.cnpj!=='string'||!/^\d{14}$/.test(b.cnpj))))return error(400,'invalid_company');
    const extended=Object.hasOwn(b,'city');
    if(extended&&((b.city!==null&&(typeof b.city!=='string'||b.city!==b.city.trim()||b.city.length<1||b.city.length>120||/[\x00-\x1f\x7f]/.test(b.city)))||
      (b.uf!==null&&!["AC","AL","AP","AM","BA","CE","DF","ES","GO","MA","MT","MS","MG","PA","PB","PR","PE","PI","RJ","RN","RS","RO","RR","SC","SP","SE","TO"].includes(b.uf))))return error(400,'invalid_company_location');
    const result=allowRegistrationWrite?
     await call(subject,allowWebCompanyEnrollment?'SELECT auditar_sst.original_company_create_web_v1($1,$2,$3,$4,$5) AS result':'SELECT auditar_sst.original_company_create_v3($1,$2,$3,$4,$5) AS result',[b.legacyId,b.name,b.cnpj,b.city??null,b.uf??null]):
     extended?
     await call(subject,'SELECT auditar_sst.original_company_create_v2($1,$2,$3,$4,$5) AS result',[b.legacyId,b.name,b.cnpj,b.city,b.uf]):
     await call(subject,'SELECT auditar_sst.original_company_create_v1($1,$2,$3) AS result',[b.legacyId,b.name,b.cnpj]);
    return result?.ok===true?json(200,result):error(503,'central_unavailable');
   }
   const gate=await syncEpochGate({method:request.method,url:u,syncEpoch,subject,transaction});
   if(gate)return json(gate.status,gate.data);
   if(!m||!uuid.test(m[1]))return error(400,'invalid_company');
   const company=m[1];
   if(!profile.data.profile.companies.some(c=>c.id===company&&['technician','auditar_admin'].includes(c.role)))return error(403,'forbidden');
   if(m[2]==='pull'){
    const since=u.searchParams.get('sinceVersion'),limit=u.searchParams.get('limit')??'100';
    if(u.searchParams.getAll('sinceVersion').length!==1||u.searchParams.getAll('limit').length>1||
     !/^\d{1,16}$/.test(since??'')||!Number.isSafeInteger(Number(since))||
     !/^\d{1,3}$/.test(limit)||Number(limit)<1||Number(limit)>500)return error(400,'invalid_cursor');
    const result=await call(subject,'SELECT auditar_sst.device_sync_pull($1::uuid,$2::bigint,$3::integer) AS result',[company,Number(since),Number(limit)]);
    return result?.ok===true?json(200,result):error(503,'central_unavailable');
   }
   if(m[2]==='publication-preview'){
    const input=await readJson(request,4096),b=input?.body;
    if(!b||typeof b!=='object'||Array.isArray(b)||Object.keys(b).length!==2||
       typeof b.recordId!=='string'||!b.recordId.trim()||b.recordId!==b.recordId.trim()||b.recordId.length>200||
       !Number.isSafeInteger(b.serverVersion)||b.serverVersion<1)return error(400,'invalid_publication');
    const result=await call(subject,'SELECT auditar_sst.original_publication_projection_v1($1::uuid,$2,$3::bigint) AS result',[company,b.recordId,b.serverVersion]);
    const r=result?.request,states=result?.findingStatuses;
    // Check response envelope strictly; never pass raw SQL payloads or extra metadata.
    if(result?.ok!==true||result.companyId!==company||result.published!==false||
       Object.keys(result).length!==5||!r||Object.keys(r).length!==4||r.recordId!==b.recordId||r.serverVersion!==b.serverVersion||
       !validPublication({...r,operation_id:'00000000-0000-0000-0000-000000000000'})||
       !states||typeof states!=='object'||Array.isArray(states)||Object.keys(states).length!==r.findings.length||
       !r.findings.every(f=>Object.hasOwn(states,f.recordId)&&['open','awaiting_validation','resolved'].includes(states[f.recordId])))return error(503,'central_unavailable');
    return json(200,{ok:true,companyId:company,published:false,request:r,findingStatuses:states});
   }
   if(m[2]==='publish-inspection'){
    const input=await readJson(request,490000);
    if(!input||!validPublication(input.body))return error(400,'invalid_publication');
    const b=input.body;
    // Include operation domain and company in hash; retry of same body is stable.
    const hash=createHash('sha256').update('publish-inspection:'+company+':').update(input.raw).digest('hex');
    const result=await call(subject,'SELECT auditar_sst.publish_synced_inspection($1::uuid,$2,$3::bigint,$4::jsonb,$5::jsonb,$6::uuid,$7) AS result',
     [company,b.recordId,b.serverVersion,JSON.stringify(b.inspection),JSON.stringify(b.findings),b.operation_id,hash]);
    return result?.ok===true&&result.status==='published'?json(200,result):error(503,'central_unavailable');
   }
   const input=await readJson(request,900000);
   if(!input||!validPush(input.body,company,allowWebSync))return error(400,'invalid_batch');
   const b=input.body,hash=createHash('sha256').update(input.raw).digest('hex');
   const result=await call(subject,'SELECT auditar_sst.device_sync_push($1::uuid,$2,$3,$4::uuid,$5,$6::jsonb) AS result',
    [company,b.deviceId,b.platform,b.operation_id,hash,JSON.stringify(b.changes)]);
   return result?.ok===true?json(200,result):error(503,'central_unavailable');
  }catch(e){
   return error(e?.code==='42501'?403:['23505','23514'].includes(e?.code)?409:['22023','22007','22008'].includes(e?.code)?400:503,
    e?.code==='42501'?'forbidden':['23505','23514'].includes(e?.code)?'sync_conflict':['22023','22007','22008'].includes(e?.code)?'invalid_request':'central_unavailable');
  }
 };
}
