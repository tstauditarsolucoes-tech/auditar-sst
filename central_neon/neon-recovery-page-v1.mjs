// Recovery only; all passwords and OTPs go directly from the browser to managed Auth.
const origin='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const auth='https://ep-divine-butterfly-bea0o7k0.neonauth.c-9.us-east-2.aws.neon.tech';
const path='/recuperar-acesso';
const html='<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Auditar SST | Recuperar acesso</title><link rel="stylesheet" href="/recuperar-acesso.css"><main><h1>Auditar SST</h1><p>Configuração de acesso em homologação</p><label for="email">E-mail cadastrado</label><input id="email" type="email" autocomplete="email" required maxlength="254"><section><h2>1. Definir senha</h2><button id="sendReset">Enviar código para o e-mail</button><form id="reset"><label for="resetOtp">Código de recuperação</label><input id="resetOtp" inputmode="numeric" autocomplete="one-time-code" required maxlength="12"><label for="password">Nova senha (mínimo 12 caracteres)</label><input id="password" type="password" autocomplete="new-password" required minlength="12" maxlength="128"><button>Salvar senha</button></form></section><section><h2>2. Confirmar e-mail</h2><button id="sendVerify">Enviar código de verificação</button><form id="verify"><label for="verifyOtp">Código de verificação</label><input id="verifyOtp" inputmode="numeric" autocomplete="one-time-code" required maxlength="12"><button>Confirmar e-mail</button></form></section><p id="status" role="status" aria-live="polite"></p><p>Não compartilhe senha ou códigos. Esta página não concede permissões administrativas.</p><a href="https://auditar-sst.vercel.app/">Voltar ao Auditar SST</a></main><script src="/recuperar-acesso.js" defer></script></html>';
const css='*{box-sizing:border-box}body{margin:0;background:#eef2f5;color:#162636;font:16px system-ui,sans-serif}main{max-width:480px;margin:24px auto;background:#fff;padding:24px;border:1px solid #d4dde4;border-radius:12px}h1{margin:0;color:#163b51}h2{font-size:18px}section{border-top:1px solid #d4dde4;margin-top:20px;padding-top:8px}label,input,button{display:block;width:100%;margin:8px 0}input,button{font:inherit;padding:12px;border-radius:7px;border:1px solid #a6b6c1}button{background:#164b65;color:white;border:0;cursor:pointer}button:disabled{opacity:.6}#status{min-height:24px;font-weight:600}a{color:#164b65}';
const js="const base="+JSON.stringify(auth+'/neondb/auth')+";\n"+[
"const el=id=>document.getElementById(id);",
"const status=t=>el('status').textContent=t;",
"async function call(route,data,success){",
" const email=el('email').value.trim().toLowerCase();",
" if(!el('email').checkValidity()||!email){status('Informe o e-mail cadastrado.');return;}",
" const buttons=[...document.querySelectorAll('button')];buttons.forEach(b=>b.disabled=true);status('Enviando solicitação...');",
" try{const r=await fetch(base+route,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,...data}),credentials:'omit',cache:'no-store',redirect:'error'});if(!r.ok){status('Não foi possível concluir (HTTP '+r.status+'). Confira o código ou tente novamente mais tarde.');return;}status(success);}",
" catch{status('Falha de conexão com o serviço de autenticação. Não compartilhe seus códigos.');}",
" finally{el('password').value='';el('resetOtp').value='';el('verifyOtp').value='';buttons.forEach(b=>b.disabled=false);}",
"}",
"el('sendReset').onclick=()=>call('/email-otp/request-password-reset',{},'Se o e-mail estiver apto, confira a caixa de entrada e o spam.');",
"el('reset').onsubmit=e=>{e.preventDefault();call('/email-otp/reset-password',{otp:el('resetOtp').value.trim(),password:el('password').value},'Senha definida. Agora confirme o e-mail na etapa 2.');};",
"el('sendVerify').onclick=()=>call('/email-otp/send-verification-otp',{type:'email-verification'},'Confira o código de verificação na caixa de entrada.');",
"el('verify').onsubmit=e=>{e.preventDefault();call('/email-otp/verify-email',{otp:el('verifyOtp').value.trim()},'E-mail confirmado. Avise o responsável para conferir a liberação administrativa.');};"
].join('\n');
export function recoveryPage(request,env){
 const u=new URL(request.url);
 if(u.origin!==origin||[...u.searchParams.keys()].some(k=>!['utm_source','utm_medium','utm_campaign'].includes(k))||env.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||env.SST_ENVIRONMENT!=='homologacao'||env.SST_RECOVERY_UI!=='true'||request.method!=='GET')return null;
 const headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow','Referrer-Policy':'no-referrer','Content-Security-Policy':"default-src 'none'; script-src 'self'; style-src 'self'; connect-src "+auth+"; base-uri 'none'; frame-ancestors 'none'; form-action 'none'"};
 if(u.pathname===path||u.pathname===path+'/')return new Response(html,{headers:{...headers,'Content-Type':'text/html; charset=utf-8'}});
 if(u.pathname===path+'.js')return new Response(js,{headers:{...headers,'Content-Type':'application/javascript; charset=utf-8'}});
 if(u.pathname===path+'.css')return new Response(css,{headers:{...headers,'Content-Type':'text/css; charset=utf-8'}});
 return null;
}
