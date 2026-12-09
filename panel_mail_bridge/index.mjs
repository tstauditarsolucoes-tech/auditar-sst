import pg from 'pg';
import {createRemoteJWKSet,jwtVerify} from 'jose';
const issuer='https://token.actions.githubusercontent.com';
const audience='auditar-sst-panel-mail-v1';
const repository='tstauditarsolucoes-tech/auditar-sst';
const workflow=repository+'/.github/workflows/panel-mail-delivery.yml@refs/heads/main';
const jwks=createRemoteJWKSet(new URL(issuer+'/.well-known/jwks'),{timeoutDuration:5000,cooldownDuration:30000,cacheMaxAge:600000});
const json=(status,data)=>Response.json(data,{status,headers:{'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'}});
const uuid=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
export function authorizedRun(c){
 if(c.repository!==repository||String(c.repository_id)!=='1351711948'||String(c.repository_owner_id)!=='322907676'||c.environment!=='auditar-email'||c.ref!=='refs/heads/main'||c.workflow_ref!==workflow||c.runner_environment!=='github-hosted'||!['schedule','workflow_dispatch'].includes(c.event_name)||!/^\d{1,20}$/.test(String(c.run_id))||!/^\d{1,6}$/.test(String(c.run_attempt)))return null;
 return {key:String(c.run_id)+':'+String(c.run_attempt),manual:c.event_name==='workflow_dispatch'};
}
export function createHandler({verify,query}){
 return async request=>{
  const url=new URL(request.url);
  if(url.pathname!=='/v1/worker'||url.search)return json(404,{ok:false});
  if(request.method!=='POST')return json(405,{ok:false});
  const auth=request.headers.get('authorization')||'';
  if(auth.length>12000||!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(auth))return json(401,{ok:false});
  let run;try{run=authorizedRun(await verify(auth.slice(7)));}catch{return json(401,{ok:false});}
  if(!run)return json(403,{ok:false});
  let body;
  try{
   if(request.headers.get('content-type')?.split(';')[0]!=='application/json'||!request.body)throw Error();
   const reader=request.body.getReader();const chunks=[];let n=0;try{while(true){const v=await reader.read();if(v.done)break;n+=v.value.byteLength;if(n>1024){await reader.cancel();throw Error();}chunks.push(v.value);}}finally{reader.releaseLock();}
   body=JSON.parse(Buffer.concat(chunks).toString('utf8'));
  }catch{return json(400,{ok:false});}
  if(!body||typeof body!=='object'||Array.isArray(body)||Object.keys(body).some(k=>!['op','stage','id','accepted'].includes(k)))return json(400,{ok:false});
  let p;
  if(body.op==='health'&&Object.keys(body).length===2&&['ready','smtp_verified','processed','failed'].includes(body.stage))p={stage:body.stage};
  else if(body.op==='claim'&&Object.keys(body).length===1&&!run.manual)p={};
  else if(body.op==='finish'&&Object.keys(body).length===3&&!run.manual&&uuid.test(body.id??'')&&typeof body.accepted==='boolean')p={id:body.id,accepted:body.accepted};
  else return json(403,{ok:false});
  try{return json(200,await query(run.key,body.op,p));}catch{return json(503,{ok:false});}
 };
}
let pool;
async function query(run,op,p){
 if(!pool){
  const u=new URL(process.env.SST_PANEL_MAIL_DATABASE_URL||'');
  if(!['postgres:','postgresql:'].includes(u.protocol)||!/^ep-divine-butterfly-bea0o7k0(?:-pooler)?\.c-9\.us-east-2\.aws\.neon\.tech$/.test(u.hostname)||decodeURIComponent(u.username)!=='auditar_panel_mail_login'||u.pathname!=='/neondb'||!u.password||(u.port&&u.port!=='5432')||u.hash)throw Error('database unavailable');
  pool=new pg.Pool({host:u.hostname,port:5432,user:'auditar_panel_mail_login',password:decodeURIComponent(u.password),database:'neondb',ssl:{rejectUnauthorized:true},max:2,connectionTimeoutMillis:8000,idleTimeoutMillis:5000,allowExitOnIdle:true});
 }
 const c=await pool.connect();
 try{
  await c.query('BEGIN');await c.query('SET LOCAL ROLE auditar_panel_mail_worker');await c.query('SET LOCAL statement_timeout=10000');
  const r=await c.query('SELECT auditar_sst.panel_update_email_oidc_v1($1,$2,$3::jsonb) AS result',[run,op,JSON.stringify(p)]);
  if(!r.rows[0]?.result)throw Error('no result');await c.query('COMMIT');return r.rows[0].result;
 }catch(e){try{await c.query('ROLLBACK');}catch{}throw e;}finally{c.release();}
}
const handler=createHandler({verify:async token=>(await jwtVerify(token,jwks,{issuer,audience,algorithms:['RS256'],maxTokenAge:'10m',clockTolerance:5,requiredClaims:['exp','iat','sub']})).payload,query});
export default {fetch:handler};
