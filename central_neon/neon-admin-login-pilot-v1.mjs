// Restricted administrative sign-in verification; no operational data or tokens returned.
import {createHmac} from 'node:crypto';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
import {postgresOptions} from './native-hosting.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const page='/testar-acesso',api='/api/qa/admin-login';
const headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow','Referrer-Policy':'no-referrer','Content-Security-Policy':"default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'"};
const result=(s,d)=>Response.json(d,{status:s,headers});
const html='<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Auditar SST — teste de acesso</title><link rel="stylesheet" href="/recuperar-acesso.css"><main><h1>Auditar SST</h1><p>Teste de acesso administrativo ao novo servidor. Não é o painel operacional.</p><form id="login"><label for="email">E-mail</label><input id="email" type="email" required autocomplete="username" maxlength="254"><label for="password">Senha</label><input id="password" type="password" required autocomplete="current-password" maxlength="128"><button id="submit">Testar acesso</button></form><p id="status" role="status" aria-live="polite"></p><a href="/recuperar-acesso">Recuperar senha</a></main><script src="/testar-acesso.js" defer></script></html>';
const js=[
"const el=id=>document.getElementById(id);",
"el('login').onsubmit=async e=>{e.preventDefault();el('submit').disabled=true;el('status').textContent='Verificando acesso...';",
"try{const r=await fetch('/api/qa/admin-login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:el('email').value.trim().toLowerCase(),password:el('password').value}),credentials:'omit',cache:'no-store',redirect:'error'});",
"const d=await r.json();el('status').textContent=r.ok&&d.administrator===true?'Acesso administrativo validado no Neon. Avise para concluir a ligação do painel original.':r.status===429?'Muitas tentativas. Aguarde dez minutos.':r.status===401?'Não foi possível autenticar. Confira o e-mail e a senha.':r.status===403?'Conta sem autorização para este teste.':'Não foi possível validar a sessão no servidor ('+r.status+').';",
"}catch{el('status').textContent='Falha de conexão.';}finally{el('password').value='';el('submit').disabled=false;}};"
].join('\n');
async function read(req){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||(req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>2048){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 const p=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 return p&&typeof p==='object'&&!Array.isArray(p)&&Object.keys(p).length===2&&typeof p.email==='string'&&typeof p.password==='string'&&p.email.length<=254&&p.password.length>=1&&p.password.length<=128?p:null;
 }catch{return null;}finally{reader.releaseLock();}
}
export function createAdminLoginPilot({env,Pool,jose,preflight=checkNativeDatabase,makeAuth=createNeonAuthAdapter,makeDatabase=createSstDatabase}){
 return async request=>{
  const u=new URL(request.url);
  if(![page,page+'/',page+'.js',api].includes(u.pathname))return null;
  if(u.origin!==origin||env.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||env.SST_ENVIRONMENT!=='homologacao'||env.SST_ADMIN_LOGIN_QA!=='true')return result(404,{ok:false,error:'not_available'});
  if(u.pathname!==api){
   if(request.method!=='GET'||[...u.searchParams.keys()].some(k=>!['utm_source','utm_medium','utm_campaign'].includes(k)))return result(404,{ok:false,error:'not_available'});
   return new Response(u.pathname===page+'.js'?js:html,{headers:{...headers,'Content-Type':u.pathname===page+'.js'?'application/javascript; charset=utf-8':'text/html; charset=utf-8'}});
  }
  if(request.method!=='POST'||u.search||request.headers.get('origin')!==origin)return result(403,{ok:false,error:'forbidden'});
  const p=await read(request);
  if(!p)return result(400,{ok:false,error:'invalid_input'});
  // One explicitly provisioned administrator only, global durable cap; no untrusted IP headers.
  if(typeof env.SST_ADMIN_QA_EMAIL!=='string'||p.email.trim().toLowerCase()!==env.SST_ADMIN_QA_EMAIL||Buffer.byteLength(env.SST_LOGIN_LIMIT_SECRET??'')<32)return result(401,{ok:false,error:'invalid_credentials'});
  let pool;
  try{
   if((await preflight({env,Pool})).ok!==true)return result(503,{ok:false,error:'preflight_failed'});
   pool=new Pool({...postgresOptions(env.SST_DATABASE_URL),max:1});
   const {transaction}=makeDatabase(pool);
   const key=v=>createHmac('sha256',env.SST_LOGIN_LIMIT_SECRET).update(v).digest('hex');
   const allowed=await transaction('',async q=>(await q('SELECT auditar_sst.native_login_allow_v1($1,$2) AS allowed',[key('admin-qa-shared'),key('account\0'+env.SST_ADMIN_QA_EMAIL)])).rows[0]?.allowed);
   if(allowed!==true)return result(429,{ok:false,error:'too_many_attempts'});
   const auth=makeAuth({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose});
   const s=await auth.login(env.SST_ADMIN_QA_EMAIL,p.password);
   if(!s||await auth.verify(s.token)!==s.subject)return result(401,{ok:false,error:'invalid_credentials'});
   const profile=await transaction(s.subject,async q=>(await q('SELECT auditar_sst.device_session() AS result')).rows[0]?.result);
   if(profile?.ok!==true||profile.role!=='admin'||profile.globalLegacyAccess!==true||profile.account!==s.subject)return result(403,{ok:false,error:'forbidden'});
   return result(200,{ok:true,administrator:true,globalLegacyAccess:true,companyAssignmentRequired:profile.requiresCompanyAssignment===true});
  }catch(e){return result(e?.code==='42501'?403:503,{ok:false,error:e?.code==='42501'?'forbidden':'session_unavailable'});}
  finally{if(pool)try{await pool.end();}catch{}}
 };
}
