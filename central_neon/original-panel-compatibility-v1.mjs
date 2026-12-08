// Original UI protocol; separate QA-only compatibility adapter, not the missing legacy source.
import {createHash,createHmac,randomBytes} from 'node:crypto';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
import {createLegacyReadRouter} from './legacy-read-router-v1.mjs';
import {isReportExtension,runReportExtension} from './original-report-extension-v1.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'};
const reply=(status,data)=>Response.json(data,{status,headers});
const fail=(status,message)=>reply(status,{ok:false,message});
const hash=value=>createHash('sha256').update(value).digest('hex');
async function read(req,maxBytes=4096){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>maxBytes){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 return p&&typeof p==='object'&&!Array.isArray(p)&&Object.keys(p).length===2&&typeof p.method==='string'&&Array.isArray(p.args)&&(n<=4096||isReportExtension(p.method))?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
export function createOriginalPanelCompatibility({env,Pool,jose,preflight=checkNativeDatabase,makeAuth=createNeonAuthAdapter,makeDatabase=createSstDatabase}){
 return async request=>{
  const u=new URL(request.url);if(u.pathname!=='/api/legacy')return null;
  if(env.SST_ORIGINAL_PANEL_QA!=='true')return null;
  if(u.origin!==origin||env.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||env.SST_ENVIRONMENT!=='homologacao'||request.headers.get('origin')!==origin)return fail(403,'Acesso não autorizado.');
  if(request.method!=='POST'||u.search)return fail(405,'Solicitação inválida.');
  const p=await read(request,/^Bearer [0-9a-f]{64}$/.test(request.headers.get('authorization')??'')?2900000:4096);if(!p)return fail(400,'Solicitação inválida.');
  const login=p.method==='agUnifiedLogin',logout=['agLogout','clientPortalLogout'].includes(p.method);
  const token=/^Bearer ([0-9a-f]{64})$/.exec(request.headers.get('authorization')??'')?.[1];
  if(login){
   if(request.headers.has('authorization')||p.args.length!==2||typeof p.args[0]!=='string'||p.args[0].length>254||typeof p.args[1]!=='string'||p.args[1].length<1||p.args[1].length>128)return fail(400,'Credenciais inválidas.');
   if(typeof env.SST_ADMIN_QA_EMAIL!=='string'||!p.args[0].trim()||Buffer.byteLength(env.SST_LOGIN_LIMIT_SECRET??'')<32)return fail(401,'Credenciais inválidas.');
  }else if(!token)return fail(401,'Sessão inválida ou expirada.');
  if(logout&&p.args.length!==0)return fail(400,'Solicitação inválida.');
  let pool;
  try{
   if((await preflight({env,Pool})).ok!==true)return fail(503,'Central indisponível.');
   pool=new Pool({...postgresOptions(env.SST_DATABASE_URL),max:1});const {transaction}=makeDatabase(pool);
   const session=(subject,mode,h,ttl=null)=>transaction(subject,async q=>(await q('SELECT auditar_sst.original_panel_session_v1($1,$2,$3::integer) AS result',[mode,h,ttl])).rows[0]?.result);
   if(login){
    const email=p.args[0].trim().toLowerCase(),qaAdmin=email===env.SST_ADMIN_QA_EMAIL;
    const key=v=>createHmac('sha256',env.SST_LOGIN_LIMIT_SECRET).update(v).digest('hex');
    const allowed=await transaction('',async q=>(await q('SELECT auditar_sst.native_login_allow_v1($1,$2) AS allowed',[key('panel-qa-shared'),key('account\0'+email)])).rows[0]?.allowed);
    if(allowed!==true)return fail(429,'Muitas tentativas. Aguarde antes de tentar novamente.');
    const auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
    const s=await auth.login(email,p.args[1]);if(!s||await auth.verify(s.token)!==s.subject)return fail(401,'Credenciais inválidas.');
    const claims=jose.decodeJwt(s.token),ttl=Math.min(600,Math.floor(claims.exp-Date.now()/1000)-5);if(!Number.isInteger(ttl)||ttl<1)return fail(401,'Sessão inválida.');
    const profile=await transaction(s.subject,async q=>(await q(qaAdmin?'SELECT auditar_sst.device_session() AS result':'SELECT auditar_sst.original_client_login_profile_v1($1) AS result',qaAdmin?[]:[email])).rows[0]?.result);
    if(profile?.ok!==true||profile.account!==s.subject||(qaAdmin?(profile.role!=='admin'||profile.globalLegacyAccess!==true):profile.role!=='cliente'))return fail(403,'Acesso não autorizado.');
    const bearer=randomBytes(32).toString('hex');
    if((await session(s.subject,'issue',hash(bearer),ttl))?.ok!==true)return fail(503,'Central indisponível.');
    return reply(200,{ok:true,token:bearer,portalMode:'individual',user:{name:profile.name,role:profile.role}});
   }
   if(logout){if((await session('','revoke',hash(token)))?.ok!==true)return fail(503,'Central indisponível.');return reply(200,{ok:true});}
   const verify=async t=>{if(t!==token)throw Error('invalid token');const s=await session('','resolve',hash(t));if(s?.ok!==true||typeof s.subject!=='string'||!s.subject)throw Error('invalid session');return s.subject;};
   if(isReportExtension(p.method)){let subject;try{subject=await verify(token);}catch{return fail(401,'Sessão inválida.');}return await runReportExtension({payload:p,subject,transaction});}
   const router=createLegacyReadRouter({verify,transaction,enabled:true,tokenFormat:'opaque'});
   return await router(new Request(u.href,{method:'POST',headers:{Origin:origin,Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify(p)}));
  }catch(e){return fail(e?.code==='42501'?403:e?.code==='54000'?429:503,e?.code==='42501'?'Acesso não autorizado.':e?.code==='54000'?'Limite de sessões atingido.':'Central indisponível.');}
  finally{if(pool)try{await pool.end();}catch{}}
 };
}
