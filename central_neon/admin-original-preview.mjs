// The original Central ADM uses these function names and CSS classes.
// Bind only original operations which are already backed by the central SQL.
export function adminOriginalPatches(patch){
 patch("let portalLoading=false,previewSelection=0;","let portalLoading=false,previewSelection=0,adminViewSeq=0;");
 patch("current=res;showDashboard();$('welcome').textContent=res.user.name+' • Empresa cliente';",`current=res;showDashboard();
 if(res.user.role==='admin'){
  v53AdminUser=res.user;v53AdminCompanies=res.companies;v53AdminOpen(v53AdminView==='company'?'companies':v53AdminView);setMessage('Central ADM • integração parcial.');return;
 }
 $('welcome').textContent=res.user.name+' • Empresa cliente';`);
 patch("function showLogin(message){","function showLogin(message){adminViewSeq++;v57AdminPendingCount=0;");
 patch(/function v53AdminOpen\(view\)\{[\s\S]*?\n\}/,`function v53AdminOpen(view){
 if(!v53AdminUser)return;
 adminViewSeq++;v53AdminView=view||'overview';portalMode='individual';current={user:v53AdminUser,companies:v53AdminCompanies};
 $('adminAccess').classList.add('hidden');$('clientForm').classList.add('hidden');$('groupWorkspace').classList.add('hidden');
 $('auditarTreatmentsShell').classList.add('hidden');$('companies').replaceChildren();document.getElementById('v51MobileNav')?.remove();
 v53AdminBar(false);
 if(v53AdminView==='groups')return v53AdminGroups();
 if(v53AdminView==='access')return v53AdminAccess();
 if(v53AdminView==='companies')return v53AdminCompaniesView();
 if(v53AdminView==='validations')return v53AdminValidations();
 if(v53AdminView==='archived')return v53AdminArchived();
 v53AdminOverview();
 }`);
 patch(/function v53AdminOverview\(\)\{[\s\S]*?\n\}/,`function v53AdminOverview(){
 v53AdminHeader('Central Administrativa','Visão geral do servidor central.');
 const host=$('companies'),seq=adminViewSeq,hero=vNode('section','v53-hero'),copy=vNode('div'),acts=vNode('div','v53-hero-actions');
 copy.append(vNode('h2','','Controle do Painel do Cliente'),vNode('p','','Empresas, acessos e registros do sistema Auditar SST.'));
 acts.append(vButton('Ver empresas',()=>v53AdminOpen('companies')),vButton('Consultar validações',()=>v53AdminOpen('validations')),vButton('Consultar grupos',()=>v53AdminOpen('groups')),vButton('Consultar acessos',()=>v53AdminOpen('access')));
 hero.append(copy,acts);host.append(hero);
 const k=vNode('div','v53-admin-kpis');host.append(k);
 const slots=[['companies','Empresas cadastradas'],['activeUsers','Identidades ativas'],['inspections','Inspeções não arquivadas'],['pendingCorrections','Correções pendentes'],['verifiedDocuments','Documentos verificados'],['syncRecords','Registros sincronizados']];
 const cells=slots.map(([,label])=>v53AdminKpi('—',label,'Servidor central'));cells.forEach(x=>k.append(x));
 call('clientPortalAdminOverview',[token],r=>{if(seq!==adminViewSeq)return;slots.forEach(([key],i)=>{const n=r.data?.[key];cells[i].querySelector('b').textContent=Number.isSafeInteger(n)&&n>=0?n:'—';});},e=>{if(seq===adminViewSeq)setMessage(e,true);});
 const sec=vNode('section','v53-section'),head=vNode('div','v53-section-head');head.append(vNode('h3','','Empresas cadastradas'),vButton('Ver todas',()=>v53AdminOpen('companies')));sec.append(head);
 const grid=vNode('div','v53-company-grid');v53AdminCompanies.slice(0,4).forEach(c=>grid.append(v53CompanyCard(c)));sec.append(grid);if(!v53AdminCompanies.length)sec.append(v53EmptyCompanies());host.append(sec);
 }`);
 patch(/function v53EmptyCompanies\(\)\{[\s\S]*?\n\}/,`function v53EmptyCompanies(){const e=vNode('div','v53-empty');e.append(vNode('b','','Nenhuma empresa cadastrada'),vNode('p','','O ambiente de produção inicia sem dados antigos.'));return e;}`);
 patch(/function v53CompanyCard\(c\)\{[\s\S]*?\n\}/,`function v53CompanyCard(c){
 const box=vNode('article','v53-company'),top=vNode('div','v53-company-top'),name=vNode('div');
 name.append(vNode('h4','',c.name),vNode('div','meta',[c.cnpj||'',c.city,c.uf].filter(Boolean).join(' • ')));
 top.append(name,vNode('span','v53-status',c.active?(c.portalArchived?'Painel arquivado':'Cadastrada'):'Inativa'));box.append(top);
 const actions=vNode('div','v53-company-actions');
 if(c.active)actions.append(vButton('Consultar painel',()=>v53OpenCompany(c.id),'secondary'),vButton('Editar cadastro',()=>previewCompanyForm(c),'secondary'));
 if(c.active)actions.append(vButton(c.portalArchived?'Restaurar painel':'Arquivar painel',()=>previewArchivePanel(c.id,c.name,!c.portalArchived),'secondary'));
 actions.append(vButton('Consultar acessos',()=>v53AdminAccess(c.id),'secondary'));box.append(actions);return box;
 }`);
 patch("v53AdminHeader('Empresas','Gerencie os painéis individuais publicados para cada cliente.');","v53AdminHeader('Empresas','Consulte e edite os cadastros no servidor central.');");
 patch("txt.append(vNode('h3','','Empresas publicadas'),vNode('p','',v53AdminCompanies.length+' empresa(s) disponível(is) na conta ADM.'));","txt.append(vNode('h3','','Empresas cadastradas'),vNode('p','',v53AdminCompanies.length+' empresa(s) disponível(is) na conta ADM.'));");
 patch("head.append(txt,search);sec.append(head);","head.append(txt,search,vButton('+ Nova empresa',()=>previewCompanyForm(null)));sec.append(head);");
 patch(/function v53OpenCompany\(id\)\{[\s\S]*?\n\}/,`function v53OpenCompany(id){
 const c=v53AdminCompanies.find(x=>x.id===id&&x.active);if(!c)return;
 const seq=++adminViewSeq;v53AdminView='company';v53AdminHeader(c.name,'Consulta de registros publicados');v53AdminBar(false);
 const host=$('companies');host.replaceChildren(vNode('p','notice','Consultando dados publicados…'));
 call('clientPortalCompanyData',[token,id],r=>{
  if(seq!==adminViewSeq)return;
  const d=r.company;if(!d||d.id!==id){host.replaceChildren(vNode('p','error','Empresa indisponível.'));return;}
  host.replaceChildren(vButton('← Empresas',()=>v53AdminOpen('companies')));
  const k=vNode('div','v53-admin-kpis');[['Inspeções publicadas',d.summary?.inspections],['Pendências abertas',d.summary?.openNcs],['Pendências vencidas',d.summary?.overdueNcs],['Resolvidas',d.summary?.resolvedNcs]].forEach(([label,n])=>k.append(v53AdminKpi(n,label,'Publicações')));host.append(k);
  const box=vNode('section','v53-section');box.append(vNode('h3','','Não conformidades publicadas'),vNode('p','muted','Até 200 registros recentes. Consulta somente leitura.'));
  (d.nonConformities||[]).forEach(n=>{const x=vNode('div','record-line');x.append(vNode('b','',n.title),vNode('small','',[n.status,n.site,n.priority,n.dueDate].filter(Boolean).join(' • ')),vNode('p','',n.description),vNode('p','',n.action||n.recommendation||''));box.append(x);});
  if(!d.nonConformities?.length)box.append(vNode('p','muted','Nenhum registro publicado.'));host.append(box);
  const ins=vNode('section','v53-section');ins.append(vNode('h3','','Inspeções publicadas'),vNode('p','muted','Até 200 registros recentes.'));
  (d.inspections||[]).forEach(n=>{const x=vNode('div','record-line');x.append(vNode('b','',n.title),vNode('small','',[n.site,formatPortalDate(n.date)].filter(Boolean).join(' • ')));ins.append(x);});
  if(!d.inspections?.length)ins.append(vNode('p','muted','Nenhuma inspeção publicada.'));host.append(ins);
 },e=>{if(seq===adminViewSeq)host.replaceChildren(vNode('p','error',e));});
 }`);
 patch(/function v53AdminAccess\(companyId\)\{[\s\S]*?\n\}/,`function v53AdminAccess(companyId){
 const seq=++adminViewSeq;v53AdminView='access';v53AdminHeader('Acessos de clientes','Gerencie permissões de clientes e os vínculos de técnicos já cadastrados.');v53AdminBar(false);
 const host=$('companies');host.replaceChildren(vNode('p','notice','Consultando contas…'));
 call('clientPortalAdminUsers',[token],r=>{
  if(seq!==adminViewSeq)return;
  host.replaceChildren();if(companyId)host.append(vButton('← Todas as contas',()=>v53AdminAccess()));
  const sec=vNode('section','v53-section');sec.append(vNode('h3','','Contas de clientes'));
  const rows=(r.users||[]).filter(x=>!companyId||(x.companyIds||[]).includes(companyId));
  rows.forEach(u=>{const x=vNode('div','record-line');x.append(vNode('b','',u.name),vNode('small','',[u.email,u.active?'Identidade ativa':'Identidade inativa'].filter(Boolean).join(' • ')),vNode('p','',(u.companyIds||[]).map(v53CompanyName).join(' • ')||'Sem vínculo listado'));const labels=Object.entries(u.clientPermissions||{}).filter(([,v])=>v===true).map(([k])=>k);if(labels.length)x.append(vNode('small','','Permissões registradas: '+labels.join(', ')));x.append(vButton('Editar permissões',()=>previewClientPermissionForm(u)));sec.append(x);});if(!rows.length)sec.append(vNode('p','muted','Nenhuma conta de cliente cadastrada.'));host.append(sec);
  if(!companyId){const staff=vNode('section','v53-section');staff.append(vNode('h3','','Usuários da Auditar'));const users=(r.staff||[]).filter(u=>u.role!=='cliente');users.forEach(u=>{const x=vNode('div','record-line');x.append(vNode('b','',u.name),vNode('small','',[u.role||'Sem perfil',u.active&&u.legacyActive?'Ativo':'Inativo'].join(' • ')));if(u.role==='tecnico')x.append(vButton('Editar técnico',()=>previewTechnicianForm(u.id)));staff.append(x);});if(!users.length)staff.append(vNode('p','muted','Nenhum usuário cadastrado.'));host.append(staff);}
 },e=>{if(seq===adminViewSeq)host.replaceChildren(vNode('p','error',e));});
 }`);
 // Original functions are one-line declarations; replace only their source line.
 patch(/function v53AdminValidations\(\)\{[^\n]+\}/,`function v53AdminValidations(){
 const seq=++adminViewSeq;v53AdminView='validations';v53AdminHeader('Validações','Confira as correções e registre a decisão técnica.');v53AdminBar(false);
 const host=$('companies');host.replaceChildren(vNode('p','notice','Consultando correções…'));
 call('clientPortalAdminPendingValidations',[token],r=>{if(seq!==adminViewSeq)return;host.replaceChildren();const sec=vNode('section','v53-section');sec.append(vNode('h3','','Correções pendentes'));const rows=r.items||[];v57AdminPendingCount=rows.length;v57AdminRefreshNav();rows.forEach(i=>{const x=vNode('div','record-line');x.append(vNode('b','',i.companyName),vNode('small','',[formatPortalDate(i.date),i.hasPhoto?'Com foto':'Sem foto'].join(' • ')),vNode('p','',i.note||''),vButton('Conferir evidência',()=>previewReviewCorrection(i),'secondary'));sec.append(x);});if(!rows.length)sec.append(vNode('p','muted','Nenhuma correção aguardando validação.'));host.append(sec);},e=>{if(seq===adminViewSeq)host.replaceChildren(vNode('p','error',e));});
 }`);
 patch(/function v53AdminArchived\(\)\{[^\n]+\}/,`function v53AdminArchived(){
 const seq=++adminViewSeq;v53AdminView='archived';v53AdminHeader('Painéis arquivados','Os painéis arquivados ficam ocultos do cliente. Os dados do aplicativo permanecem preservados.');v53AdminBar(false);
 const host=$('companies');host.replaceChildren(vNode('p','notice','Consultando arquivados…'));
 call('clientPortalAdminArchivedPanels',[token],r=>{if(seq!==adminViewSeq)return;host.replaceChildren();const sec=vNode('section','v53-section');sec.append(vNode('h3','','Arquivados'));(r.items||[]).forEach(i=>{const x=vNode('div','record-line');x.append(vNode('b','',i.name),vNode('small','',[i.cnpj,formatPortalDate(i.archivedAt)].filter(Boolean).join(' • ')),vNode('p','',i.reason||''),vButton('Restaurar painel',()=>previewArchivePanel(i.companyId,i.name,false),'secondary'));sec.append(x);});if(!r.items?.length)sec.append(vNode('p','muted','Nenhum painel arquivado.'));host.append(sec);},e=>{if(seq===adminViewSeq)host.replaceChildren(vNode('p','error',e));});
 }`);
 patch(/function v53AdminGroups\(\)\{[\s\S]*?\n\}/,`function v53AdminGroups(){
 const seq=++adminViewSeq;v53AdminView='groups';v53AdminHeader('Grupos empresariais','Consulta dos grupos e estabelecimentos já cadastrados. Edição ainda indisponível.');v53AdminBar(false);
 const host=$('companies');host.replaceChildren(vNode('p','notice','Consultando grupos…'));
 call('agBootstrap',[token],r=>{if(seq!==adminViewSeq)return;host.replaceChildren();(r.groups||[]).forEach(g=>{const sec=vNode('section','v53-section');sec.append(vNode('h3','',g.name));if(g.notes)sec.append(vNode('p','',g.notes));const units=(r.units||[]).filter(u=>u.groupId===g.id);units.forEach(u=>{const x=vNode('div','record-line');x.append(vNode('b','',u.name),vNode('small','',[u.cnpj,u.city,u.state].filter(Boolean).join(' • ')));sec.append(x);});if(!units.length)sec.append(vNode('p','muted','Nenhum estabelecimento cadastrado.'));host.append(sec);});if(!r.groups?.length)host.append(vNode('p','notice','Nenhum grupo cadastrado.'));},e=>{if(seq===adminViewSeq)host.replaceChildren(vNode('p','error',e));});
 }`);
 patch("function v57Modal(title,bodyText){",previewCompanyForm.toString()+'\n'+previewClientPermissionForm.toString()+'\n'+previewTechnicianForm.toString()+'\n'+previewArchivePanel.toString()+'\n'+previewReviewCorrection.toString()+"\nfunction v57Modal(title,bodyText){");
}

