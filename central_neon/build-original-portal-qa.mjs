// node build-original-portal-qa.mjs path/to/ClientPortal.txt > private-preview.html
import {readFileSync} from 'node:fs';
import {Script} from 'node:vm';
import {adminOriginalPatches} from './admin-original-preview.mjs';
const productionPreview=process.argv.includes('--production-preview');
const adminPreview=productionPreview&&process.argv.includes('--admin-preview');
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
return createPortalBridge((url,options)=>globalThis.fetch(url,options),()=>showLogin('Acesso não autorizado.'),undefined,{allowPublishedMedia:${process.argv.includes('--published-media')||productionPreview},productionPreview:${productionPreview},allowAdminPreview:${adminPreview}});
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
patch(/function showEvidenceForm\(e,companyId,ncId,button\)\{[\s\S]*?\n\}/,html.match(/function showEvidenceForm\(e,companyId,ncId,button\)\{[\s\S]*?\n\}/)[0].split(' form.onsubmit=')[0]+
 ' ('+wireEvidence.toString()+')(form,note,photo,message,submit,companyId,ncId);e.append(form);\n}');
patch("call('clientPortalEvidencePhoto',[token,row.id]","call('clientPortalEvidencePhoto',[token,company.id,row.ncId,row.id]");
patch('Minhas correções enviadas','Minhas correções enviadas • até 30 por ocorrência publicada');
patch("const pending=((company.evidenceSummary","const pending=row.status==='Aguardando validação'||((company.evidenceSummary");
patch("if(company.permissions&&company.permissions.enviarEvidencia&&row.id){","if(company.permissions&&company.permissions.enviarEvidencia&&row.id&&row.status!=='Resolvida'){");
html=html.replaceAll('Dados conferidos •','Dados parciais •');
if(productionPreview){
 // Preserve the original UI, but only show modules backed by the central API.
 html=html.replace('E-mail do cliente de homologação','E-mail do cliente');
 patch(/<p class="muted">Administrador da Auditar:[\s\S]*?<\/p>/,'<p class="muted">Prévia exclusiva para clientes individuais já cadastrados. A Central ADM ainda não está disponível nesta página.</p>');
 html=html.replace('Homologação parcial • Cliente individual • Indicadores, documentos e ações podem estar incompletos. Não use para decisões operacionais.','Prévia de integração • Cliente individual • Somente módulos conectados. Não use para decisões operacionais.');
 html=html.replaceAll('na homologação','nesta prévia');
 patch("let portalLoading=false;","let portalLoading=false,previewSelection=0;");
 patch(/function load\(silent=false\)\{[\s\S]*?\n\}/, `function load(silent=false){
  if(!token)return showLogin('');
  if(portalLoading||silent&&(document.querySelector('.manager-photo-form,.v55-gallery-overlay')||document.activeElement?.matches('input,textarea,select')))return;
  portalLoading=true;v55EvidenceCache={};const requested=token;
  if(!silent||!current)setMessage('Consultando empresas…');
  call('clientPortalStartData',[token],res=>{
   portalLoading=false;if(token!==requested)return;
   current=res;showDashboard();$('welcome').textContent=res.user.name+' • Empresa cliente';
   $('mainGreeting').textContent='Olá, '+res.user.name+'!';vSetNavigation(false,false);
   $('groupWorkspace').classList.add('hidden');$('adminAccess').classList.add('hidden');$('clientForm').classList.add('hidden');
   renderClassicCompanies(res.companies);auditarTreatmentSetup();
  },err=>{portalLoading=false;if(requested!==token)return;if(!current){showLogin(err);return;}setMessage(err,true);});
 }`);
 patch(/function renderClassicCompanies\(companies\)\{[\s\S]*?\n\}/,`function renderClassicCompanies(companies){
  const select=$('contextPicker'),label=$('contextPickerLabel');select.replaceChildren();
  companies.forEach(c=>{const o=vNode('option','',c.name);o.value=c.id;select.append(o);});
  if(!selectedClassicId||!companies.some(c=>c.id===selectedClassicId))selectedClassicId=companies[0]?.id||'';
  select.value=selectedClassicId;label.classList.toggle('hidden',companies.length<=1);
  const open=()=>{
   selectedClassicId=select.value;const id=selectedClassicId,requested=token,sequence=++previewSelection;current.previewCompany=null;v55EvidenceCache={};$('printPlan').replaceChildren();$('printPlan').classList.add('hidden');
   $('companies').replaceChildren();document.querySelectorAll('.v55-gallery-overlay').forEach(x=>x.remove());
   for(const b of document.querySelectorAll('[data-portal-nav]:not([data-portal-nav="overview"]),[data-v51nav]:not([data-v51nav="overview"])'))b.classList.add('module-off');
   if(!id){$('companies').append(text('p','Nenhuma empresa vinculada ao painel.','notice'));setMessage('');return;}
   $('companies').append(text('p','Consultando registros publicados…','notice'));
   call('clientPortalCompanyData',[token,id],res=>{
    if(requested!==token||sequence!==previewSelection)return;
    $('companies').replaceChildren();
    if(!res?.ok||res.company?.id!==id){setMessage('Não foi possível consultar a empresa.',true);return;}
    const c=res.company;current.previewCompany=c;
    renderCompany(c);vRememberOverviewCopy();
    const visible=document.querySelector('[data-portal-nav="'+activePortalView+'"]');
    if(!visible||visible.classList.contains('module-off')||visible.classList.contains('hidden'))activePortalView='overview';
    vApplyView(activePortalView);setMessage('Dados publicados • integração parcial.');
   },err=>{if(requested===token&&sequence===previewSelection){$('companies').replaceChildren(text('p',err,'error'));setMessage(err,true);}});
  };
  select.onchange=open;open();
 }`);
 patch(/function v51Rerender\(\)\{[^\n]+\}/,`function v51Rerender(){const c=current?.previewCompany;if(c&&c.id===selectedClassicId){$('companies').replaceChildren();renderCompany(c);vRememberOverviewCopy();vApplyView(activePortalView);}}`);
 patch("v5ApplyNav(company);v51MobileNav();","v5ApplyNav(company);v51MobileNav();document.querySelectorAll('[data-v51nav]').forEach(b=>{const k=b.dataset.v51nav;b.classList.toggle('module-off',k!=='overview'&&!v5On(company,k));});");
 patch("const metrics=v54TopMetrics(company);","const metrics=company.permissions?.indicadores===true&&v5On(company,'summary')?v54TopMetrics(company):vNode('div');");
 patch("shell.append(v56HomeDashboard(company));","if(company.permissions?.indicadores===true&&Object.values(company.panelConfig?.home||{}).some(Boolean))shell.append(v56HomeDashboard(company));else shell.append(vMark(vNode('p','notice','Selecione um módulo publicado no menu.'),'overview'));");
 patch("if(v5Home(c,'summary'))host.append(v56AttentionCompact(c));","if(v5Home(c,'summary')&&v5On(c,'actions'))host.append(v56AttentionCompact(c));");
 patch("if(grid.childElementCount)host.append(grid);else host.append(v54Empty('Escolha “Gráfico na Home” na personalização do painel para exibir até 4 resumos visuais aqui.'));","if(grid.childElementCount)host.append(grid);");
 patch(/function v54Safety\(c\)\{[\s\S]*?\n\}/,`function v54Safety(c){return vMark(vNode('p','notice','Consulte as ocorrências publicadas abaixo. A classificação detalhada ainda não está integrada.'),'safety');}`);
 patch(/function v54Corrections\(c\)\{[\s\S]*?\n\}/,`function v54Corrections(c){const box=v54Wrap('corrections','Correções informadas pela empresa','corrections',true);box.append(renderMyEvidence(c));return box;}`);
 patch("function v56ChartData(c,key){","function v56ChartData(c,key){if(c.permissions?.indicadores!==true||['corrections','evidence','safetyObservations'].includes(key))return null;");
 patch(/function auditarTreatmentLoadInbox\(\)\{[\s\S]*?\n\}/,`function auditarTreatmentLoadInbox(){$('auditarTreatmentsThreads').replaceChildren();}`);
 patch("call('clientPortalTreatmentTopics',[token,company],result=>{","call('clientPortalTreatmentTopics',[token,company],result=>{if($('auditarTreatmentsCompany').value!==company)return;");
 patch("call('clientPortalTreatmentList',[token,company,topic],res=>{","call('clientPortalTreatmentList',[token,company,topic],res=>{if($('auditarTreatmentsCompany').value!==company||$('auditarTreatmentsTopic').value!==topic)return;");
 patch("call('clientPortalTreatmentPost',[token,company,topic,entry],res=>{","call('clientPortalTreatmentPost',[token,company,topic,entry],res=>{if($('auditarTreatmentsCompany').value!==company||$('auditarTreatmentsTopic').value!==topic){btn.disabled=false;return;}");
 patch("v55LoadEvidence(c,items=>{let rows=items.slice();","v55LoadEvidence(c,items=>{if(c.id!==selectedClassicId)return;let rows=items.slice();");
 patch("function vSectionJump(key){",`function vSectionJump(key){const button=document.querySelector('[data-portal-nav="'+key+'"]');if(button?.classList.contains('module-off'))return;`);
 patch("function showLogin(message){",`function showLogin(message){previewSelection++;$('printPlan').replaceChildren();$('printPlan').classList.add('hidden');document.querySelectorAll('.v55-gallery-overlay,.v5-config,.v57-dialog-overlay').forEach(x=>x.remove());$('clientBrand').classList.add('hidden');$('clientBrandLogo').removeAttribute('src');$('topUser').textContent='';$('welcome').textContent='';$('mainGreeting').textContent='';$('contextPicker').onchange=null;$('topContext').textContent='Painel Gerencial de SST';$('topUpdate').textContent='';v51Search='';document.getElementById('v51MobileNav')?.remove();`);
 // Avoid previously stored navigation or group mode crossing sessions.
 patch("(sessionStorage.getItem('auditar_portal_mode')||'individual').replace('group-unit','group')","'individual'");
 patch("sessionStorage.getItem('auditar_portal_view')||'overview'","'overview'");
 patch("</style>",".module-off{display:none!important}</style>");
}
if(adminPreview){
 adminOriginalPatches(patch);
 patch('E-mail do cliente','E-mail de acesso');
 patch('Prévia exclusiva para clientes individuais já cadastrados. A Central ADM ainda não está disponível nesta página.','Entre com uma conta já cadastrada. A Central ADM está disponível em integração parcial.');
 patch('Prévia de integração • Cliente individual • Somente módulos conectados.','Prévia de integração • Cliente e Central ADM • Somente módulos conectados.');
}
if(html.includes('google.script.run'))throw Error('Dependência de Apps Script');
new Script(html.split('<script>')[1].split('</script>')[0]);
process.stdout.write(html);

