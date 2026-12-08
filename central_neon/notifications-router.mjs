// Notification preferences and report scheduling settings.
// This module does not send mail or run scheduled jobs.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const route=/^\/api\/v1\/companies\/([^/]+)\/(notifications\/preferences|reports\/settings)$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
const preferenceKeys=['enabled','correcoes','apoio','respostas','validacoes'];
const reportFlags=['trainingAlertsEnabled','weeklyReportEnabled','monthlyReportEnabled'];
async function readBody(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body)return null;
 if(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity')return null;
 const len=req.headers.get('content-length');
 if(len!==null&&(!/^\d+$/.test(len)||Number(len)>4096))return null;
 const reader=req.body.getReader(),chunks=[];let size=0;
 try{
  while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
   if(size>4096){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
  if(!size||(len!==null&&Number(len)!==size))return null;
  const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)));
  return p&&typeof p==='object'&&!Array.isArray(p)?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
function validPreferences(p){
 return Object.keys(p).length===preferenceKeys.length&&preferenceKeys.every(k=>typeof p[k]==='boolean');
}
function validSettings(p){
 return Object.keys(p).length===5&&reportFlags.every(k=>typeof p[k]==='boolean')&&
 Number.isInteger(p.weeklyReportDay)&&p.weeklyReportDay>=1&&p.weeklyReportDay<=7&&
 Number.isInteger(p.monthlyReportDay)&&p.monthlyReportDay>=1&&p.monthlyReportDay<=31;
}
export function createNotificationsRouter({verify,transaction}){
 if(typeof verify!=='function'||typeof transaction!=='function')throw new TypeError('notification configuration required');
 return async req=>{
  const u=new URL(req.url),m=route.exec(u.pathname);
  if(!m)return null;
  const settings=m[2]==='reports/settings';
  // Existing report GET remains in knowledge-reports-router.
  if(settings&&req.method==='GET')return null;
  if(!['GET','POST'].includes(req.method))return fail(405,'method_not_allowed');
  if(!uuid.test(m[1]))return fail(400,'invalid_company');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  const p=req.method==='POST'?await readBody(req):null;
  if(req.method==='POST'&&(!p||!(settings?validSettings(p):validPreferences(p))))return fail(400,'invalid_preferences');
  try{
   return await transaction(subject,async q=>{
    const profile=(await q('SELECT auditar_sst.panel_session_v1() AS result',[])).rows[0]?.result;
    if(profile?.ok!==true||!['admin','tecnico','cliente'].includes(profile.role))return fail(403,'forbidden');
    if(settings&&(profile.role!=='admin'||profile.globalAdmin!==true))return fail(403,'forbidden');
    // The database restricts preferences to the current account and company.
    // Reject incompatible options rather than silently changing them.
    if(!settings&&p&&(profile.role==='cliente'?(p.correcoes||p.apoio):(p.respostas||p.validacoes)))return fail(400,'invalid_role_preferences');
    const sql=settings?'SELECT auditar_sst.periodic_settings($1::uuid,$2::jsonb) AS result':
      'SELECT auditar_sst.treatment_email_preferences($1::uuid,$2::jsonb) AS result';
    const result=(await q(sql,[m[1],p===null?null:JSON.stringify(p)])).rows[0]?.result;
    if(result?.ok===false&&result.code==='EMAIL_NOT_REGISTERED')return fail(409,'verified_email_required');
    if(result?.ok!==true)return fail(503,'notification_unavailable');
    return json(200,{ok:true,data:{...result,deliveryConfigured:false}});
   });
  }catch(e){
   if(e?.code==='42501')return fail(403,'forbidden');
   if(e?.code==='P0002')return fail(404,'not_found');
   if(['22023','22P02'].includes(e?.code))return fail(400,'invalid_request');
   return fail(503,'notification_unavailable');
  }
 };
}