function previewCompanyForm(company){
 const owner=token,seq=adminViewSeq;
 const modal=v57Modal(company?'Editar cadastro da empresa':'Cadastrar empresa','Os dados serão gravados diretamente no servidor central.');
 const form=document.createElement('form'),fields={};
 for(const [key,label,max] of [['name','Nome da empresa',200],['cnpj','CNPJ (opcional)',18],['city','Cidade (opcional)',120],['uf','UF (opcional)',2]]){
  const l=document.createElement('label'),i=document.createElement('input');l.textContent=label;i.maxLength=max;i.value=company?.[key]||'';i.required=key==='name';l.append(i);form.append(l);fields[key]=i;
 }
 const status=vNode('p','muted'),row=vNode('div','row'),cancel=vButton('Cancelar',()=>modal.overlay.remove()),save=vButton('Salvar cadastro',()=>{},'');save.type='submit';row.append(cancel,save);form.append(status,row);modal.dialog.append(form);
 const legacyId='web_'+crypto.randomUUID();
 form.onsubmit=e=>{
  e.preventDefault();if(token!==owner||seq!==adminViewSeq||save.disabled)return;
  const data={name:fields.name.value.trim(),cnpj:fields.cnpj.value.replace(/\D/g,'')||null,city:fields.city.value.trim()||null,uf:fields.uf.value.trim().toUpperCase()||null,...(!company?{legacyId}:{})};
  save.disabled=true;cancel.disabled=true;status.textContent='Salvando…';
  call('clientPortalAdminCompanySave',[token,company?.id??null,data],r=>{
   if(token!==owner||seq!==adminViewSeq)return;save.disabled=false;cancel.disabled=false;if(!r?.ok){status.textContent='Cadastro não confirmado.';return;}modal.overlay.remove();v53AdminView='companies';load(false);
  },err=>{if(token===owner&&seq===adminViewSeq){save.disabled=false;cancel.disabled=false;status.textContent=err;status.className='error';}});
 };
}