function wireEvidence(form,note,photo,message,submit,companyId,ncId){
 const owner=token;
 const privacy=document.createElement('input');privacy.type='checkbox';
 const label=text('label',' Revisei a foto e confirmo que posso compartilhá-la com a Auditar.');
 label.prepend(privacy);label.hidden=true;form.append(label,message,submit);
 let operationId='';
 photo.onchange=()=>{operationId='';privacy.checked=false;label.hidden=!photo.files.length;};
 note.oninput=()=>{operationId='';};
 async function encode(file){
  if(file.size>2000000||!['image/jpeg','image/png','image/webp'].includes(file.type))throw Error('Use JPEG, PNG ou WebP de até 2 MB.');
  const bitmap=await createImageBitmap(file);
  try{
   const canvas=document.createElement('canvas');
   const max=Math.max(bitmap.width,bitmap.height);
   for(const limit of [2048,1600,1280,960,720]){
    const scale=Math.min(1,limit/max);
    canvas.width=Math.max(1,Math.round(bitmap.width*scale));
    canvas.height=Math.max(1,Math.round(bitmap.height*scale));
    const ctx=canvas.getContext('2d');
    ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);
    ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
    const uri=canvas.toDataURL('image/jpeg',0.88);
    if(uri.startsWith('data:image/jpeg;base64,')&&uri.length<699070)return uri.split(',')[1];
   }
   throw Error('Não foi possível ajustar a foto. Escolha outra imagem.');
  }finally{bitmap.close();}
 }
 form.onsubmit=async evt=>{
  evt.preventDefault();
  if(submit.disabled||token!==owner)return;
  const file=photo.files[0],description=note.value.trim();
  const busy=b=>{for(const field of [submit,note,photo,privacy])field.disabled=b;};
  busy(true);message.textContent='Enviando…';
  const fail=err=>{message.textContent=err;message.className='error';busy(false);};
  try{
   if(!file&&!description)return fail('Informe uma observação ou fotografia.');
   if(file&&!privacy.checked)return fail('Confirme a revisão da foto antes do envio.');
   operationId ||= crypto.randomUUID();
   const data={operationId};
   if(file){
    data.reviewedForPrivacy=privacy.checked;data.confirmed=true;
    data.after=await encode(file);
   }
   if(owner!==token||!form.isConnected)return;
   call('clientPortalSubmitEvidence',[owner,companyId,ncId,description,data],r=>{
    if(!r.ok)return fail('Consulte o histórico antes de repetir.');
    message.textContent=r.message;message.className='ok';
    form.classList.remove('manager-photo-form');
    setTimeout(()=>{if(token===owner)load(true);},1000);
   },fail);
  }catch(err){fail(err.message||'Não foi possível preparar a evidência.');}
 };
}
