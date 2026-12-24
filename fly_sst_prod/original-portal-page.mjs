// Public login document only; all company data comes from restricted same-origin APIs.
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';

export function originalPortalPage(html){
 if(typeof html!=='string'||html.length<1000||!html.includes('Prévia de integração')||html.includes('google.script.run'))throw Error('client_portal_build_required');
 const scripts=Array.from(html.matchAll(/<script>([\s\S]*?)<\/script>/g),m=>m[1]);
 if(scripts.length!==1||/<script\b[^>]+>/i.test(html))throw Error('unexpected_portal_script');
 const hash=createHash('sha256').update(scripts[0],'utf8').digest('base64');
 const policy=["default-src 'none'","script-src 'sha256-"+hash+"'","style-src 'unsafe-inline'","img-src data: blob:","connect-src 'self'","font-src 'self'","form-action 'none'","frame-ancestors 'none'","base-uri 'none'","object-src 'none'"].join('; ');
 const body=Buffer.from(html);
 return (req,res)=>{
  res.statusCode=200;
  res.setHeader('Content-Type','text/html; charset=utf-8');
  res.setHeader('Content-Security-Policy',policy);
  res.setHeader('X-Frame-Options','DENY');
  res.setHeader('X-Robots-Tag','noindex, nofollow');
  res.setHeader('Permissions-Policy','camera=(), microphone=(), geolocation=()');
  res.setHeader('Content-Length',body.length);
  res.end(req.method==='HEAD'?undefined:body);
 };
}
export const loadOriginalPortalPage=(admin=false,firstAccess=false,qaFirstAccess=false)=>{
 let html=readFileSync(new URL(admin?'./client-admin-portal.html':'./client-portal.html',import.meta.url),'utf8');
 if(admin&&firstAccess){
  const re=/(<form id="loginForm">[\s\S]*?<\/form>)/;
  if(!re.test(html))throw Error('login_form_missing');
  html=html.replace(re,'$1<p class="muted"><a href="/primeiro-acesso">'+(qaFirstAccess?'Primeiro acesso de homologação':'Primeiro acesso administrativo')+'</a></p>');
 }
 return originalPortalPage(html);
};
export const loadFirstAccessPage=(qa=false)=>{
 let html=readFileSync(new URL('./first-access.html',import.meta.url),'utf8');
 if(qa)html=html.replace('Prévia de integração • Central ADM','Prévia de integração • Homologação')
  .replace('Primeiro acesso administrativo','Primeiro acesso de homologação')
  .replace('Use somente a conta pré-cadastrada pela Auditar.','Use somente uma conta fictícia pré-cadastrada para homologação.')
  .replace('E-mail administrativo','E-mail fictício de homologação')
  .replace('Depois de concluir as duas etapas, avise a Auditar para liberar seu perfil administrativo. A liberação não é automática.','Depois de concluir as duas etapas, aguarde a vinculação do perfil fictício pela Auditar. A liberação não é automática.')
  .replace('<a href="/cliente">Voltar ao painel</a>','<a href="/">Voltar ao Auditar SST</a> · <a href="/cliente">Painel do Cliente</a>');
 return originalPortalPage(html);
};