function previewClientPermissionForm(user){
 const owner=token,seq=adminViewSeq,modal=v57Modal('Editar permissões • '+user.name,'Alterações aplicadas aos vínculos existentes desta conta.');
 const form=document.createElement('form'),fields={};
 const labels={indicadores:'Indicadores',naoConformidades:'Não conformidades',acoesCorretivas:'Ações corretivas',relatorios:'Relatórios',enviarEvidencia:'Enviar evidências',tratativas:'Tratativas'};
 for(const [key,label] of Object.entries(labels)){
  const l=document.createElement('label'),i=document.createElement('input');i.type='checkbox';i.checked=user.clientPermissions?.[key]===true;l.append(i,document.createTextNode(' '+label));form.append(l);fields[key]=i;
 }
 const status=vNode('p','muted'),row=vNode('div','row'),cancel=vButton('Cancelar',()=>modal.overlay.remove()),save=vButton('Salvar permissões',()=>{},'');save.type='submit';row.append(cancel,save);form.append(status,row);modal.dialog.append(form);
 form.onsubmit=e=>{
  e.preventDefault();if(token!==owner||seq!==adminViewSeq||save.disabled||!modal.overlay.isConnected)return;
  const data=Object.fromEntries(Object.entries(fields).map(([k,i])=>[k,i.checked]));
  save.disabled=true;cancel.disabled=true;status.textContent='Salvando…';
  call('clientPortalAdminSaveClientPermissions',[token,user.id,data],r=>{
   if(token!==owner||seq!==adminViewSeq)return;save.disabled=false;cancel.disabled=false;
   if(!r?.ok){status.textContent='Alteração não confirmada.';return;}
   modal.overlay.remove();v53AdminAccess();setMessage('Permissões atualizadas.');
  },err=>{if(token===owner&&seq===adminViewSeq){save.disabled=false;cancel.disabled=false;status.textContent=err;status.className='error';}});
 };
}
function previewTechnicianForm(id){
 const owner=token,seq=adminViewSeq,modal=v57Modal('Editar técnico','Carregando cadastro…');
 const status=vNode('p','muted');modal.dialog.append(status);
 const valid=()=>token===owner&&seq===adminViewSeq&&modal.overlay.isConnected;
 call('clientPortalAdminTechnicianDetail',[token,id],r=>{
  if(!valid())return;
  if(r.editable!==true){status.textContent='Este cadastro não pode ser editado por esta conta.';modal.dialog.append(vButton('Fechar',()=>modal.overlay.remove()));return;}
  status.textContent='';const form=document.createElement('form');
  const nl=document.createElement('label'),name=document.createElement('input');nl.textContent='Nome';name.required=true;name.minLength=3;name.maxLength=200;name.value=r.name;nl.append(name);form.append(nl);
  const al=document.createElement('label'),active=document.createElement('input');active.type='checkbox';active.checked=r.active;al.append(active,document.createTextNode(' Conta ativa'));form.append(al,vNode('strong','','Empresas vinculadas'));
  const fields=[];
  v53AdminCompanies.filter(c=>c.active||r.companyIds.includes(c.id)).forEach(c=>{const l=document.createElement('label'),i=document.createElement('input');i.type='checkbox';i.checked=r.companyIds.includes(c.id);l.append(i,document.createTextNode(' '+c.name+(c.active?'':' (inativa)')));form.append(l);fields.push([c.id,i]);});
  if(r.companyIds.some(cid=>!fields.some(([id])=>id===cid))){status.textContent='Vínculos incompletos; edição bloqueada.';return;}
  const row=vNode('div','row'),cancel=vButton('Cancelar',()=>modal.overlay.remove()),save=vButton('Salvar cadastro',()=>{},'');save.type='submit';row.append(cancel,save);form.append(row);modal.dialog.append(form);
  form.onsubmit=e=>{
   e.preventDefault();if(!valid()||save.disabled)return;
   const companyIds=fields.filter(([,i])=>i.checked).map(([id])=>id);
   if(!companyIds.length){status.textContent='Selecione ao menos uma empresa.';return;}
   save.disabled=true;cancel.disabled=true;status.textContent='Salvando…';
   call('clientPortalAdminTechnicianSave',[token,id,{name:name.value.trim(),companyIds,active:active.checked}],r=>{
    if(!valid())return;save.disabled=false;cancel.disabled=false;if(!r?.ok){status.textContent='Alteração não confirmada.';return;}
    modal.overlay.remove();v53AdminAccess();setMessage('Cadastro técnico atualizado.');
   },err=>{if(valid()){save.disabled=false;cancel.disabled=false;status.textContent=err;status.className='error';}});
  };
 },err=>{if(valid()){status.textContent=err;status.className='error';}});
}


