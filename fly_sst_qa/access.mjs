import {isIP} from 'node:net';
import {createLoginLimiter,createSstDatabase} from './central_neon/native-infrastructure.mjs';
import {createNeonAuthAdapter} from './central_neon/neon-auth-adapter.mjs';
import {postgresOptions} from './central_neon/native-hosting.mjs';
const origin='https://auditar-sst-qa.fly.dev';
const base='https://ep-divine-butterfly-bea0o7k0.neonauth.c-9.us-east-2.aws.neon.tech/neondb/auth';
const page=(msg='')=>`<!doctype html><html lang="pt-BR"><meta charset=utf-8><meta name="viewport" content="width=device-width, initial-scale=1"><title>Auditar SST | Teste de acesso</title><style>*{box-sizing:border-box}body{background:#edf4f4;color:#103340;margin:0;font:16px/1.5 system-ui}main{margin:8vh auto;padding:28px;max-width:430px;background:white;border-radius:18px}strong{color:#006d61}h1{font-size:25px;margin:18px 0 8px}input,button{font:inherit;padding:12px;width:100%;border-radius:8px;border:1px solid #78949b;margin:5px 0 16px}button{background:#006d61;color:white;font-weight:bold}p{color:#405c65}aside{padding:14px;background:#e5f3ee}</style><main><strong>Auditar SST · Homologação</strong><h1>Teste de acesso ADM</h1>${msg?'<aside role="status">'+msg+'</aside>':''}${msg.startsWith('Acesso confirmado')?'':`<p>Use a conta de administrador da homologação. O teste consulta seu perfil e não altera os cadastros.</p><form action="/acesso" method="post"><label>E-mail<input type=email name=email required maxlength=254 autocomplete=username></label><label>Senha<input type=password name=password required maxlength=1024 autocomplete=current-password></label><button>Verificar acesso</button></form>`}</main></html>`;
export function createAccess(env,Pool,jose){
 if(env.FLY_APP_NAME!=='auditar-sst-qa'||env.SST_ENVIRONMENT!=='homologacao'||env.SST_NATIVE_ENABLED!=='false')throw Error('qa only');
 const pool=new Pool(postgresOptions(env.SST_DATABASE_URL));
 pool.on('error',()=>{});
 const {transaction}=createSstDatabase(pool);
 const limit=createLoginLimiter({transaction,secret:env.SST_LOGIN_LIMIT_SECRET,trustedClientIp:req=>req.headers['fly-client-ip']});
 const issuer=new URL(base).origin;
 const auth=createNeonAuthAdapter({baseUrl:base,jwksUrl:base+'/.well-known/jwks.json',origin,issuer,audience:issuer,algorithms:['EdDSA'],jose});
 return async(req,res)=>{
  res.setHeader('Content-Type','text/html; charset=utf-8');
  res.setHeader('Content-Security-Policy',"default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'");
  res.setHeader('Referrer-Policy','no-referrer');
  const end=(status,msg)=>{res.statusCode=status;res.end(page(msg))};
  const denied=()=>end(403,'Acesso não confirmado. Confira a conta de homologação e a senha.');
  try{
   if(req.method==='GET')return end(200);
   if(req.method!=='POST'||req.headers.origin!==origin||req.headers.host!=='auditar-sst-qa.fly.dev'||!isIP(req.headers['fly-client-ip']||''))return denied();
   if(req.headers['content-type']!=='application/x-www-form-urlencoded'||!Number.isInteger(Number(req.headers['content-length']))||Number(req.headers['content-length'])>16384)return denied();
   const chunks=[];let n=0;for await(const chunk of req){n+=chunk.length;if(n>16384)return denied();chunks.push(chunk)}
   const form=new URLSearchParams(Buffer.concat(chunks).toString()),email=form.get('email')?.trim().toLowerCase(),password=form.get('password');
   if(!email||email.length>254||!password||password.length>1024)return denied();
   if(!await limit({request:req,email}))return end(429,'Limite de tentativas atingido. Tente mais tarde.');
   const login=await auth.login(email,password);if(!login)return denied();
   const ok=await transaction(login.subject,async q=>{
    const p=(await q('SELECT auditar_sst.device_session() AS result')).rows[0]?.result;
    if(!p?.ok||p.account!==login.subject||p.role!=='admin'||p.globalLegacyAccess!==true)return false;
    return (await q("SELECT auditar_sst.original_company_directory_v1(1,0)->>'ok' AS ok")).rows[0]?.ok==='true';
   });
   if(!ok)return denied();
   return end(200,'Acesso confirmado. Perfil ADM e consulta de empresas validados. O teste terminou.');
  }catch{return end(503,'Não foi possível concluir a verificação. Informe o código 503 ao suporte.')}
 };
}
