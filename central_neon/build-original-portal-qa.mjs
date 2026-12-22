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
return createPortalBridge(fetch,()=>showLogin('Acesso não autorizado.'),undefined,{allowPublishedMedia:${process.argv.includes('--published-media')}});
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