function previewArchivePanel(id,name,archived){
 const owner=token,seq=adminViewSeq,modal=v57Modal(archived?'Arquivar painel':'Restaurar painel',archived?'O painel ficará oculto do cliente. Os dados, fotos, histórico e sincronização serão preservados.':'O painel voltará a ficar disponível aos clientes já autorizados.');
 modal.dialog.append(vNode('p','',name));
 const form=document.createElement('form'),reason=document.createElement('input');reason.maxLength=1000;reason.placeholder='Motivo (opcional)';
 if(archived){const label=document.createElement('label');label.textContent='Motivo';label.append(reason);form.append(label);}
 const status=vNode('p','muted'),row=vNode('div','row'),cancel=vButton('Cancelar',()=>modal.overlay.remove()),save=vButton(archived?'Arquivar painel':'Restaurar painel',()=>{},'');save.type='submit';
 row.append(cancel,save);form.append(status,row);modal.dialog.append(form);
 const current=()=>token===owner&&adminViewSeq===seq&&modal.overlay.isConnected;
 form.onsubmit=e=>{
  e.preventDefault();if(!current()||save.disabled)return;
  save.disabled=true;cancel.disabled=true;status.textContent='Salvando…';
  call(archived?'clientPortalAdminArchivePanel':'clientPortalAdminRestorePanel',[owner,id,reason.value],r=>{
   if(!current())return;save.disabled=false;cancel.disabled=false;
   if(r?.ok!==true||r.companyId!==id||r.archived!==archived){status.textContent='Alteração não confirmada.';return;}
   modal.overlay.remove();const c=v53AdminCompanies.find(c=>c.id===id);if(c)c.portalArchived=archived;v53AdminOpen(archived?'archived':'companies');setMessage(archived?'Painel arquivado. Dados preservados.':'Painel restaurado.');
  },err=>{if(current()){save.disabled=false;cancel.disabled=false;status.textContent=err;status.className='error';}});
 };
}


