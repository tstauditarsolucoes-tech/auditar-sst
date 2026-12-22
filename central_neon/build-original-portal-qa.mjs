// node build-original-portal-qa.mjs path/to/ClientPortal.txt > private-preview.html
import {readFileSync} from 'node:fs';
import {Script} from 'node:vm';
const source=file=>readFileSync(new URL(file,import.meta.url),'utf8');
let html=readFileSync(process.argv[2],'utf8').replaceAll('\r\n','\n');
function patch(re,value){
 if(html.split(re).length!==2)throw Error('Versão do painel incompatível: '+re);
 html=html.replace(re,()=>value);
}
const session=source('client-panel-session.mjs').replaceAll('export ','');
const bridge=source('portal-original-qa.mjs').replace(/^import .*;\n/m,'').replace('export function','function');
patch(/function call\(name,args,onSuccess,onFailure\)\{[\s\S]*?\n\}/,`
const dispatchQA=(()=>{
${session}
${bridge}
return createPortalBridge(fetch,()=>showLogin('Acesso não autorizado.'));
})();
function call(name,args,ok,fail){
 const requested=token;
 dispatchQA(name,args).then(d=>{
  if(name==='agUnifiedLogin'||token===requested)ok(d);
 },err=>{if(token===requested)fail?.(err.message);});
}`);
patch(/function ctemCallPrefsV2[\s\S]*?\n\}/,'function ctemCallPrefsV2(...args){call(...args);}');
patch("sessionStorage.getItem('auditar_client_portal_session')||''","''");
patch("sessionStorage.setItem('auditar_client_portal_session',token);","$('password').value='';");
patch("function showLogin(message){","function showLogin(message){if(token)dispatchQA('clientPortalLogout',[token]).catch(()=>{});portalLoading=false;v57FullLoadBusy=false;");
patch(/\$\('logout'\).onclick=.*?;\};/,"$('logout').onclick=()=>showLogin('');");
patch("function showLogin(message){",`function showLogin(message){
 $('auditarTreatmentsPanel').classList.add('hidden');
 $('auditarTreatmentsToggle').setAttribute('aria-expanded','false');
 $('auditarTreatmentsSend').disabled=false;
 for(const id of ['companies','contextPicker','auditarTreatmentsThreads','auditarTreatmentsEvents','auditarTreatmentsTopic','auditarTreatmentsCompany'])$(id).replaceChildren();
 for(const id of ['auditarTreatmentsMessage','auditarTreatmentsDue','password'])$(id).value='';
 $('auditarTreatmentsStatus').textContent='';
 auditarTreatmentRequestId='';selectedClassicId='';v55EvidenceCache={};
`);
patch("result.enabled?'Avisos habilitados.':'Avisos desabilitados.'","'Preferências salvas. O envio de e-mails está desativado na homologação.'");
patch("Escolha quais acontecimentos devem gerar um aviso automático por e-mail para a SUA conta.","Na homologação, as preferências ficam salvas, mas nenhum e-mail é enviado.");
patch('Digite seu usuário','E-mail do cliente de homologação');
patch(/<body[^>]*>/,html.match(/<body[^>]*>/)[0]+'<aside style="background:#fff3cd;color:#453400;padding:10px">Homologação parcial • Cliente individual • Indicadores, documentos e ações podem estar incompletos. Não use para decisões operacionais.</aside>');
html=html.replaceAll('Dados conferidos •','Dados parciais •');
if(html.includes('google.script.run'))throw Error('Dependência de Apps Script');
new Script(html.split('<script>')[1].split('</script>')[0]);
process.stdout.write(html);