function previewReviewCorrection(item){
 const owner=token,seq=adminViewSeq,modal=v57Modal('Conferir correção','A decisão será registrada na Central. A aprovação conclui a não conformidade; a devolução a reabre.');
 const valid=()=>token===owner&&seq===adminViewSeq&&modal.overlay.isConnected;
 modal.dialog.append(vNode('h3','',item.companyName),vNode('p','muted','Ocorrência: '+item.ncId),vNode('p','',item.note||''));
 const title=vNode('p','notice','Consultando evidência…'),close=vButton('Fechar',()=>modal.overlay.remove(),'secondary');
 modal.dialog.append(title,close);
 // The original company catalogue supplies the finding title when present.
 call('clientPortalCompanyData',[owner,item.companyId],r=>{
  if(!valid())return;const nc=r.company?.nonConformities?.find(f=>f.id===item.ncId);
  if(nc){modal.dialog.insertBefore(vNode('p','',nc.title||nc.description||''),title);}
 },()=>{});
 call('clientPortalAdminEvidenceDetail',[owner,item.companyId,item.ncId,item.id],r=>{
  if(!valid())return;
  const row=r.correction;if(row?.id!==item.id||row.status!=='pending'){title.textContent='Esta correção não está mais pendente. Atualize a lista.';return;}
  title.textContent='Descrição registrada: '+(row.description||'Sem descrição');
  const photoBox=vNode('div','row'),status=vNode('p','muted');
  const form=document.createElement('form'),decision=document.createElement('select'),reason=document.createElement('textarea'),confirm=document.createElement('input');
  for(const [value,label] of [['','Selecione a decisão'],['approved','Validar e concluir NC'],['rejected','Devolver e reabrir NC']]){
   const o=document.createElement('option');o.value=value;o.textContent=label;decision.append(o);
  }
  decision.required=true;reason.maxLength=4000;reason.rows=3;reason.placeholder='Motivo obrigatório para devolução';confirm.type='checkbox';
  const dl=document.createElement('label');dl.textContent='Decisão';dl.append(decision);
  const rl=document.createElement('label');rl.textContent='Observação / motivo';rl.append(reason);
  const cl=document.createElement('label');cl.append(confirm,document.createTextNode(' Conferi a evidência e confirmo a decisão.'));
  const save=vButton('Registrar decisão',()=>{},'');save.type='submit';save.disabled=true;
  let remaining=row.photos.length,photoFailed=false,pending=false,previous=null,operationId=null;
  const sync=()=>{save.disabled=pending||remaining>0||photoFailed||!confirm.checked||!decision.value||decision.value==='rejected'&&!reason.value.trim();};
  decision.onchange=()=>{confirm.checked=false;sync();};reason.oninput=sync;confirm.onchange=sync;
  if(!row.photos.length){photoBox.append(vNode('p','muted','Correção registrada sem fotografia.'));}
  else for(const photo of row.photos){
   const figure=document.createElement('figure'),caption=vNode('figcaption','',photo.kind==='before'?'Antes':'Depois'),img=document.createElement('img');
   img.alt=caption.textContent;img.style.width='100%';img.style.maxWidth='480px';img.style.borderRadius='8px';img.style.objectFit='contain';figure.style.margin='6px 0';figure.append(caption,img);photoBox.append(figure);
   const failed=()=>{if(!valid())return;photoFailed=true;status.textContent='Não foi possível conferir todas as fotografias. Feche e tente novamente.';status.className='error';sync();};
   img.onload=()=>{if(valid()){remaining--;sync();}};img.onerror=failed;
   call('clientPortalAdminEvidencePhoto',[owner,item.companyId,item.ncId,item.id,photo.kind],p=>{
    if(!valid())return;
    if(p?.ok!==true||p.mimeType!=='image/jpeg'||typeof p.base64!=='string'||!/^[A-Za-z0-9+/]+={0,2}$/.test(p.base64)){failed();return;}
    img.src='data:image/jpeg;base64,'+p.base64;
   },failed);
  }
  form.append(dl,rl,cl,status,save);modal.dialog.insertBefore(photoBox,close);modal.dialog.insertBefore(form,close);
  form.onsubmit=e=>{
   e.preventDefault();if(!valid()||save.disabled)return;
   const payload={decision:decision.value,reason:reason.value.trim(),confirmed:true};
   const signature=JSON.stringify(payload);if(signature!==previous){previous=signature;operationId=crypto.randomUUID();}
   pending=true;sync();decision.disabled=reason.disabled=confirm.disabled=close.disabled=true;status.className='muted';status.textContent='Registrando decisão…';
   call('clientPortalAdminReviewEvidence',[owner,item.companyId,item.ncId,item.id,{...payload,operationId}],answer=>{
    if(!valid())return;
    if(answer?.ok!==true||answer.correctionId!==item.id||answer.decision!==payload.decision){pending=false;decision.disabled=reason.disabled=confirm.disabled=close.disabled=false;status.textContent='Decisão não confirmada. Atualize a lista.';sync();return;}
    modal.overlay.remove();v53AdminOpen('validations');setMessage(payload.decision==='approved'?'Correção validada. Não conformidade concluída.':'Correção devolvida. Não conformidade reaberta.');
   },err=>{if(valid()){pending=false;decision.disabled=reason.disabled=confirm.disabled=close.disabled=false;status.className='error';status.textContent=err+' Atualize a lista se a decisão já tiver sido registrada.';sync();}});
  };
 },err=>{if(valid()){title.className='error';title.textContent=err;}});
}
