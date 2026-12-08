
(function(){
'use strict';
const $=id=>document.getElementById(id);
let token=sessionStorage.getItem('auditar_client_portal_session')||'';
let current=null;
let v53AdminCompanies=[];
let v53AdminUser=null;
let v53AdminView='overview';
let v53AdminSelectedCompanyId='';
let v57AdminPendingCount=0;
let v57FullLoadBusy=false;

let activePortalView=sessionStorage.getItem('auditar_portal_view')||'overview';
const text=(tag,value,cls)=>{const e=document.createElement(tag);e.textContent=String(value==null?'':value);if(cls)e.className=cls;return e;};
function call(name,args,onSuccess,onFailure){window.AuditarTransport.call(name,args,onSuccess,onFailure);}
function setMessage(value, bad){
 const el=$('status');el.textContent=value||'';el.className=bad?'error':'muted';
}
let loginBusyTimer=null;
function setLoginBusy(busy,phase){
 const button=$('enter'),label=$('enterLabel'),progress=$('loginProgress'),
  title=$('loginProgressTitle'),detail=$('loginProgressText'),email=$('email'),password=$('password');
 if(loginBusyTimer){clearTimeout(loginBusyTimer);loginBusyTimer=null;}
 if(!button)return;
 if(busy){
  button.disabled=true;button.classList.add('auditar-entering');
  if(label)label.textContent='Entrando no painel…';
  if(progress)progress.classList.remove('hidden');
  if(title)title.textContent=phase==='loading'?'Acesso confirmado. Preparando seu painel…':'Entrando no painel…';
  if(detail)detail.textContent=phase==='loading'
   ?'Abrindo a estrutura do painel. Os detalhes serão carregados em segundo plano.'
   :'Validando seu usuário e sua senha com segurança.';
  if(email)email.disabled=true;if(password)password.disabled=true;
  loginBusyTimer=setTimeout(()=>{
   if(detail&&!progress.classList.contains('hidden'))
    detail.textContent='Ainda estamos carregando suas informações. Você não precisa clicar novamente.';
  },7000);
 }else{
  button.disabled=false;button.classList.remove('auditar-entering');
  if(label)label.textContent='Acessar meu painel';
  if(progress)progress.classList.add('hidden');
  if(email)email.disabled=false;if(password)password.disabled=false;
 }
}
function showLogin(message){
 setLoginBusy(false);v57SetAdminCentralMode(false);
 token='';current=null;portalMode='individual';groupState=null;selectedGroupId='';selectedUnitId='';sessionStorage.removeItem('auditar_client_portal_session');sessionStorage.removeItem('auditar_portal_mode');sessionStorage.removeItem('auditar_portal_unit');$('groupWorkspace').classList.add('hidden');
 $('dashboard').classList.add('hidden');$('logout').classList.add('hidden');$('login').classList.remove('hidden');
 const ab=document.getElementById('v53AdminBar')||document.getElementById('v53AdminBar');if(ab)ab.remove();const al=document.getElementById('v52AdminLoading');if(al)al.remove();v53AdminCompanies=[];v53AdminUser=null;v53AdminView='overview';v53AdminSelectedCompanyId='';$('adminAccess').classList.add('hidden');$('adminAccess').classList.remove('v52-collapsed');$('clientPassword').value='';
  $('loginError').textContent=message||'';$('contextPickerLabel').classList.add('hidden');$('auditarTreatmentsShell').classList.add('hidden');
}
function showDashboard(){
 setLoginBusy(false);
 $('login').classList.add('hidden');$('dashboard').classList.remove('hidden');$('logout').classList.remove('hidden');
}

function v57SetAdminCentralMode(on){
 document.body.classList.toggle('v57-admin-central',!!on);
 const nav=document.querySelector('.portal-nav nav');if(!nav)return;
 nav.querySelectorAll('.v57-admin-side').forEach(n=>n.remove());
 if(!on)return;
 [['overview','⌂','Visão geral'],['companies','▥','Empresas'],['validations','✓','Validações'],['groups','▦','Grupos'],['access','◎','Acessos'],['archived','◴','Arquivados']].forEach(([key,icon,label])=>{
  const b=vNode('button','v57-admin-side'+(v53AdminView===key?' v57-active':''));b.type='button';b.dataset.v57AdminSide=key;b.append(vNode('span','',icon),vNode('span','',label));if(key==='validations'&&v57AdminPendingCount>0)b.append(vNode('span','v57-admin-badge',String(v57AdminPendingCount)));b.onclick=()=>v53AdminOpen(key);nav.append(b);
 });
}
function v57AdminRefreshNav(){if(document.body.classList.contains('v57-admin-central'))v57SetAdminCentralMode(true);}
function v53AdminBar(showLoading=false){
 let bar=document.getElementById('v53AdminBar');
 if(!bar){
  bar=vNode('div','v53-adminbar');bar.id='v53AdminBar';
  const copy=vNode('div','v53-adminbar-copy');copy.append(vNode('strong','','Central Administrativa Auditar'),vNode('small','','Gerencie empresas, grupos, acessos e painéis sem misturar com a visão do cliente.'));
  const tabs=vNode('div','v53-admin-tabs');
  [['overview','Visão geral'],['companies','Empresas'],['validations','Validações'],['groups','Grupos'],['access','Acessos'],['archived','Arquivados']].forEach(([key,label])=>{
    const b=vButton(label,()=>v53AdminOpen(key),'secondary');b.dataset.v53AdminTab=key;tabs.append(b);
  });
  bar.append(copy,tabs);
  const welcome=$('dashboard')&&$('dashboard').querySelector('.welcome-strip');if(welcome)welcome.insertAdjacentElement('afterend',bar);
 }
 document.querySelectorAll('[data-v53-admin-tab]').forEach(b=>b.classList.toggle('v53-active',b.dataset.v53AdminTab===v53AdminView));
 let loading=document.getElementById('v52AdminLoading');
 if(showLoading&&!loading){loading=vNode('div','v52-admin-loading');loading.id='v52AdminLoading';loading.append(vNode('span','v52-spinner'),vNode('span','','Conta ADM liberada. Carregando empresas e indicadores…'));bar.insertAdjacentElement('afterend',loading);}
 if(!showLoading&&loading)loading.remove();
 return bar;
}
function v52AdminBar(showLoading=false){return v53AdminBar(showLoading);}


function v53CompanyName(id){
 const c=v53AdminCompanies.find(x=>x.id===String(id||''));
 return c&&c.name?c.name:(id||'Empresa não identificada');
}
function v53AdminHeader(title,subtitle){
 v57SetAdminCentralMode(true);
 $('mainGreeting').textContent=title;$('welcome').textContent=subtitle||'';
 $('contextPickerLabel').classList.add('hidden');$('contextPicker').replaceChildren();
 $('groupWorkspace').classList.add('hidden');$('adminAccess').classList.add('v52-collapsed');
 vHeaderContext('Central Administrativa Auditar');
 const brand=$('clientBrand'),img=$('clientBrandLogo'),fb=$('clientBrandFallback');
 if(brand){brand.classList.remove('hidden');if(img)img.classList.add('hidden');if(fb){fb.classList.remove('hidden');fb.textContent='ADM';}}
 vSetNavigation(false,false);
}
function v53AdminKpi(value,label,hint){
 const c=vNode('div','v53-kpi');c.append(vNode('b','',value==null?'—':value),vNode('span','',label),vNode('small','',hint||''));return c;
}
function v53AdminOpen(view){
 if(!v53AdminUser)return;
 v53AdminView=view||'overview';portalMode='individual';sessionStorage.setItem('auditar_portal_mode','individual');
 current={user:v53AdminUser,companies:v53AdminCompanies};
 $('adminAccess').classList.add('v52-collapsed');$('groupWorkspace').classList.add('hidden');$('companies').replaceChildren();
 v53AdminBar(false);
 if(v53AdminView==='groups'){v53AdminGroups();return;}
 if(v53AdminView==='access'){v53AdminAccess();return;}
 if(v53AdminView==='companies'){v53AdminCompaniesView();return;}
 if(v53AdminView==='validations'){v53AdminValidations();return;}
 if(v53AdminView==='archived'){v53AdminArchived();return;}
 v53AdminOverview();
}
function v53AdminOverview(){
 v53AdminHeader('Central Administrativa','Visão geral das empresas acompanhadas pela Auditar.');
 const host=$('companies'),companies=v53AdminCompanies;
 const hero=vNode('section','v53-hero'),copy=vNode('div');copy.append(vNode('h2','','Controle do Painel do Cliente'),vNode('p','','Abra uma empresa, configure o que o cliente verá ou gerencie grupos e acessos.'));
 const acts=vNode('div','v53-hero-actions');acts.append(vButton('Ver empresas',()=>v53AdminOpen('companies')),vButton('Validar correções',()=>v53AdminOpen('validations')),vButton('Gerenciar grupos',()=>v53AdminOpen('groups')),vButton('Gerenciar acessos',()=>v53AdminOpen('access')));hero.append(copy,acts);host.append(hero);
 const workers=companies.reduce((t,c)=>t+Number(c.management&&c.management.workforce&&c.management.workforce.active||0),0);
 const opportunities=companies.reduce((t,c)=>t+Number(c.management&&c.management.improvements&&c.management.improvements.open||0),0);
 const improvements=companies.reduce((t,c)=>t+Number(c.management&&c.management.improvements&&c.management.improvements.executed||0),0);
 const pendingValidation=companies.reduce((t,c)=>t+Number(c.evidenceSummary&&c.evidenceSummary.pending||0),0);
 const openNcs=companies.reduce((t,c)=>t+Number(c.summary&&c.summary.openNcs||0),0);
 const k=vNode('div','v53-admin-kpis');
 const groupKpi=v53AdminKpi('—','Grupos empresariais','Carregando em segundo plano'),accessKpi=v53AdminKpi('—','Acessos de clientes','Carregando em segundo plano');
 groupKpi.id='v53GroupCount';accessKpi.id='v53AccessCount';
 const workersKpi=v53AdminKpi(workers||'—','Trabalhadores','Ativos cadastrados');workersKpi.id='v57WorkersTotal';const pendingKpi=v53AdminKpi(pendingValidation,'Aguardando Auditar','Correções para validar');pendingKpi.style.cursor='pointer';pendingKpi.onclick=()=>v53AdminOpen('validations');k.append(v53AdminKpi(companies.length,'Empresas publicadas','Disponíveis no portal'),groupKpi,accessKpi,workersKpi,v53AdminKpi(openNcs,'Pendências abertas','Nas empresas publicadas'),pendingKpi);host.append(k);
 call('agBootstrap',[token],r=>{const card=document.getElementById('v53GroupCount');if(card&&r&&r.ok){card.querySelector('b').textContent=(r.groups||[]).length;card.querySelector('small').textContent='Grupos cadastrados';}},()=>{});
 call('clientPortalAdminUsers',[token],r=>{const card=document.getElementById('v53AccessCount');if(card&&r&&r.ok){card.querySelector('b').textContent=(r.users||[]).length;card.querySelector('small').textContent='Contas cadastradas';}},()=>{});
 call('clientPortalAdminStats',[token],r=>{if(!r||!r.ok)return;const total=document.getElementById('v57WorkersTotal');if(total)total.querySelector('b').textContent=r.totalWorkers;Object.keys(r.companies||{}).forEach(id=>document.querySelectorAll('[data-v57-workers="'+id+'"]').forEach(el=>el.textContent=r.companies[id].active));},()=>{});
 const sec=vNode('section','v53-section'),head=vNode('div','v53-section-head'),txt=vNode('div');txt.append(vNode('h3','','Empresas acompanhadas'),vNode('p','','Acesse rapidamente as empresas com painel publicado.'));head.append(txt,vButton('Ver todas',()=>v53AdminOpen('companies'),'secondary'));sec.append(head);
 const grid=vNode('div','v53-company-grid');companies.slice(0,4).forEach(c=>grid.append(v53CompanyCard(c)));sec.append(grid);if(!companies.length)sec.append(v53EmptyCompanies());host.append(sec);
}
function v53EmptyCompanies(){
 const e=vNode('div','v53-empty');e.append(vNode('b','','Nenhuma empresa publicada disponível'),vNode('p','','A conta ADM só lista aqui empresas cujo painel já foi publicado pela Central Auditar.'));return e;
}
function v53CompanyCard(c){
 const box=vNode('article','v53-company'),top=vNode('div','v53-company-top'),name=vNode('div'),pending=Number(c.evidenceSummary&&c.evidenceSummary.pending||0);if(pending>0)box.classList.add('v57-pending');
 name.append(vNode('h4','',c.name||'Empresa'),vNode('div','meta',[c.cnpj?formatCpfCnpj(c.cnpj):'',c.city,c.uf,c.updatedAt?'Atualizado '+formatPortalDate(c.updatedAt):''].filter(Boolean).join(' • ')));
 top.append(name,vNode('span','v53-status','Painel publicado'));box.append(top);
 const mg=c.management||{},wf=mg.workforce||{},sum=c.summary||{},ev=c.evidenceSummary||{},cfg=v5Config(c),k=vNode('div','v53-company-kpis');
 [['Trabalhadores',wf.active,'workers'],['Pendências',sum.openNcs,''],['Aguard. Auditar',ev.pending||0,'pending'],['Módulos ativos',Object.keys(cfg.modules||{}).filter(x=>cfg.modules[x]!==false).length,'']].forEach(([l,n,kind])=>{const x=vNode('div','v53-mini'+(kind==='pending'&&Number(n)>0?' pending':'')),b=vNode('b','',n==null?'—':n);if(kind==='workers')b.dataset.v57Workers=c.id;x.append(b,vNode('span','',l));k.append(x);});box.append(k);
 const a=vNode('div','v53-company-actions');a.append(vButton('Abrir painel',()=>v53OpenCompany(c.id),'secondary'),vButton('⚙ Personalizar',()=>v5ConfigDialog('company',c.id,c.name),'secondary'),vButton('Acessos',()=>v53AdminAccess(c.id),'secondary'));
 const more=document.createElement('details');more.className='v57-company-more';const summary=document.createElement('summary');summary.textContent='Mais ▾';const menu=vNode('div','v57-more-menu');menu.append(vButton('Copiar configuração',()=>{more.removeAttribute('open');v57CopyConfigDialog(c);},'secondary'),vButton('Excluir painel do portal',()=>{more.removeAttribute('open');v57ArchiveDialog(c);},'v57-danger'));more.append(summary,menu);a.append(more);box.append(a);return box;
}
function v53AdminCompaniesView(){
 v53AdminHeader('Empresas','Gerencie os painéis individuais publicados para cada cliente.');
 const host=$('companies'),sec=vNode('section','v53-section'),head=vNode('div','v53-section-head'),txt=vNode('div'),search=vNode('div','v53-search'),input=document.createElement('input');
 txt.append(vNode('h3','','Empresas publicadas'),vNode('p','',v53AdminCompanies.length+' empresa(s) disponível(is) na conta ADM.'));
 input.type='search';input.placeholder='Buscar empresa, CNPJ ou cidade';search.append(input);head.append(txt,search);sec.append(head);
 const grid=vNode('div','v53-company-grid');v53AdminCompanies.forEach(c=>{const card=v53CompanyCard(c);card.dataset.search=[c.name,c.cnpj,c.city,c.uf].filter(Boolean).join(' ').toLowerCase();grid.append(card);});sec.append(grid);
 if(!v53AdminCompanies.length)sec.append(v53EmptyCompanies());
 input.oninput=()=>{const q=input.value.trim().toLowerCase();grid.querySelectorAll('.v53-company').forEach(card=>card.classList.toggle('hidden',!!q&&!card.dataset.search.includes(q)));};
 host.append(sec);
}
function v53OpenCompany(id){
 const company=v53AdminCompanies.find(c=>c.id===id);if(!company)return setMessage('Empresa não encontrada no painel publicado.',true);
 if(company.dataLevel!=='full'){
  v53AdminView='company';v53AdminSelectedCompanyId=id;v57SetAdminCentralMode(false);$('companies').replaceChildren(vNode('div','v57-fast-note','Carregando os detalhes desta empresa…'));setMessage('Abrindo '+(company.name||'empresa')+'…');
  call('clientPortalCompanyData',[token,id],res=>{if(!res||!res.ok){setMessage(res&&res.message||'Não foi possível abrir a empresa.',true);v53AdminOpen('companies');return;}const pos=v53AdminCompanies.findIndex(x=>x.id===id);if(pos>=0)v53AdminCompanies[pos]=res.company;v53OpenCompany(id);},err=>{setMessage(err,true);v53AdminOpen('companies');});return;
 }
 v53AdminView='company';v53AdminSelectedCompanyId=id;portalMode='individual';current={user:v53AdminUser,companies:v53AdminCompanies};
 $('groupWorkspace').classList.add('hidden');$('adminAccess').classList.add('v52-collapsed');$('companies').replaceChildren();v57SetAdminCentralMode(false);
 const crumb=vNode('div','v53-breadcrumb');crumb.append(vButton('← Central ADM',()=>v53AdminOpen('companies'),'secondary'),vNode('span','',company.name));$('companies').append(crumb);
 selectedClassicId=id;renderCompany(company);v53AdminBar(false);$('mainGreeting').textContent=company.name;$('welcome').textContent='Painel individual aberto em modo administrador.';vHeaderContext(company.name,company.updatedAt);v57SetAdminCentralMode(false);$('contextPickerLabel').classList.remove('hidden');
 const select=$('contextPicker');select.replaceChildren();v53AdminCompanies.forEach(c=>{const o=vNode('option','',c.name+' • '+(c.cnpj?formatCpfCnpj(c.cnpj):c.city||''));o.value=c.id;select.append(o);});select.value=id;select.onchange=()=>v53OpenCompany(select.value);vRememberOverviewCopy();vApplyView(activePortalView);
}
function v53AdminAccess(companyId){
 v53AdminView='access';v53AdminHeader('Acessos de clientes','Crie, edite e vincule contas de clientes às empresas publicadas.');v53AdminBar(false);
 const host=$('companies');host.replaceChildren();
 const sec=vNode('section','v53-section'),head=vNode('div','v53-section-head'),txt=vNode('div');txt.append(vNode('h3','','Contas de acesso'),vNode('p','','Cada conta fica vinculada a uma empresa e recebe permissões próprias.'));
 head.append(txt,vButton('+ Novo acesso',()=>{adminForm(null);$('adminAccess').classList.remove('v52-collapsed');if(companyId)$('clientCompany').value=companyId;},''));sec.append(head);host.append(sec);
 $('adminAccess').classList.remove('hidden');$('adminAccess').classList.remove('v52-collapsed');adminCompanies();if(companyId)$('clientCompany').value=companyId;adminLoadUsers();try{$('adminAccess').scrollIntoView({behavior:'smooth',block:'start'});}catch(_){}
}

function v57Modal(title,bodyText){const ov=vNode('div','v57-dialog-overlay'),d=vNode('div','v57-dialog');d.append(vNode('h2','',title),vNode('p','',bodyText||''));ov.append(d);ov.onclick=e=>{if(e.target===ov)ov.remove();};document.body.append(ov);return {overlay:ov,dialog:d};}
function v57ArchiveDialog(c){const x=v57Modal('Excluir painel do portal','O painel sairá da área do cliente e ficará em Arquivados. Dados do aplicativo, fotos, histórico e sincronização NÃO serão apagados. Você poderá restaurá-lo depois.');const reason=document.createElement('input');reason.placeholder='Motivo (opcional)';const row=vNode('div','row'),cancel=vButton('Cancelar',()=>x.overlay.remove(),'secondary'),go=vButton('Excluir do portal',()=>{},'v57-danger');row.append(cancel,go);x.dialog.append(reason,row);go.onclick=()=>{go.disabled=true;go.textContent='Excluindo…';call('clientPortalAdminArchivePanel',[token,c.id,reason.value],r=>{if(!r||!r.ok){go.disabled=false;go.textContent='Excluir do portal';x.dialog.append(vNode('p','error',r&&r.message||'Não foi possível excluir.'));return;}x.overlay.remove();setMessage(r.message);v53AdminSelectedCompanyId='';load();},err=>{go.disabled=false;go.textContent='Excluir do portal';x.dialog.append(vNode('p','error',err));});};}
function v57CopyConfigDialog(c){const targets=v53AdminCompanies.filter(x=>x.id!==c.id),x=v57Modal('Copiar configuração de painel','Escolha a empresa que receberá a mesma seleção de módulos, Home, destaques e ordem de '+(c.name||'esta empresa')+'.');const sel=document.createElement('select');targets.forEach(t=>{const o=document.createElement('option');o.value=t.id;o.textContent=t.name+' • '+(t.cnpj?formatCpfCnpj(t.cnpj):t.city||'');sel.append(o);});const row=vNode('div','row'),cancel=vButton('Cancelar',()=>x.overlay.remove(),'secondary'),go=vButton('Copiar configuração',()=>{});row.append(cancel,go);x.dialog.append(sel,row);if(!targets.length){go.disabled=true;x.dialog.insertBefore(vNode('p','muted','Não há outra empresa publicada.'),row);}go.onclick=()=>{if(!sel.value)return;go.disabled=true;call('clientPortalAdminCopyPanelConfig',[token,c.id,sel.value],r=>{if(!r||!r.ok){go.disabled=false;x.dialog.append(vNode('p','error',r&&r.message||'Falha ao copiar.'));return;}x.overlay.remove();setMessage('Configuração copiada.');load(true);},err=>{go.disabled=false;x.dialog.append(vNode('p','error',err));});};}
function v53AdminValidations(){v53AdminView='validations';v53AdminHeader('Validações','Correções informadas pelos clientes que aguardam conferência da Auditar.');v53AdminBar(false);const host=$('companies');host.replaceChildren(vNode('div','v52-admin-loading','Carregando correções aguardando validação…'));call('clientPortalAdminPendingValidations',[token],res=>{host.replaceChildren();if(!res||!res.ok){host.append(vNode('div','v53-empty',res&&res.message||'Não foi possível carregar.'));return;}v57AdminPendingCount=(res.items||[]).length;v57AdminRefreshNav();const sec=vNode('section','v53-section'),head=vNode('div','v53-section-head'),txt=vNode('div');txt.append(vNode('h3','',v57AdminPendingCount+' correção(ões) aguardando Auditar'),vNode('p','','Abra a empresa para conferir a evidência e validar ou solicitar ajuste.'));head.append(txt);sec.append(head);const list=vNode('div','v57-list');(res.items||[]).forEach(item=>{const row=vNode('div','v57-list-item'),info=vNode('div');info.append(vNode('strong','',item.companyName),vNode('small','',[formatPortalDate(item.date),item.ncId?'NC '+item.ncId:'',item.hasPhoto?'Com foto':''].filter(Boolean).join(' • ')));if(item.note)info.append(vNode('p','',item.note));const acts=vNode('div','v57-list-actions');acts.append(vButton('Abrir empresa',()=>{v53OpenCompany(item.companyId);setTimeout(()=>vSectionJump('corrections'),250);},'secondary'));row.append(info,acts);list.append(row);});if(!(res.items||[]).length)list.append(v54Empty('Nenhuma correção aguardando validação.'));sec.append(list);host.append(sec);},err=>{host.replaceChildren(vNode('div','v53-empty',err));});}
function v53AdminArchived(){v53AdminView='archived';v53AdminHeader('Painéis arquivados','Painéis excluídos do portal permanecem preservados e podem ser restaurados.');v53AdminBar(false);const host=$('companies');host.replaceChildren(vNode('div','v52-admin-loading','Carregando painéis arquivados…'));call('clientPortalAdminArchivedPanels',[token],res=>{host.replaceChildren();if(!res||!res.ok){host.append(vNode('div','v53-empty',res&&res.message||'Não foi possível carregar.'));return;}const sec=vNode('section','v53-section'),head=vNode('div','v53-section-head'),txt=vNode('div');txt.append(vNode('h3','',(res.items||[]).length+' painel(is) arquivado(s)'),vNode('p','','Arquivar não apaga dados, fotos, histórico ou sincronização.'));head.append(txt);sec.append(head);const list=vNode('div','v57-list');(res.items||[]).forEach(item=>{const row=vNode('div','v57-list-item v57-archived'),info=vNode('div');info.append(vNode('strong','',item.name),vNode('small','',[item.cnpj?formatCpfCnpj(item.cnpj):'',item.city,item.uf,'Arquivado '+formatPortalDate(item.archivedAt)].filter(Boolean).join(' • ')));if(item.reason)info.append(vNode('p','',item.reason));const acts=vNode('div','v57-list-actions'),restore=vButton('Restaurar painel',()=>{},'secondary');restore.onclick=()=>{restore.disabled=true;call('clientPortalAdminRestorePanel',[token,item.companyId],r=>{if(!r||!r.ok){restore.disabled=false;setMessage(r&&r.message||'Não foi possível restaurar.',true);return;}setMessage(r.message);load();},err=>{restore.disabled=false;setMessage(err,true);});};acts.append(restore);row.append(info,acts);list.append(row);});if(!(res.items||[]).length)list.append(v54Empty('Nenhum painel arquivado.'));sec.append(list);host.append(sec);},err=>{host.replaceChildren(vNode('div','v53-empty',err));});}
function v53AdminGroups(){
 v53AdminView='groups';v53AdminHeader('Grupos empresariais','Organize estabelecimentos e acessos de diretoria por grupo.');v53AdminBar(false);
 const host=$('groupWorkspace');$('companies').replaceChildren();host.classList.remove('hidden');host.replaceChildren();
 const loading=vNode('div','v52-admin-loading');loading.append(vNode('span','v52-spinner'),vNode('span','','Carregando grupos e estabelecimentos…'));host.append(loading);
 const requested=token;const slowTimer=setTimeout(()=>{const l=host.querySelector('.v52-admin-loading');if(l)l.textContent='Ainda organizando grupos e estabelecimentos…';},6500);call('agBootstrap',[token],res=>{clearTimeout(slowTimer);
  if(requested!==token)return;host.replaceChildren();
  if(!res||!res.ok){host.append(vNode('div','v53-empty','Não foi possível carregar os grupos.'));return;}
  groupState=res;selectedUnitId='';
  if(!selectedGroupId||!res.groups.some(g=>g.id===selectedGroupId))selectedGroupId=res.groups[0]&&res.groups[0].id||'';
  renderGroup();
 },err=>{clearTimeout(slowTimer);host.replaceChildren();const e=vNode('div','v53-empty');e.append(vNode('b','','Não foi possível carregar os grupos'),vNode('p','',err));host.append(e);});
}


let portalLoading=false;
function v57RenderLoaded(res,expanded,partial){
 current=res;showDashboard();$('welcome').textContent=res.user.name+' • '+(res.user.role==='cliente'?'Empresa cliente':'Auditar');
 if(['units','cipa','groups'].indexOf(activePortalView)>=0)activePortalView='overview';$('companies').replaceChildren();$('groupWorkspace').classList.add('hidden');$('mainGreeting').textContent='Olá, '+res.user.name+'!';vSetNavigation(false,false);
 if(res.user.role==='admin'){
  v53AdminCompanies=(res.companies||[]).slice();v53AdminUser=res.user;current={user:res.user,companies:v53AdminCompanies};$('adminAccess').classList.remove('hidden');$('adminAccess').classList.add('v52-collapsed');adminCompanies();v53AdminBar(false);v57SetAdminCentralMode(v53AdminView!=='company');
  v57AdminPendingCount=v53AdminCompanies.reduce((t,c)=>t+Number(c.evidenceSummary&&c.evidenceSummary.pending||0),0);
  if(v53AdminView==='company'&&v53AdminSelectedCompanyId&&v53AdminCompanies.some(c=>c.id===v53AdminSelectedCompanyId))v53OpenCompany(v53AdminSelectedCompanyId);else if(v53AdminView==='companies')v53AdminCompaniesView();else if(v53AdminView==='access')v53AdminAccess();else if(v53AdminView==='groups')v53AdminGroups();else if(v53AdminView==='validations')v53AdminValidations();else if(v53AdminView==='archived')v53AdminArchived();else v53AdminOverview();
 }else{
  v57SetAdminCentralMode(false);if(!res.companies.length)$('companies').append(text('p','Nenhuma empresa com painel publicado está disponível.','notice'));renderClassicCompanies(res.companies);const bar=document.getElementById('v52AdminBar')||document.getElementById('v53AdminBar');if(bar)bar.remove();const loading=document.getElementById('v52AdminLoading');if(loading)loading.remove();$('adminAccess').classList.add('hidden');$('clientForm').classList.add('hidden');
 }
 document.querySelectorAll('details[data-portal-key]').forEach(e=>{if(expanded.has(e.dataset.portalKey))e.open=true;});setMessage(partial&&res.user.role!=='admin'?'Painel aberto • carregando detalhes em segundo plano…':'Dados conferidos • '+new Date().toLocaleTimeString('pt-BR'));
}
function load(silent=false){
 if(!silent)v55EvidenceCache={};if(!token)return showLogin('');if(portalMode==='group'||portalMode==='group-unit')return loadGroup(silent);if(portalLoading)return;if(silent&&document.querySelector('.manager-photo-form'))return;portalLoading=true;if(!silent)setMessage('Preparando painel…');
 const expanded=new Set([...document.querySelectorAll('details[data-portal-key][open]')].map(e=>e.dataset.portalKey)),requestedToken=token;
 call('clientPortalStartData',[token],res=>{portalLoading=false;if(token!==requestedToken)return;if(!res||!res.ok)return showLogin(res&&res.message||'Sessão expirada.');v57RenderLoaded(res,expanded,true);auditarTreatmentSetup();
  if(res.user.role==='admin')return;
  if(v57FullLoadBusy)return;v57FullLoadBusy=true;call('clientPortalData',[token],full=>{v57FullLoadBusy=false;if(token!==requestedToken||!full||!full.ok)return;const keepView=activePortalView,keepCompany=selectedClassicId;current=full;$('companies').replaceChildren();renderClassicCompanies(full.companies||[]);if(keepCompany&&full.companies.some(c=>c.id===keepCompany)){selectedClassicId=keepCompany;$('contextPicker').value=keepCompany;$('companies').replaceChildren();const c=full.companies.find(x=>x.id===keepCompany);renderCompany(c);vRememberOverviewCopy();vApplyView(keepView);}setMessage('Dados conferidos • '+new Date().toLocaleTimeString('pt-BR'));},()=>{v57FullLoadBusy=false;setMessage('Painel aberto. Alguns detalhes serão atualizados ao recarregar.',true);});
 },err=>{portalLoading=false;if(requestedToken===token)setMessage(err,true);});
}
function safeNum(value,fallback){
 if(value===null||value===undefined||value==='')return fallback==null?null:fallback;
 const n=Number(value);return Number.isFinite(n)?n:(fallback==null?null:fallback);
}
function formatPortalDate(value){
 const raw=String(value||'').trim();if(!raw)return 'não informada';
 const d=new Date(raw);if(Number.isNaN(d.getTime()))return raw;
 return d.toLocaleString('pt-BR',{day:'2-digit',month:'2-digit',year:'numeric',hour:'2-digit',minute:'2-digit'});
}
function statusBucket(row){
 const status=String(row.status||'').toLowerCase();
 if(/concl|resol|feito|final/.test(status))return 'done';
 if(/aguard|verifica|confer|evid[eê]ncia/.test(status))return 'verify';
 if(/andamento|execu|tratamento|iniciado/.test(status))return 'doing';
 return 'todo';
}
function v54ActionBucket(row,company){
 const pending=new Set(((company&&company.evidenceSummary&&company.evidenceSummary.recent)||[]).filter(x=>x.status==='PENDENTE_VALIDACAO').map(x=>String(x.ncId||'')));
 if(row&&row.id&&pending.has(String(row.id)))return 'verify';
 return statusBucket(row||{});
}
function renderKanban(actions,company){
 const wrap=text('div','','kanban');
 const defs=[['todo','A fazer'],['doing','Em andamento'],['verify','Aguardando Auditar'],['done','Concluídas']];
 defs.forEach(def=>{
  const all=(actions||[]).filter(r=>v54ActionBucket(r,company)===def[0]);
  const rows=all.slice(0,5);
  const col=text('div','','kanban-col');const title=text('div','','kanban-title');
  title.append(text('span',def[1]),text('span',all.length));col.append(title);
  if(!rows.length)col.append(text('div','Sem registros','compact-note'));
  rows.forEach(row=>{
   const card=text('div','','k-card');card.append(text('b',row.title||row.description||'Ação'));
   const due=row.dueDate?new Date(row.dueDate):null;
   const overdue=due&&!Number.isNaN(due.getTime())&&due.getTime()<Date.now()&&v54ActionBucket(row,company)!=='done';
   const meta=[row.sector,row.responsible,row.dueDate?'Prazo '+row.dueDate:''].filter(Boolean).join(' • ');
   if(meta)card.append(text('small',meta));
   if(overdue)card.append(text('span','Prazo vencido','status-dot bad'));
   const more=text('button','Ver providência','secondary manager-btn');more.type='button';
   more.style.marginTop='8px';more.onclick=()=>openImprovementFromKanban(company,row);
   card.append(more);col.append(card);
  });
  wrap.append(col);
 });
 return wrap;
}
function openImprovementFromKanban(company,row){
 const plan=[...document.querySelectorAll('details[data-portal-key]')]
  .find(item=>item.dataset.portalKey===company.id+':plan');
 if(!plan){setMessage('Plano de melhorias indisponível nesta publicação.',true);return;}
 plan.open=true;
 const ids=[String(row.id||''),String(row.ncCode||'')].filter(Boolean);
 const card=[...plan.querySelectorAll('.improvement-card')]
  .find(item=>ids.includes(item.dataset.ncId));
 (card||plan).scrollIntoView({behavior:'smooth',block:'start'});
 if(card){card.classList.add('highlight-action');setTimeout(()=>card.classList.remove('highlight-action'),2200);}
}
function renderTrainingAndDds(company){
 const side=text('div','','compact-box');
 side.append(text('h3','Capacitação e DDS'));
 const ts=company.trainingSummary||{},dds=company.ddsSummary||{};
 const tg=text('div','','training-grid');
 [['Em dia',ts.current],['Vencidos',ts.expired],['Pendentes',ts.pending],['Sem registro',ts.missing]].forEach(pair=>{
  const box=text('div','','training-stat');box.append(text('strong',pair[1]==null?'—':pair[1]),text('span',pair[0]));tg.append(box);
 });
 side.append(tg);
 side.append(renderTrainingWorkers(company));
 const pills=text('div','','pill-row');pills.style.marginTop='10px';
 pills.append(text('span','DDS no mês: '+(dds.month==null?'—':dds.month),'mini-pill'),
              text('span','DDS no ano: '+(dds.year==null?'—':dds.year),'mini-pill'),
              text('span','Participações: '+(dds.participations==null?'—':dds.participations),'mini-pill'));
 side.append(pills);
 const recent=(dds.recent||[]).slice(0,5);
 if(recent.length){
  const details=document.createElement('details');details.className='activity-toggle';
  details.append(text('summary','Últimos DDS'));
  recent.forEach(item=>{
   const line=text('div','','record-line');line.append(text('b',item.title||'DDS'),
    text('small',[item.date,item.participants+' participante(s)',
      (item.photos||[]).length+' foto(s)',(item.paper||[]).length+' ficha(s)'].join(' • ')));
   details.append(line);
  });side.append(details);
 }
 return side;
}
function renderRecentRecords(shell,company){
 const details=document.createElement('details');details.className='activity-toggle';
 details.append(text('summary','Relatórios, vistorias e registros recentes'));
 const rows=[...(company.reports||[]).slice(0,4),...(company.inspections||[]).slice(0,4)];
 if(!rows.length)details.append(text('p','Nenhum registro recente publicado.','muted'));
 rows.forEach(row=>{
  const line=text('div','','record-line');line.append(text('b',row.title||'Registro'),
   text('small',[row.date,row.status,row.sector].filter(Boolean).join(' • ')));details.append(line);
 });
 shell.append(details);
}

function trainingStatusClass(value){
 const s=String(value||'').toLowerCase();
 if(/venc|sem registro|pend/.test(s))return 'bad';
 if(/vencer|aten/.test(s))return 'warn';
 return 'good';
}
function renderExecutiveAttention(company){
 const summary=company.summary||{},training=company.trainingSummary||{};
 const strip=text('div','','attention-strip');const head=text('div','','attention-head');
 head.append(text('b','Precisa da sua atenção'),text('span','Somente o essencial','compact-note'));strip.append(head);
 const list=text('div','','attention-list');let count=0;
 const add=(label,value,cls)=>{if(value==null||Number(value)<=0)return;list.append(text('span',label+': '+value,'attention-item '+(cls||'')));count++;};
 add('Ações vencidas',summary.overdueActions,'urgent');
 add('Treinamentos vencidos',training.expired,'urgent');
 add('Sem registro',training.missing,'warn');
 const high=(company.nonConformities||[]).filter(r=>/alta|cr[ií]tica|imediata/i.test(String(r.priority||''))).length;
 add('Problemas prioritários',high,'warn');
 if(!count)list.append(text('span','Nenhuma prioridade crítica publicada no momento.','attention-item'));
 strip.append(list);return strip;
}
function renderTrainingWorkers(company){
 const rows=company.trainingPendingWorkers||[];
 const details=document.createElement('details');details.className='drill';
 details.dataset.portalKey=company.id+':training-workers';
 details.append(text('summary','Ver trabalhadores com pendências ('+rows.length+')'));
 if(!rows.length){
  details.append(text('p',company.trainingMissingCount>0?
   'Existem treinamentos sem registro, mas a relação nominal ainda não foi publicada.':
   'Nenhuma pendência nominal publicada para consulta.','compact-note'));
  return details;
 }
 const bar=text('div','','manager-tools');
 const search=document.createElement('input');search.type='search';search.placeholder='Buscar trabalhador, setor ou treinamento';
 search.setAttribute('aria-label','Buscar pendências por nome, setor ou treinamento');
 const count=text('span','','manager-total');bar.append(search,count);details.append(bar);
 const table=document.createElement('table');table.className='worker-table';
 const thead=document.createElement('thead'),tr=document.createElement('tr');
 ['Trabalhador','Setor / função','Treinamento','Situação'].forEach(v=>tr.append(text('th',v)));thead.append(tr);table.append(thead);
 const tbody=document.createElement('tbody');table.append(tbody);details.append(table);
 function draw(){
  const q=search.value.toLocaleLowerCase('pt-BR').trim();
  const filtered=rows.filter(item=>[item.worker,item.sector,item.training,item.status]
   .some(v=>String(v||'').toLocaleLowerCase('pt-BR').includes(q)));
  tbody.replaceChildren();
  filtered.slice(0,80).forEach(item=>{
   const row=document.createElement('tr');
   row.append(text('td',item.worker||'—'),text('td',item.sector||'—'),text('td',item.training||'—'));
   const status=text('span',item.status||'Sem registro','status-dot '+trainingStatusClass(item.status));
   const td=document.createElement('td');td.append(status);row.append(td);tbody.append(row);
  });
  count.textContent=filtered.length+' ocorrência(s)'+(filtered.length>80?' • mostrando 80':'');
  if(!filtered.length)tbody.append(text('tr','Nenhum resultado para a pesquisa.'));
 }
 search.oninput=draw;draw();return details;
}
function managerOpenProblems(company){
 return (company.nonConformities||[]).filter(row=>statusBucket(row)!=='done')
  .sort((a,b)=>{
   const priority=v=>/cr[ií]tic|imediat/.test(v)?0:/alta/.test(v)?1:/m[eé]dia/.test(v)?2:3;
   const p=priority(String(a.priority||'').toLowerCase())-priority(String(b.priority||'').toLowerCase());
   return p||String(a.dueDate||'9999').localeCompare(String(b.dueDate||'9999'));
  });
}
function printManagerPlan(company,rows){
 const target=$('printPlan');target.replaceChildren();target.classList.remove('hidden');
 target.removeAttribute('aria-hidden');
 target.append(text('h1','O que sua empresa precisa resolver'),
  text('p','Plano de melhorias • Auditar SST'),
  text('p','Empresa: '+company.name+' • Publicado em: '+formatPortalDate(company.updatedAt)));
 if(!rows.length)target.append(text('p','Nenhuma pendência publicada para este período.'));
 rows.forEach((row,index)=>{
  const item=text('section','','print-item');item.append(text('h2',(index+1)+'. '+(row.title||'Providência')));
  const line=(label,value)=>item.append(text('p',label+': '+(value||'Não informado no registro.')));
  line('Problema encontrado',row.description);
  line('O que precisa ser feito',row.action||row.recommendation);
  line('Base normativa',row.normative?(row.normative+(row.normativeItem?' • Item '+row.normativeItem:'')):'Não informada; confirmar com a Auditar.');
  line('Responsável',row.responsible);line('Prazo',row.dueDate);
  line('Como comprovar','Envie a foto da correção e os documentos solicitados pela Auditar, quando aplicável.');
  target.append(item);
 });
 target.append(text('small','As correções devem ser verificadas pela Auditar antes do encerramento técnico.'));
 window.print();
}
window.addEventListener('afterprint',()=>{
 const target=$('printPlan');target.classList.add('hidden');target.setAttribute('aria-hidden','true');
});
function renderImprovementPlan(company){
 const details=document.createElement('details');details.className='drill';
 details.dataset.portalKey=company.id+':plan';
 const source=managerOpenProblems(company);
 details.append(text('summary','O que precisamos resolver? ('+source.length+')'));
 if(!source.length){details.append(text('p','Nenhuma pendência publicada no momento.','compact-note'));return details;}
 const tools=text('div','','manager-tools');
 tools.append(text('span','Instruções simples, prazo e base normativa','manager-total'));
 const print=text('button','Imprimir / salvar plano em PDF','secondary manager-btn');print.type='button';
 print.onclick=()=>printManagerPlan(company,source);tools.append(print);details.append(tools);
 source.slice(0,12).forEach((row,index)=>{
  const card=text('div','','improvement-card');card.dataset.ncId=row.id||'';
  card.append(text('h4',(index+1)+'. '+(row.title||row.description||'Providência')));
  if(row.description){card.append(text('span','O que encontramos','label'),text('p',row.description));}
  const action=row.action||row.recommendation;
  card.append(text('span','O que precisa ser feito','label'),
    text('p',action||'Orientação específica ainda não publicada. Consulte a Auditar.'));
  card.append(text('div','Base normativa: '+(row.normative?
   row.normative+(row.normativeItem?' • Item '+row.normativeItem:''):
   'Não informada no registro. Consulte a Auditar.'),'norma-box'));
  const meta=[row.responsible?'Responsável: '+row.responsible:'',
   row.dueDate?'Prazo: '+row.dueDate:'',row.priority?'Prioridade: '+row.priority:''].filter(Boolean).join(' • ');
  if(meta)card.append(text('p',meta,'compact-note'));
  if(row.recurrence)card.append(text('span','Problema encontrado novamente','status-dot warn'));
  if(company.permissions&&company.permissions.enviarEvidencia&&row.id){
   const pending=((company.evidenceSummary&&company.evidenceSummary.recent)||[]).some(x=>String(x.ncId||'')===String(row.id)&&x.status==='PENDENTE_VALIDACAO');
   const actions=text('div','','manager-actions');
   if(pending){actions.append(text('span','Corrigido pela empresa • aguardando validação Auditar','status-dot warn'));}
   else{const send=text('button','✓ Informar que foi corrigido','secondary manager-btn');send.type='button';send.onclick=()=>showEvidenceForm(card,company.id,row.id,send);actions.append(send);}
   card.append(actions);
  }
  details.append(card);
 });
 if(source.length>12)details.append(text('p','Mostrando as 12 primeiras providências. O plano para impressão inclui todas as publicadas.','compact-note'));
 return details;
}
function downloadPublishedReport(company,report,button){
 button.disabled=true;const initial=button.textContent;button.textContent='Preparando PDF…';
 call('clientPortalReportPdf',[token,company.id,report.id],res=>{
  button.disabled=false;button.textContent=initial;
  if(!res||!res.ok){setMessage(res&&res.message||'Arquivo indisponível.',true);return;}
  try{
   const binary=atob(res.base64);const bytes=new Uint8Array(binary.length);
   for(let i=0;i<binary.length;i++)bytes[i]=binary.charCodeAt(i);
   const url=URL.createObjectURL(new Blob([bytes],{type:'application/pdf'}));
   const anchor=document.createElement('a');anchor.href=url;anchor.download=res.fileName||'Relatorio_Auditar.pdf';
   document.body.append(anchor);anchor.click();anchor.remove();
   setTimeout(()=>URL.revokeObjectURL(url),60000);
   setMessage('PDF preparado para baixar.');
  }catch(_){setMessage('Não foi possível preparar o PDF neste navegador.',true);}
 },err=>{button.disabled=false;button.textContent=initial;setMessage(err,true);});
}
function renderReportHighlights(company){
 const details=document.createElement('details');details.className='drill';
 details.dataset.portalKey=company.id+':reports';
 const rows=(company.reports||[]).filter(r=>!r.date||v51InPeriod(r.date));
 details.append(text('summary','Relatórios publicados ('+rows.length+')'));
 if(!rows.length){details.append(text('p','Nenhum relatório publicado no momento.','compact-note'));return details;}
 const grid=text('div','','report-ribbon');
 function add(rows,holder){
  rows.forEach(r=>{
   const c=text('div','','report-mini');
   c.append(text('b',r.title||'Relatório técnico'),
    text('small',[r.date,r.status].filter(Boolean).join(' • ')));
   if(r.hasPdf&&r.id){
    const open=text('button','Baixar PDF','secondary manager-btn');open.type='button';
    open.onclick=()=>downloadPublishedReport(company,r,open);c.append(open);
   }else c.append(text('div','Arquivo ainda não disponível para abrir no painel.','document-note'));
   holder.append(c);
  });
 }
 add(rows.slice(0,3),grid);details.append(grid);
 if(rows.length>3){
  const more=document.createElement('details');more.className='activity-toggle';
  more.append(text('summary','Ver todos os relatórios ('+rows.length+')'));
  const full=text('div','','report-ribbon');add(rows.slice(3),full);more.append(full);details.append(more);
 }
 return details;
}
/* renderCompany overridden by approved executive layout below */

function renderList(shell,title,rows,company){
 const details=document.createElement('details');details.style.marginTop='18px';
 const summary=text('summary',title+' ('+rows.length+')');summary.style.fontWeight='750';summary.style.cursor='pointer';details.append(summary);
 if(!rows.length)details.append(text('p','Nenhum registro liberado no momento.','muted'));
 rows.forEach(row=>{
  const e=text('div','','entry');e.append(text('h3',row.title||row.description||'Registro'));
  const meta=[row.sector,row.date,row.status,row.priority].filter(Boolean).join(' • ');if(meta)e.append(text('div',meta,'muted'));
  if(row.description)e.append(text('p',row.description));if(row.recommendation)e.append(text('p','Recomendação: '+row.recommendation));
  if(row.dueDate)e.append(text('div','Prazo: '+row.dueDate,'muted'));
  if(row.responsible)e.append(text('div','Responsável: '+row.responsible,'muted'));
  if(row.action)e.append(text('p','Ação: '+row.action));
  if(title==='Não conformidades'&&company.permissions.enviarEvidencia&&row.id){
   const button=text('button','Enviar evidência','secondary');button.type='button';
   button.onclick=()=>showEvidenceForm(e,company.id,row.id,button);e.append(button);
  }
  details.append(e);
 });
 shell.append(details);
}
function showEvidenceForm(e,companyId,ncId,button){
 button.disabled=true;const form=text('form');form.append(text('label','O que foi corrigido?'));
 const note=document.createElement('textarea');note.rows=3;note.maxLength=1000;note.required=false;note.placeholder='Descreva o que foi feito, onde e, se possível, por quem.';form.className='manager-photo-form';form.append(note);
 form.append(text('label','Fotografia (opcional, até 2 MB)'));
 const photo=document.createElement('input');photo.type='file';photo.accept='image/jpeg,image/png,image/webp';form.append(photo);
 const message=text('p','','muted');const submit=text('button','Enviar para validação da Auditar');submit.type='submit';form.append(message,submit);
 form.onsubmit=evt=>{
  evt.preventDefault();submit.disabled=true;message.textContent='Enviando…';
  const file=photo.files&&photo.files[0];if(file&&file.size>2000000){
   message.textContent='Fotografia maior que 2 MB.';submit.disabled=false;return;
  }
  const send=image=>call('clientPortalSubmitEvidence',[token,companyId,ncId,note.value,image],res=>{
   message.textContent=res&&res.message||'Não foi possível enviar.';
   message.className=res&&res.ok?'ok':'error';submit.disabled=!!(res&&res.ok);if(res&&res.ok)setTimeout(()=>load(true),500);
  },err=>{message.textContent=err;message.className='error';submit.disabled=false;});
  if(!file)return send(null);
  const reader=new FileReader();
  reader.onerror=()=>{message.textContent='Erro ao ler a fotografia.';submit.disabled=false;};
  reader.onload=()=>{
   const raw=String(reader.result||'');send({mimeType:file.type,base64:raw.split(',')[1]||''});
  };
  reader.readAsDataURL(file);
 };
 e.append(form);
}
function renderMyEvidence(company){
 const details=document.createElement('details');details.className='drill';
 details.dataset.portalKey=company.id+':my-evidence';
 details.append(text('summary','Minhas correções enviadas'));
 const btn=text('button','Consultar envios','secondary manager-btn');btn.type='button';
 const area=text('div');details.append(btn,area);
 btn.onclick=()=>{
  btn.disabled=true;area.replaceChildren(text('p','Carregando…','muted'));
  call('clientPortalMyEvidence',[token,company.id],res=>{
   btn.disabled=false;area.replaceChildren();
   if(!res||!res.ok){area.append(text('p',res&&res.message||'Não foi possível consultar.','error'));return;}
   const labels={PENDENTE_VALIDACAO:'Aguardando conferência da Auditar',
    VALIDADA:'Evidência conferida pela Auditar',REJEITADA:'Precisa de complemento'};
   if(!(res.evidences||[]).length)area.append(text('p','Você ainda não enviou correções pelo painel.','compact-note'));
   (res.evidences||[]).forEach(row=>{
    const line=text('div','','record-line');
    line.append(text('b','Problema: '+row.ncId),
     text('small',[formatPortalDate(row.date),labels[row.status]||row.status].filter(Boolean).join(' • ')));
    if(row.note)line.append(text('p',row.note));
    if(row.hasPhoto){
     const view=text('button','Ver foto enviada','secondary manager-btn');view.type='button';
     view.onclick=()=>{
      view.disabled=true;
      call('clientPortalEvidencePhoto',[token,row.id],image=>{
       view.disabled=false;
       if(!image||!image.ok){line.append(text('p',image&&image.message||'Foto indisponível.','error'));return;}
       const img=document.createElement('img');img.className='photo-preview';
       img.alt='Fotografia da correção enviada';img.src='data:'+image.mimeType+';base64,'+image.base64;
       line.append(img);view.remove();
      },err=>{view.disabled=false;line.append(text('p',err,'error'));});
     };line.append(view);
    }
    area.append(line);
   });
  },err=>{btn.disabled=false;area.replaceChildren(text('p',err,'error'));});
 };
 return details;
}
function renderQueue(shell,company){
 const details=document.createElement('details');details.style.marginTop='18px';
 details.append(text('summary','Evidências aguardando validação'));
 const btn=text('button','Carregar evidências','secondary');btn.type='button';
 const area=text('div');details.append(btn,area);shell.append(details);
 btn.onclick=()=>{btn.disabled=true;area.replaceChildren(text('p','Carregando…','muted'));
  call('clientPortalEvidenceQueue',[token,company.id],res=>{
   btn.disabled=false;area.replaceChildren();
   if(!res||!res.ok){area.append(text('p',res&&res.message||'Erro.','error'));return;}
   if(!res.evidences.length)area.append(text('p','Nenhuma evidência enviada.','muted'));
   res.evidences.forEach(evidence=>{
    const box=text('div','','entry');box.append(text('h3','NC: '+evidence.ncId),
    text('p',evidence.note||'Fotografia enviada.'),text('div',evidence.date+' • '+evidence.status,'muted'));
    if(evidence.hasPhoto){
     const view=text('button','Ver fotografia','secondary');view.type='button';view.onclick=()=>call('clientPortalEvidencePhoto',[token,evidence.id],res=>{
      if(!res||!res.ok)return box.append(text('p',res&&res.message||'Foto indisponível.','error'));
      const img=document.createElement('img');img.className='photo-preview';img.alt='Evidência de correção';
      img.src='data:'+res.mimeType+';base64,'+res.base64;box.append(img);
     },err=>box.append(text('p',err,'error')));box.append(view);
    }
    if(evidence.status==='PENDENTE_VALIDACAO'){
     const buttons=text('div','','row');
     ['VALIDADA','REJEITADA'].forEach(choice=>{
      const b=text('button',choice==='VALIDADA'?'Validar evidência':'Rejeitar evidência',choice==='VALIDADA'?'':'warn');b.type='button';
      b.onclick=()=>{b.disabled=true;call('clientPortalReviewEvidence',[token,evidence.id,choice],res=>{
       if(res&&res.ok)btn.click();else{b.disabled=false;box.append(text('p',res&&res.message||'Erro.','error'));}
      },err=>{b.disabled=false;box.append(text('p',err,'error'));});};buttons.append(b);
     });box.append(buttons);
    }area.append(box);
   });
  },err=>{btn.disabled=false;area.replaceChildren(text('p',err,'error'));});
 };
}

const CLIENT_PERMISSION_KEYS=['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas'];
let adminUsers=[];
function adminNotice(message,bad){
 const el=$('adminMessage');el.textContent=message||'';el.className=bad?'error':'muted';
}
function adminCompanies(){
 const select=$('clientCompany');select.replaceChildren();
 const placeholder=document.createElement('option');placeholder.value='';
 placeholder.textContent='Selecione uma empresa com painel publicado';select.append(placeholder);
 (current&&current.companies||[]).forEach(company=>{
  const opt=document.createElement('option');opt.value=company.id;
  opt.textContent=company.name||company.id;select.append(opt);
 });
}
function adminForm(user){
 $('clientForm').classList.remove('hidden');$('clientUserId').value=user?user.id:'';
 $('clientName').value=user?user.name||'':'';
 $('clientEmail').value=user?(user.username||String(user.email||'').split('@')[0]):'';
  $('clientContactEmail').value=user?user.contactEmail||'':'';
 $('clientPassword').value='';
 $('clientPassword').required=!user;
 $('clientActive').checked=!user||user.active!==false;
 adminCompanies();
 if(user&&user.companyIds&&user.companyIds.length){
  const id=String(user.companyIds[0]);
  if(![...$('clientCompany').options].some(option=>option.value===id)){
   const option=document.createElement('option');option.value=id;
   option.textContent='Empresa sem painel publicado • '+id;$('clientCompany').append(option);
  }
  $('clientCompany').value=id;
 }
 CLIENT_PERMISSION_KEYS.forEach(key=>{
  const defaults={indicadores:true,naoConformidades:true,acoesCorretivas:true,
   relatorios:true,enviarEvidencia:false,tratativas:false};
  $('cp_'+key).checked=user&&user.clientPermissions
   ? user.clientPermissions[key]===true:defaults[key];
 });
 adminNotice(user?'Editando acesso existente.':'Defina uma senha inicial para o novo cliente.');
 $('clientName').focus();
}
function adminLoadUsers(){
 adminNotice('Carregando acessos…');
 call('clientPortalAdminUsers',[token],result=>{
  if(!result||!result.ok){adminNotice(result&&result.message||'Acesso negado.',true);return;}
  adminUsers=result.users||[];const holder=$('adminUsers');holder.replaceChildren();
  if(!adminUsers.length)holder.append(text('p','Nenhum acesso de cliente cadastrado.','muted'));
  adminUsers.forEach(user=>{
   const line=text('div','','entry');const head=text('div','','row');
   const label=text('div');
   label.append(text('strong',user.name||'Cliente'),
    text('div','Usuário: '+(user.username||String(user.email||'').split('@')[0]||'—'),'muted'),
    text('div',(user.active?'Ativo':'Inativo')+' • Empresa vinculada: '+
      v53CompanyName((user.companyIds||[])[0]),'muted'));
   const edit=text('button','Editar acesso','secondary');edit.type='button';
   edit.onclick=()=>adminForm(user);head.append(label,edit);line.append(head);holder.append(line);
  });
  adminNotice('Acessos carregados.');
 },err=>adminNotice(err,true));
}


const V5_MODULES={
 summary:'Resumo executivo',workforce:'Número de funcionários',improvements:'Oportunidades de melhoria',
 safetyObservations:'Situações de segurança observadas',actions:'Plano de melhorias',corrections:'Correções informadas pela empresa',
 auditarActivities:'Ações realizadas pela Auditar',photoEvidence:'Evidências fotográficas',evolution:'Evolução do acompanhamento',training:'Treinamentos',dds:'DDS',
 integrations:'Integrações',cipa:'CIPA',incidents:'Acidentes e ocorrências',documents:'Documentos e validades',
 agenda:'Agenda e prazos',reports:'Relatórios',history:'Histórico',requests:'Solicitar apoio à Auditar',
 evidence:'Evidências de correção',conformity:'Indicadores de conformidade'
};
const V54_DEFAULT_ORDER=['summary','actions','corrections','safetyObservations','auditarActivities','photoEvidence','improvements','training','dds','integrations','cipa','incidents','documents','agenda','reports','history','requests','evolution','conformity','workforce','evidence'];
function v5Config(c){
 if(c&&c.panelConfig&&c.panelConfig.modules)return c.panelConfig;
 const m={};Object.keys(V5_MODULES).forEach(k=>m[k]=true);
 return {audience:'gerencia',modules:m,home:{summary:true,workforce:true,improvements:true,safetyObservations:true,actions:true,corrections:true,auditarActivities:true,evolution:true,training:true,conformity:true},
  highlights:['actions','corrections','training','workforce','improvements','auditarActivities'],order:V54_DEFAULT_ORDER.slice()};
}
function v5On(c,k){return v5Config(c).modules[k]!==false;}
function v5Home(c,k){const x=v5Config(c);return v5On(c,k)&&x.home&&x.home[k]===true;}
function v54Highlights(c){const x=v5Config(c),h=Array.isArray(x.highlights)?x.highlights:[];return h.filter(k=>v5On(c,k)).slice(0,4);}
function v54Order(c){const x=v5Config(c),o=Array.isArray(x.order)?x.order:V54_DEFAULT_ORDER;const clean=o.filter((k,i,a)=>V5_MODULES[k]&&a.indexOf(k)===i);return clean.concat(V54_DEFAULT_ORDER.filter(k=>clean.indexOf(k)<0));}

function v5Initials(name){return String(name||'EMP').split(/\s+/).filter(Boolean).slice(0,2).map(x=>x[0]).join('').toUpperCase()||'EMP';}
let v5LogoReq=0;function v5CompanyBrand(c){const brand=$('clientBrand'),img=$('clientBrandLogo'),fb=$('clientBrandFallback');if(!brand||!img||!fb)return;brand.classList.remove('hidden');img.classList.add('hidden');fb.classList.remove('hidden');fb.textContent=v5Initials(c&&c.name);const req=++v5LogoReq,show=res=>{if(req!==v5LogoReq)return;if(res&&res.ok&&res.available&&res.base64){img.src='data:'+res.mimeType+';base64,'+res.base64;img.onload=()=>{if(req===v5LogoReq){fb.classList.add('hidden');img.classList.remove('hidden');}};}};if(c&&c.agUnitId&&portalMode==='group-unit')call('agUnitCompanyLogo',[token,c.agUnitId],show,()=>{});else if(c&&c.id)call('clientPortalCompanyLogo',[token,c.id],show,()=>{});}
function v5ApplyNav(c){
 const map={actions:'actions',training:'training',reports:'reports',cipa:'cipa',history:'history',
  auditarActivities:'activities',photoEvidence:'photoEvidence',safetyObservations:'safety',corrections:'corrections',documents:'documents',
  agenda:'agenda',incidents:'incidents',requests:'requests'};
 Object.entries(map).forEach(([m,k])=>{const b=document.querySelector('[data-portal-nav="'+k+'"]');if(b)b.classList.toggle('module-off',!v5On(c,m));});
 const order=v54Order(c),buttons=[...document.querySelectorAll('.portal-nav nav [data-portal-nav]')],nav=buttons[0]&&buttons[0].parentElement;
 if(nav)order.forEach(m=>{const view=map[m];if(!view)return;const b=nav.querySelector('[data-portal-nav="'+view+'"]');if(b)nav.append(b);});
}
function v5Management(c){const mg=c.management||{},imp=mg.improvements||{},wf=mg.workforce||{},root=vNode('div','v5-module-grid'),periodImp=v51FilteredImprovements(c),periodAct=v51FilteredActivities(c),periodExecuted=periodImp.filter(x=>x.kind==='EXECUTADA').length,by={};periodAct.forEach(x=>by[x.type]=(by[x.type]||0)+1);if(v5Home(c,'workforce')){const b=vNode('div','v5-module');b.append(vNode('h3','','Pessoas acompanhadas'),vNode('div','big',wf.active==null?'—':wf.active),vNode('small','','trabalhadores ativos cadastrados'));root.append(b);}if(v5Home(c,'improvements')){const b=vNode('div','v5-module v51-clickable');b.tabIndex=0;b.onclick=()=>v51Scroll('#v51Improvements','overview');b.append(vNode('h3','','Oportunidades e melhorias'),vNode('div','big',periodExecuted),vNode('small','','melhorias executadas em '+v51PeriodLabel()+' • '+(imp.open||0)+' oportunidade(s) aberta(s)'));root.append(b);}if(v5Home(c,'auditarActivities')){const b=vNode('div','v5-module v51-clickable'),chips=vNode('div','v5-chips');b.tabIndex=0;b.onclick=()=>v51Scroll('.v51-activity','history');b.append(vNode('h3','','Atuação da Auditar'),vNode('div','big',periodAct.length),vNode('small','','atividades em '+v51PeriodLabel()));[['Vistorias',by['Vistoria']],['DDS',by['DDS']],['Treinamentos',by['Treinamento']],['Integrações',by['Integração']],['CIPA',by['Reunião CIPA']],['Rondas',by['Ronda']]].forEach(([l,n])=>{if(Number(n)>0)chips.append(vNode('span','v5-chip',l+' '+n));});b.append(chips);root.append(b);}return root;}
function v5ConfigDialog(scope,id,label){
 const overlay=vNode('div','v5-config'),d=vNode('div','v5-dialog');overlay.append(d);document.body.append(overlay);
 let closed=false;const close=()=>{if(closed)return;closed=true;document.removeEventListener('keydown',onKey);overlay.remove();};
 const onKey=e=>{if(e.key==='Escape')close();};document.addEventListener('keydown',onKey);overlay.addEventListener('mousedown',e=>{if(e.target===overlay)close();});
 const head=vNode('div','v52-dialog-head'),title=vNode('h2','','Personalizar painel • '+label),x=vButton('×',close,'v52-close');x.setAttribute('aria-label','Fechar');head.append(title,x);d.append(head);
 d.append(vNode('div','v5-note','Todos os módulos são opcionais. Escolha o que esta empresa ou grupo verá. “Gráfico na Home” define quais módulos terão resumo visual na tela inicial; os detalhes continuam separados no menu lateral.'));
 call('clientPortalAdminPanelConfig',[token,scope,id],res=>{
  if(!res||!res.ok){d.append(vNode('p','error',res&&res.message||'Não foi possível carregar.'));const a=vNode('div','v53-panel-error-actions');a.append(vButton('← Voltar',close,'secondary'));d.append(a);return;}
  const cfg=JSON.parse(JSON.stringify(res.resolved||v5Config(null)));
  const intro=vNode('div','v54-config-intro'),profileWrap=vNode('label','','Perfil de apresentação'),profile=document.createElement('select');
  [['gerencia','Gerência / responsável — mais operacional'],['diretoria','Diretoria — mais resumido e executivo']].forEach(([v,l])=>profile.append(new Option(l,v)));profile.value=cfg.audience||'gerencia';profileWrap.append(profile);
  const presetWrap=vNode('div');presetWrap.append(vNode('label','','Configurações rápidas'));
  const presets=vNode('div','v5-presets');['ESSENCIAL','DIRETORIA','GERENCIAL','COMPLETO'].forEach(p=>presets.append(vButton(p,()=>applyPresetLocal(p),'secondary')));presetWrap.append(presets);intro.append(profileWrap,presetWrap);d.append(intro);
  const table=vNode('table','v5-table'),h=vNode('tr');['Módulo','Disponível','Gráfico na Home','Destaque','Ordem'].forEach(v=>h.append(vNode('th','',v)));table.append(h);
  const initialOrder=(cfg.order||V54_DEFAULT_ORDER).filter(k=>V5_MODULES[k]).concat(V54_DEFAULT_ORDER.filter(k=>(cfg.order||[]).indexOf(k)<0));
  initialOrder.forEach(k=>addRow(k));d.append(table);d.append(vNode('p','v54-highlight-note','Destaque = indicador exibido no topo. O painel limita a 4 para manter a Home limpa.'));
  function addRow(k){
   const tr=vNode('tr');tr.dataset.key=k;const name=vNode('td','',V5_MODULES[k]),c1=vNode('td'),c2=vNode('td'),c3=vNode('td'),c4=vNode('td');
   const en=document.createElement('input'),home=document.createElement('input'),hi=document.createElement('input');en.type=home.type=hi.type='checkbox';
   en.checked=!cfg.modules||cfg.modules[k]!==false;home.checked=!!(cfg.home&&cfg.home[k]);hi.checked=(cfg.highlights||[]).includes(k);home.disabled=hi.disabled=!en.checked;
   en.onchange=()=>{home.disabled=hi.disabled=!en.checked;if(!en.checked){home.checked=false;hi.checked=false;}};
   hi.onchange=()=>{if(hi.checked&&table.querySelectorAll('tr[data-key] td:nth-child(4) input:checked').length>4){hi.checked=false;setMessage('Escolha no máximo 4 indicadores de destaque.',true);}};
   const ord=vNode('div','v54-order-btns'),up=vButton('↑',()=>{const prev=tr.previousElementSibling;if(prev&&prev.dataset.key)table.tBodies[0]?table.tBodies[0].insertBefore(tr,prev):table.insertBefore(tr,prev);},'secondary'),
    down=vButton('↓',()=>{const next=tr.nextElementSibling;if(next&&next.dataset.key)next.after(tr);},'secondary');ord.append(up,down);c1.append(en);c2.append(home);c3.append(hi);c4.append(ord);tr.append(name,c1,c2,c3,c4);table.append(tr);
  }
  function applyPresetLocal(p){
   const essential=['summary','actions','corrections','auditarActivities','training','reports','history','conformity'],
    director=['summary','actions','corrections','auditarActivities','evolution','training','reports','conformity'];
   table.querySelectorAll('tr[data-key]').forEach(tr=>{const k=tr.dataset.key,boxes=tr.querySelectorAll('input');let on=true,home=false;
    if(p==='ESSENCIAL')on=essential.includes(k);if(p==='DIRETORIA')home=director.includes(k);else if(p==='GERENCIAL')home=['summary','workforce','improvements','safetyObservations','actions','corrections','auditarActivities','evolution','training','conformity'].includes(k);else if(p==='COMPLETO')home=true;else if(p==='ESSENCIAL')home=['summary','actions','corrections','auditarActivities','training','conformity'].includes(k);
    boxes[0].checked=on;boxes[1].checked=on&&home;boxes[2].checked=false;boxes[1].disabled=boxes[2].disabled=!on;
   });
   const hi=p==='DIRETORIA'?['actions','corrections','auditarActivities','improvements','training','conformity']:p==='ESSENCIAL'?['actions','corrections','training','auditarActivities']:['actions','corrections','training','workforce','improvements','auditarActivities'];
   table.querySelectorAll('tr[data-key]').forEach(tr=>{const b=tr.querySelectorAll('input');b[2].checked=hi.includes(tr.dataset.key)&&b[0].checked;});
   profile.value=p==='DIRETORIA'?'diretoria':'gerencia';
  }
  const acts=vNode('div','v5-actions'),back=vButton('← Voltar sem salvar',close,'secondary v52-back'),save=vButton('Salvar personalização',()=>{
   const modules={},home={},highlights=[],order=[];table.querySelectorAll('tr[data-key]').forEach(tr=>{const b=tr.querySelectorAll('input'),k=tr.dataset.key;order.push(k);modules[k]=b[0].checked;home[k]=b[1].checked;if(b[2].checked)highlights.push(k);});
   save.disabled=true;save.textContent='Salvando…';call('clientPortalAdminSavePanelConfig',[token,{scopeType:scope,scopeId:id,preset:'PERSONALIZADO',audience:profile.value,modules,home,highlights,order}],r=>{
    save.disabled=false;save.textContent='Salvar personalização';if(r&&r.ok){close();setMessage(r.message);if(scope==='group')loadGroup();else load();}else setMessage(r&&r.message||'Falha ao salvar.',true);
   },e=>{save.disabled=false;save.textContent='Salvar personalização';setMessage(e,true);});
  });acts.append(back,save);d.append(acts);
 },e=>d.append(vNode('p','error',e)));
}

// V1.3: visual executivo e grupos empresariais no MESMO ClientPortal.
let portalMode=(sessionStorage.getItem('auditar_portal_mode')||'individual').replace('group-unit','group');
let groupState=null,groupRollup=null,selectedGroupId='',selectedUnitId='',selectedClassicId='';
let groupBusy=false;
const vText=(s,cls='')=>text('span',s,cls);
function vNode(tag,cls='',label){const n=document.createElement(tag);if(cls)n.className=cls;if(label!=null)n.textContent=String(label);return n;}
function vButton(label,fn,cls='secondary'){const b=text('button',label,cls);b.type='button';b.onclick=fn;return b;}
function vBox(title,icon='▤',actionLabel='',action=null,cls=''){
 const box=vNode('section','executive-box '+cls),h=vNode('div','box-header'),t=vNode('div','box-title');
 t.append(vText(icon,'icon-box'),vText(title));h.append(t);if(actionLabel&&action)h.append(vButton(actionLabel,action));box.append(h);return box;
}
function vEmpty(msg){return text('div',msg,'empty-box');}
function vStatus(value){const s=String(value||'').toLowerCase();return /concl|resolv|public|visitad|ativa/.test(s)?'good':/venc|sem visita|não possui|nao possui|rejeit|atras/.test(s)?'bad':'warn';}
function vMetric(icon,label,value,hint,cls){const b=vNode('div','exec-card '+(cls||''));
 const i=vNode('div','card-icon',icon),c=vNode('div');c.append(vNode('strong','metric-value',value==null?'—':value),vNode('div','metric-label',label),vNode('small','metric-hint',hint||''));b.append(i,c);return b;}
function vHeaderContext(label,updated){$('topContext').textContent=label||'Painel Gerencial de SST';
 $('topUpdate').replaceChildren(vNode('span','auto-dot'),vText(updated?'Atualizado em '+formatPortalDate(updated):'Dados publicados pela Auditar'));
 if(current&&current.user)$('topUser').textContent=current.user.name||'Área do Cliente';}
function vSetNavigation(group,showCipa){
 const isAdmin=!!((current&&current.user&&current.user.role==='admin')||(groupState&&groupState.user&&groupState.user.role==='admin'));
 $('navGroups').classList.toggle('hidden',!isAdmin);$('navUnits').classList.toggle('hidden',!group);
 if(group)$('navCipa').classList.toggle('hidden',!showCipa);else $('navCipa').classList.remove('hidden');
}
function vMark(el,views){if(el)el.dataset.portalViews=String(views||'overview');return el;}
function vRememberOverviewCopy(){
 const d=$('dashboard');if(!d)return;
 d.dataset.overviewTitle=$('mainGreeting').textContent||'Painel Gerencial de SST';
 d.dataset.overviewSubtitle=$('welcome').textContent||'';
}
function vApplyView(key){
 const allowed=['overview','actions','training','activities','photoEvidence','safety','corrections','reports','documents','agenda','incidents','requests','cipa','units','history','groups'];
 if(allowed.indexOf(key)<0)key='overview';
 activePortalView=key;sessionStorage.setItem('auditar_portal_view',key);
 document.querySelectorAll('[data-portal-views]').forEach(el=>{
   const views=String(el.dataset.portalViews||'overview').split(/\s+/);
   el.classList.toggle('portal-view-hidden',views.indexOf(key)<0);
 });
 document.querySelectorAll('.unified-company').forEach(el=>el.classList.toggle('portal-view-focus',key!=='overview'));
 $('groupWorkspace').classList.toggle('portal-view-focus',key!=='overview');
 document.querySelectorAll('[data-portal-nav]').forEach(b=>b.classList.toggle('nav-active',b.dataset.portalNav===key));
 const copy={
  actions:['Plano de melhorias','Acompanhe as providências, responsáveis, prazos e o que já foi concluído.'],
  training:['Treinamentos e DDS','Consulte capacitações, vencimentos, pendências e registros de DDS.'],
  activities:['Ações realizadas pela Auditar','Veja visitas, vistorias, DDS, treinamentos, integrações e acompanhamentos realizados.'],
  photoEvidence:['Evidências fotográficas','Consulte as fotos registradas pela Auditar, DDS, treinamentos, vistorias, rondas e correções autorizadas.'],
  safety:['Situações de segurança observadas','Acompanhe atos inseguros, condições inseguras, recorrências e setores que merecem atenção.'],
  corrections:['Correções informadas pela empresa','Veja o que a empresa sinalizou como corrigido e o que ainda aguarda validação da Auditar.'],
  reports:['Relatórios publicados','Acesse os relatórios e PDFs disponibilizados pela Auditar.'],
  documents:['Documentos e validades','Consulte documentos cadastrados e próximos vencimentos.'],
  agenda:['Agenda e prazos','Acompanhe compromissos, treinamentos, reuniões e vencimentos programados.'],
  incidents:['Acidentes e ocorrências','Acompanhe registros administrativos de ocorrências e respectivas providências.'],
  requests:['Solicitar apoio à Auditar','Registre uma solicitação vinculada à empresa e acompanhe sua situação.'],
  history:['Histórico','Veja os registros e movimentações mais recentes do acompanhamento.'],
  units:['Estabelecimentos','Acompanhe cada unidade do grupo, visitas e situação atual.'],
  cipa:['CIPA por unidade','Consulte apenas as unidades em que o acompanhamento da CIPA está habilitado.'],
  groups:['Gestão de grupos','Cadastre e organize grupos, estabelecimentos e acessos autorizados.']
 };
 if(key==='overview'){
   const d=$('dashboard');if(d){$('mainGreeting').textContent=d.dataset.overviewTitle||'Painel Gerencial de SST';$('welcome').textContent=d.dataset.overviewSubtitle||'';}
 }else if(copy[key]){$('mainGreeting').textContent=copy[key][0];$('welcome').textContent=copy[key][1];}
 try{window.scrollTo({top:0,behavior:'smooth'});}catch(_){window.scrollTo(0,0);}
}
function vSectionJump(key){
 if(key==='groups'){
   activePortalView='groups';sessionStorage.setItem('auditar_portal_view','groups');
   portalMode='group';sessionStorage.setItem('auditar_portal_mode','group');loadGroup();return;
 }
 vApplyView(key);
}
document.querySelectorAll('[data-portal-nav]').forEach(b=>b.onclick=()=>vSectionJump(b.dataset.portalNav));
function vAttention(company){const box=vBox('O que precisa de atenção agora','♧','Ver todas',()=>vSectionJump('actions'),'attention-box');
 const rows=managerOpenProblems(company),actions=(company.actions||[]).filter(r=>statusBucket(r)!=='done'),items=[];
 rows.forEach(row=>items.push({row,kind:'nc'}));if(!rows.length)actions.forEach(row=>items.push({row,kind:'action'}));
 if(!items.length){box.append(vEmpty('Nenhuma ocorrência prioritária publicada para consulta. Isso não substitui a vistoria técnica.'));return box;}
 items.slice(0,4).forEach(({row,kind})=>{
 const line=vNode('div','attention-row');const priority=/alta|cr[ií]tic|imediat/i.test(row.priority||'')?'high':'';
 line.append(vText(priority?'ALTA':'ATENÇÃO','severity '+priority));const info=vNode('div');info.append(vNode('strong','',row.title||row.description||'Ocorrência'),vNode('small','',[row.sector?'Setor: '+row.sector:'',row.responsible?'Responsável: '+row.responsible:'',row.dueDate?'Prazo: '+row.dueDate:''].filter(Boolean).join('  •  ')));
 const btn=vButton('Ver detalhes',()=>{
   const details=document.querySelector('details[data-portal-key="'+CSS.escape(company.id+':plan')+'"]');
   if(details){details.open=true;details.scrollIntoView({behavior:'smooth',block:'start'});}
   else vSectionJump('actions');
 });line.append(info,btn);box.append(line);
 });return box;
}
function vCoverageIndividual(company){const box=vBox('Acompanhamento da empresa','▥','Ver relatórios',()=>vSectionJump('reports'));
 const sum=company.summary||{};box.append(vNode('p','small-note','Os registros abaixo correspondem às publicações autorizadas desta empresa.'));
 const g=vNode('div','coverage-grid');
 [['Vistorias registradas',sum.inspections,'good'],['Problemas em aberto',sum.openNcs,'bad'],['Relatórios disponíveis',(company.reports||[]).length,'']].forEach(([label,n,c])=>{const t=vNode('div','coverage-tile '+c);t.append(vNode('strong','',n==null?'—':n),vNode('small','',label));g.append(t);});box.append(g);
 return box;}
function vKanban(company){const b=vBox('Plano de melhorias','▤','Ver plano completo',()=>{const d=document.getElementById('vPlanDetails');if(d){d.open=true;d.scrollIntoView({block:'start',behavior:'smooth'});}});b.id='vPlan';
 const rows=[],seen=new Set();[...(company.actions||[]),...(company.nonConformities||[])].forEach(r=>{const key=String(r.id||r.title||r.description||'');if(key&&!seen.has(key)){seen.add(key);rows.push(r);}});
 b.append(renderKanban(rows,company));const d=renderImprovementPlan(company);d.id='vPlanDetails';b.append(d);return b;}
function vTraining(company){const b=vBox('Treinamentos e DDS','◈','Ver detalhes',()=>{const d=b.querySelector('details');if(d){d.open=true;d.scrollIntoView({behavior:'smooth'});}});b.id='vTraining';
 const tr=company.trainingSummary||{},dds=company.ddsSummary||{};const g=vNode('div','training-tiles');
 [['Em dia',tr.current,'good'],['Vencidos',tr.expired,'bad'],['Pendentes',tr.pending,'warn'],['Sem registro',tr.missing,'']].forEach(([label,val,cls])=>{const n=vNode('div','training-tile '+cls);n.append(vNode('strong','',val==null?'—':val),vNode('small','',label));g.append(n);});b.append(g);
 const pills=vNode('div','dds-pills');[['DDS no mês',dds.month],['DDS no ano',dds.year],['Participações',dds.participations]].forEach(([label,val])=>{const p=vNode('div','dds-pill');p.append(vNode('strong','',val==null?'—':val),vText(label));pills.append(p);});b.append(pills);b.append(renderTrainingWorkers(company));
 return b;}
function vDownloadBytes(res,defaultName){if(!res||!res.ok){setMessage(res&&res.message||'Arquivo indisponível.',true);return;}
 try{const binary=atob(res.base64),bytes=new Uint8Array(binary.length);for(let i=0;i<binary.length;i++)bytes[i]=binary.charCodeAt(i);const blob=new Blob([bytes],{type:res.mimeType||'application/pdf'}),url=URL.createObjectURL(blob),a=document.createElement('a');a.href=url;a.download=res.fileName||defaultName;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);setMessage('Arquivo preparado para baixar.');}catch(_){setMessage('Não foi possível preparar este arquivo.',true);}}
function vReportDownload(company,r,button){button.disabled=true;button.textContent='Preparando…';let method,args;
 if(r.source==='manual'){method='agGetFile';args=[token,'report',r.id];}
 else if(company.agUnitId){method='agGetPanelPdf';args=[token,company.agUnitId,r.id];}
 else{method='clientPortalReportPdf';args=[token,company.id,r.id];}
 call(method,args,res=>{button.disabled=false;button.textContent='Baixar PDF';vDownloadBytes(res,'Relatorio_Auditar.pdf');},err=>{button.disabled=false;button.textContent='Baixar PDF';setMessage(err,true);});}
function vReports(company){const b=vBox('Relatórios publicados','▧','Ver todos',()=>{const d=b.querySelector('details');if(d)d.open=true;});b.id='vReports';
 const rows=company.reports||[];if(!rows.length)b.append(vEmpty('Nenhum relatório publicado para este estabelecimento.'));
 const all=vNode('div');rows.slice(0,4).forEach(r=>{const line=vNode('div','record-line'),head=vNode('div','row');head.append(vNode('strong','',r.title||'Relatório técnico'));
 if(r.hasPdf){const btn=vButton('Baixar PDF',()=>vReportDownload(company,r,btn));head.append(btn);}line.append(head,vNode('small','',[r.date,r.source==='manual'?'Publicado no módulo de grupos':'Publicado pelo Auditar SST'].filter(Boolean).join(' • ')));all.append(line);});b.append(all);
 if(rows.length>4){const more=vNode('details','activity-toggle');more.append(vNode('summary','','Consultar os '+rows.length+' relatórios'));rows.slice(4).forEach(r=>{const line=vNode('div','record-line');line.append(vNode('strong','',r.title||'Relatório'),vNode('small','',r.date||''));if(r.hasPdf){const btn=vButton('Baixar PDF',()=>vReportDownload(company,r,btn));line.append(btn);}more.append(line);});b.append(more);}return b;}
function vHistory(company){const b=vBox('Histórico recente','◴');b.id='vHistory';const rows=[...(company.inspections||[]),...(company.reports||[])].filter(r=>r.date&&v51InPeriod(r.date)).sort((a,z)=>String(z.date).localeCompare(String(a.date))).slice(0,8);
 if(!rows.length)b.append(vEmpty('Nenhuma atualização recente publicada.'));rows.forEach(r=>{const n=vNode('div','record-line');n.append(vNode('strong','',r.title||'Registro publicado'),vNode('small','',r.date||''));b.append(n);});return b;}

function vTrendBox(rows,coverage){
 const b=vBox('Evolução das pendências','▥');b.classList.add('trend-box');
 const now=new Date(),months=[];for(let i=5;i>=0;i--){const d=new Date(now.getFullYear(),now.getMonth()-i,1);months.push({y:d.getFullYear(),m:d.getMonth(),label:['Jan','Fev','Mar','Abr','Mai','Jun','Jul','Ago','Set','Out','Nov','Dez'][d.getMonth()]});}
 const parse=v=>{if(!v)return null;const raw=String(v).trim();const d=/^\d{4}-\d{2}-\d{2}/.test(raw)?new Date(raw.slice(0,10)+'T12:00:00'):new Date(raw);return Number.isNaN(d.getTime())?null:d;};
 const source=(rows||[]).map(r=>({created:parse(r.createdAt||r.date),done:parse(r.verifiedAt||r.resolvedAt||r.closedAt),status:statusBucket(r)})).filter(r=>r.created||r.done);
 if(!source.length){b.append(vEmpty('O histórico mensal aparecerá quando houver registros com data suficiente para comparação.'));if(coverage)b.append(vCoverageInline(coverage));return b;}
 const values=months.map(mm=>{const end=new Date(mm.y,mm.m+1,0,23,59,59);let open=0,done=0;source.forEach(r=>{if(r.created&&r.created<=end&&(!r.done||r.done>end))open++;if(r.done&&r.done<=end)done++;});return {open,done};});
 const max=Math.max(1,...values.flatMap(v=>[v.open,v.done]));const W=520,H=160,L=28,R=10,T=12,B=28,plotW=W-L-R,plotH=H-T-B;const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 '+W+' '+H);
 [0,.25,.5,.75,1].forEach(fr=>{const y=T+plotH*(1-fr),ln=document.createElementNS(svg.namespaceURI,'line');ln.setAttribute('x1',L);ln.setAttribute('x2',W-R);ln.setAttribute('y1',y);ln.setAttribute('y2',y);ln.setAttribute('class','trend-grid-line');svg.append(ln);const tx=document.createElementNS(svg.namespaceURI,'text');tx.setAttribute('x',2);tx.setAttribute('y',y+3);tx.setAttribute('class','trend-label');tx.textContent=Math.round(max*fr);svg.append(tx);});
 const points=(key)=>values.map((v,i)=>[L+(plotW*(i/(values.length-1||1))),T+plotH*(1-v[key]/max)]);const poly=(pts,cls)=>{const p=document.createElementNS(svg.namespaceURI,'polyline');p.setAttribute('points',pts.map(x=>x.join(',')).join(' '));p.setAttribute('class',cls);svg.append(p);};const op=points('open'),dn=points('done');poly(op,'trend-open');poly(dn,'trend-done');
 const circles=(pts,cls)=>pts.forEach(pt=>{const c=document.createElementNS(svg.namespaceURI,'circle');c.setAttribute('cx',pt[0]);c.setAttribute('cy',pt[1]);c.setAttribute('r',3.5);c.setAttribute('class',cls);svg.append(c);});circles(op,'trend-point-open');circles(dn,'trend-point-done');
 months.forEach((m,i)=>{const t=document.createElementNS(svg.namespaceURI,'text');t.setAttribute('x',op[i][0]);t.setAttribute('y',H-6);t.setAttribute('text-anchor','middle');t.setAttribute('class','trend-label');t.textContent=m.label;svg.append(t);});
 const wrap=vNode('div','trend-wrap');wrap.append(svg);const last=values[values.length-1],tip=vNode('div','trend-tooltip');tip.append(vNode('b','',months[months.length-1].label),vNode('div','bad',last.open+' em aberto'),vNode('div','good',last.done+' resolvidas'));wrap.append(tip);b.append(wrap);const legend=vNode('div','trend-legend');const lo=vNode('span');lo.innerHTML='<i class="trend-dot open"></i>Pendências em aberto';const ld=vNode('span');ld.innerHTML='<i class="trend-dot done"></i>Resolvidas';legend.append(lo,ld);b.append(legend);if(coverage)b.append(vCoverageInline(coverage));return b;
}
function vCoverageInline(c){const d=vNode('div','coverage-inline');const a=vNode('span');a.innerHTML='<b>'+c.visited+' de '+c.total+'</b> unidades visitadas';const x=vNode('span','bad');x.innerHTML='<b>'+Math.max(0,c.total-c.visited)+'</b> sem visita no período';const r=vNode('span');r.innerHTML='<b>'+c.reports+'</b> relatórios publicados';d.append(a,x,r);return d;}


// ===== Auditar SST v5.1 — interaction layer =====
let v51Period=sessionStorage.getItem('auditar_period')||'month',v51CustomStart=sessionStorage.getItem('auditar_period_start')||'',v51CustomEnd=sessionStorage.getItem('auditar_period_end')||'',v51Search='';
function v51IsoDay(d){return d.toISOString().slice(0,10)}
function v51Range(){const now=new Date(),end=new Date(now.getFullYear(),now.getMonth(),now.getDate(),23,59,59,999),start=new Date(end);if(v51Period==='month')start.setDate(1);else if(v51Period==='3m'){start.setMonth(start.getMonth()-2);start.setDate(1);}else if(v51Period==='6m'){start.setMonth(start.getMonth()-5);start.setDate(1);}else if(v51Period==='year'){start.setMonth(0,1);}else if(v51Period==='custom'){const a=new Date(v51CustomStart+'T00:00:00'),b=new Date(v51CustomEnd+'T23:59:59');if(!Number.isNaN(a.getTime())&&!Number.isNaN(b.getTime()))return {start:a,end:b,label:'Personalizado'};}return {start,end,label:v51Period==='month'?'Este mês':v51Period==='3m'?'Últimos 3 meses':v51Period==='6m'?'Últimos 6 meses':'Este ano'};}
function v51Date(v){if(!v)return null;let d=new Date(v);if(Number.isNaN(d.getTime())&&/^\d{2}\/\d{2}\/\d{4}/.test(String(v))){const p=String(v).slice(0,10).split('/');d=new Date(+p[2],+p[1]-1,+p[0]);}return Number.isNaN(d.getTime())?null:d;}
function v51InPeriod(v){const d=v51Date(v);if(!d)return false;const r=v51Range();return d>=r.start&&d<=r.end;}
function v51PeriodLabel(){const r=v51Range();return r.label+(v51Period==='custom'?' • '+v51CustomStart.split('-').reverse().join('/')+' a '+v51CustomEnd.split('-').reverse().join('/'):'');}
function v51SetPeriod(key){v51Period=key;sessionStorage.setItem('auditar_period',key);v51Rerender();}
function v51Rerender(){if(portalMode==='group'||portalMode==='group-unit'){if(portalMode==='group-unit'&&selectedUnitId)loadGroupUnit(selectedUnitId);else renderGroup();}else if(current&&current.companies){$('companies').replaceChildren();renderClassicCompanies(current.companies);}}
function v51ControlBar(scope,company){const bar=vNode('div','v51-controlbar'),periods=vNode('div','v51-periods');[['month','Este mês'],['3m','3 meses'],['6m','6 meses'],['year','Este ano'],['custom','Personalizado']].forEach(([k,l])=>{const b=vButton(l,()=>{if(k==='custom'){v51Period='custom';sessionStorage.setItem('auditar_period','custom');v51Rerender();}else v51SetPeriod(k);},'v51-period '+(v51Period===k?'active':''));periods.append(b);});bar.append(periods);const search=vNode('label','v51-search'),input=document.createElement('input');input.type='search';input.placeholder='Buscar ação, setor, NR, relatório, trabalhador…';input.value=v51Search;input.oninput=()=>{v51Search=input.value.trim().toLowerCase();v51ApplySearch(scope,company);};search.append(input);bar.append(search,vNode('span','v51-control-spacer'),vNode('span','v51-current-period','Período: '+v51PeriodLabel()));bar.append(vButton('Imprimir / salvar PDF',()=>window.print(),'secondary'));if(v51Period==='custom'){const custom=vNode('div','v51-custom'),a=document.createElement('input'),b=document.createElement('input');a.type=b.type='date';a.value=v51CustomStart;b.value=v51CustomEnd;custom.append(vNode('span','v51-print-note','De'),a,vNode('span','v51-print-note','até'),b,vButton('Aplicar',()=>{if(!a.value||!b.value||a.value>b.value)return setMessage('Confira as datas do período.',true);v51CustomStart=a.value;v51CustomEnd=b.value;sessionStorage.setItem('auditar_period_start',a.value);sessionStorage.setItem('auditar_period_end',b.value);v51Rerender();},'secondary'));bar.append(custom);}return bar;}
function v51Metric(icon,label,value,hint,cls,action){const card=vMetric(icon,label,value,hint,cls);if(action){card.classList.add('v51-clickable');card.tabIndex=0;card.onclick=action;card.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();action();}};}return card;}
function v51Scroll(selector,fallback){const el=document.querySelector(selector);if(el){el.scrollIntoView({behavior:'smooth',block:'start'});return;}if(fallback)vSectionJump(fallback);}
function v51FilteredActivities(company){const list=((company.management||{}).activities||{}).items||((company.management||{}).activities||{}).recent||[];return list.filter(x=>v51InPeriod(x.date));}
function v51FilteredImprovements(company){const list=((company.management||{}).improvements||{}).items||((company.management||{}).improvements||{}).recent||[];return list.filter(x=>v51InPeriod(x.completedDate||x.date));}
function v51ActivityTimeline(company,title='Atuação da Auditar'){const box=vBox(title,'◷','Ver histórico',()=>vSectionJump('history'));box.classList.add('v51-activity');const list=v51FilteredActivities(company),tl=vNode('div','v51-timeline');if(!list.length){box.append(vEmpty('Nenhuma atividade registrada no período selecionado.'));return box;}list.slice(0,10).forEach(x=>{const item=vNode('div','v51-time-item'),strong=vNode('strong');strong.append(vNode('span','v51-type',x.type||'Atividade'),document.createTextNode(x.title?' • '+x.title:''));item.append(strong,vNode('small','',formatPortalDate(x.date)));tl.append(item);});box.append(tl);return box;}
function v51Attention(company){const box=vAttention(company),s=company.summary||{},t=company.trainingSummary||{},imp=(company.management||{}).improvements||{},chips=vNode('div','v51-alert-summary');const rows=[['Ações vencidas',Number(s.overdueActions)||0,'bad',()=>vSectionJump('actions')],['Treinamentos vencidos',Number(t.expired)||0,'warn',()=>vSectionJump('training')],['Oportunidades abertas',Number(imp.open)||0,'warn',()=>v51Scroll('#v51Improvements','overview')]];rows.forEach(([l,n,c,fn])=>{if(n>0){const chip=vNode('button','v51-alert-chip '+c,n+' '+l.toLowerCase());chip.type='button';chip.onclick=fn;chips.append(chip);}});if(chips.childElementCount)box.insertBefore(chips,box.children[1]||null);return box;}
function v51SearchDataset(company){const out=[];const push=(kind,title,meta,action)=>{out.push({kind,title:String(title||''),meta:String(meta||''),action});};(company.actions||[]).forEach(x=>push('Ação',x.title||x.description,[x.sector,x.normative,x.responsible,x.status].filter(Boolean).join(' • '),()=>vSectionJump('actions')));(company.nonConformities||[]).forEach(x=>push('Problema',x.title||x.description,[x.sector,x.normative,x.status].filter(Boolean).join(' • '),()=>vSectionJump('actions')));(company.reports||[]).forEach(x=>push('Relatório',x.title,[x.date,x.status].filter(Boolean).join(' • '),()=>vSectionJump('reports')));((((company.management||{}).improvements||{}).items)||[]).forEach(x=>push('Melhoria',x.title,[x.sector,x.priority,x.status].filter(Boolean).join(' • '),()=>v51Scroll('#v51Improvements','overview')));(company.trainingPendingWorkers||[]).forEach(x=>push('Treinamento',x.worker,[x.training,x.sector,x.status].filter(Boolean).join(' • '),()=>vSectionJump('training')));v51FilteredActivities(company).forEach(x=>push(x.type,x.title,formatPortalDate(x.date),()=>vSectionJump('history')));return out;}
function v51ApplySearch(scope,company){document.querySelectorAll('.v51-search-results').forEach(x=>x.remove());if(!v51Search)return;const host=scope&&scope.nodeType?scope:document.querySelector('.unified-company');if(!host||!company)return;const rows=v51SearchDataset(company).filter(x=>(x.title+' '+x.meta+' '+x.kind).toLowerCase().includes(v51Search)).slice(0,12),box=vNode('div','v51-search-results executive-box');box.append(vNode('div','box-title','Resultados da busca'));if(!rows.length)box.append(vEmpty('Nenhum resultado encontrado nesta empresa.'));rows.forEach(x=>{const r=vNode('div','v51-search-result'),info=vNode('div');info.append(vNode('b','',x.kind+' • '+x.title),vNode('small','',x.meta));r.append(info,vButton('Abrir',x.action,'secondary'));box.append(r);});const control=host.querySelector('.v51-controlbar');if(control)control.insertAdjacentElement('afterend',box);}
function v51ImprovementBox(company){const imp=(company.management||{}).improvements||{},list=v51FilteredImprovements(company),box=vBox('Oportunidades e melhorias','↗','Ver todas',()=>{const d=box.querySelector('details');if(d)d.open=true;});box.id='v51Improvements';const stats=vNode('div','training-tiles'),executed=list.filter(x=>x.kind==='EXECUTADA').length,opened=list.filter(x=>x.kind!=='EXECUTADA').length;[['Oportunidades no período',opened,'warn'],['Melhorias executadas',executed,'good'],['Abertas atualmente',imp.open||0,'']].forEach(([l,n,c])=>{const t=vNode('div','training-tile '+c);t.append(vNode('strong','',n),vNode('small','',l));stats.append(t);});box.append(stats);const d=vNode('details','drill');d.append(vNode('summary','','Registros do período ('+list.length+')'));if(!list.length)d.append(vEmpty('Nenhuma oportunidade ou melhoria registrada no período.'));list.slice(0,30).forEach(r=>{const line=vNode('div','record-line');line.append(vNode('strong','',r.title||'Melhoria'),vNode('small','',[r.kind==='EXECUTADA'?'Executada':'Oportunidade',r.sector,r.status,r.priority,formatPortalDate(r.completedDate||r.date)].filter(Boolean).join(' • ')));d.append(line);});box.append(d);return box;}
function v51MobileNav(){let n=document.getElementById('v51MobileNav');if(n)return;n=vNode('nav','v51-mobile-nav');n.id='v51MobileNav';[['⌂','Início','overview'],['!','Ações','actions'],['◈','Treinos','training'],['▧','Relatórios','reports']].forEach(([ic,l,k])=>{const b=vButton('',()=>vSectionJump(k));b.dataset.v51nav=k;b.append(vNode('b','',ic),document.createTextNode(l));n.append(b);});document.body.append(n);}
function v51SyncMobileNav(){document.querySelectorAll('[data-v51nav]').forEach(b=>b.classList.toggle('active',b.dataset.v51nav===activePortalView));}
function v51GroupOn(g,key){return !(g&&g.panelConfig&&g.panelConfig.modules&&g.panelConfig.modules[key]===false);}
function v54ApplyGroupNav(g){
 const map={actions:'actions',training:'training',reports:'reports',history:'history',auditarActivities:'activities',photoEvidence:'photoEvidence',safetyObservations:'safety',corrections:'corrections',documents:'documents',agenda:'agenda',incidents:'incidents',requests:'requests'};
 Object.entries(map).forEach(([m,k])=>{const b=document.querySelector('[data-portal-nav="'+k+'"]');if(b)b.classList.toggle('module-off',!v51GroupOn(g,m));});
 const cipa=document.querySelector('[data-portal-nav="cipa"]');if(cipa)cipa.classList.toggle('module-off',!v51GroupOn(g,'cipa'));
}

function v51GroupBrand(g){const brand=$('clientBrand'),img=$('clientBrandLogo'),fb=$('clientBrandFallback');if(!brand||!img||!fb)return;brand.classList.remove('hidden');img.classList.add('hidden');fb.classList.remove('hidden');fb.textContent=v5Initials(g&&g.name||'GRUPO');}
const v51OldApplyView=vApplyView;vApplyView=function(key){v51OldApplyView(key);v51SyncMobileNav();};


function v54StatusClass(status){const s=String(status||'').toLowerCase();return /concl|valid|atendid|vigente|realiz/.test(s)?'good':/venc|rejeit|cr[ií]tic|acident/.test(s)?'bad':'warn';}
function v54Wrap(key,title,views,wide=false){const x=vNode('section','v54-module'+(wide?' v54-wide':''));x.dataset.v54Module=key;const clean=String(views||'').split(/\s+/).filter(v=>v&&v!=='overview').join(' ')||key;vMark(x,clean);const h=vNode('div','v54-module-head');h.append(vNode('h3','',title));x.append(h);return x;}
function v54Empty(label){return vNode('div','v54-empty',label);}
function v56SafeNum(v){const n=Number(v);return Number.isFinite(n)&&n>0?n:0;}
const V56_COLORS=['#176f65','#e5a93b','#cb625a','#547996','#4a98a0','#8797a5','#7b6fa5','#5e8a55'];
function v56ViewForModule(k){return {actions:'actions',corrections:'corrections',training:'training',dds:'training',integrations:'training',auditarActivities:'activities',photoEvidence:'photoEvidence',safetyObservations:'safety',incidents:'incidents',documents:'documents',agenda:'agenda',reports:'reports',history:'history',requests:'requests',cipa:'cipa',improvements:'history',evolution:'history',evidence:'corrections',conformity:'overview',workforce:'overview'}[k]||'overview';}
function v56MonthCounts(rows){const now=new Date(),months=[];for(let i=5;i>=0;i--){const d=new Date(now.getFullYear(),now.getMonth()-i,1);months.push({y:d.getFullYear(),m:d.getMonth(),label:['Jan','Fev','Mar','Abr','Mai','Jun','Jul','Ago','Set','Out','Nov','Dez'][d.getMonth()],value:0});}(rows||[]).forEach(r=>{const raw=r.date||r.updatedAt||r.createdAt;if(!raw)return;const d=new Date(raw);if(Number.isNaN(d.getTime()))return;const x=months.find(m=>m.y===d.getFullYear()&&m.m===d.getMonth());if(x)x.value++;});return months.map(m=>[m.label,m.value]);}
function v56StatusCounts(rows){const out={good:0,warn:0,bad:0};(rows||[]).forEach(x=>out[v54StatusClass(x.status)]++);return [['Concluído / vigente',out.good],['Em acompanhamento',out.warn],['Crítico / vencido',out.bad]];}
function v56ChartData(c,key){const s=c.summary||{},t=c.trainingSummary||{},mg=c.management||{},obs=mg.safetyObservations||{},ev=c.evidenceSummary||{},records=c.managementRecords||{};
 if(key==='actions'){const rows=[],seen=new Set();[...(c.actions||[]),...(c.nonConformities||[])].forEach(r=>{const id=String(r.id||r.title||r.description||Math.random());if(!seen.has(id)){seen.add(id);rows.push(r);}});const count={todo:0,doing:0,verify:0,done:0};rows.forEach(r=>count[statusBucket(r)]++);return {type:'donut',title:'Plano de melhorias',subtitle:'Situação das providências',items:[['A fazer',count.todo],['Em andamento',count.doing],['Aguardando Auditar',count.verify],['Concluídas',count.done]],view:'actions'};}
 if(key==='corrections'||key==='evidence')return {type:'donut',title:'Correções da empresa',subtitle:'Validação das evidências enviadas',items:[['Aguardando Auditar',ev.pending||0],['Validadas',ev.validated||0],['Precisam ajuste',ev.rejected||0]],view:'corrections'};
 if(key==='training')return {type:'donut',title:'Treinamentos',subtitle:'Situação dos trabalhadores',items:[['Em dia',t.current||0],['Vencidos',t.expired||0],['Pendentes',t.pending||0],['Sem registro',t.missing||0]],view:'training'};
 if(key==='dds'){const d=c.ddsSummary||{};return {type:'bars',title:'DDS',subtitle:'Atividades registradas',items:[['No mês',d.month||0],['No ano',d.year||0],['Participações',d.participations||0]],view:'training'};}
 if(key==='integrations'){const acts=v51FilteredActivities(c).filter(x=>/integra/i.test(x.type||''));return {type:'bars',title:'Integrações',subtitle:'Registros no período selecionado',items:[['Realizadas',acts.length]],view:'training'};}
 if(key==='safetyObservations')return {type:'bars',title:'Segurança observada',subtitle:'Situações publicadas',items:[['Atos inseguros',obs.unsafeActs||0],['Condições inseguras',obs.unsafeConditions||0],['Recorrentes',obs.recurrent||0],['Boas práticas',obs.conformities||0]],view:'safety'};
 if(key==='auditarActivities'){const by={};v51FilteredActivities(c).forEach(x=>{const k=x.type||'Outras';by[k]=(by[k]||0)+1;});return {type:'bars',title:'Ações realizadas pela Auditar',subtitle:'Atividades no período selecionado',items:Object.entries(by).sort((a,b)=>b[1]-a[1]).slice(0,6),view:'activities'};}
 if(key==='photoEvidence'){const by=(c.photoEvidenceSummary&&c.photoEvidenceSummary.byType)||{};return {type:'bars',title:'Evidências fotográficas',subtitle:'Fotos disponíveis por tipo',items:Object.entries(by).sort((a,b)=>b[1]-a[1]).slice(0,6),view:'photoEvidence'};}
 if(key==='improvements'){const rows=v51FilteredImprovements(c),done=rows.filter(x=>x.kind==='EXECUTADA').length,open=((mg.improvements||{}).open)||0;return {type:'bars',title:'Oportunidades e melhorias',subtitle:'Acompanhamento das melhorias',items:[['Executadas no período',done],['Em aberto',open]],view:'history'};}
 if(key==='reports')return {type:'bars',title:'Relatórios',subtitle:'Publicações nos últimos 6 meses',items:v56MonthCounts(c.reports||[]),view:'reports'};
 if(key==='history')return {type:'bars',title:'Histórico',subtitle:'Registros nos últimos 6 meses',items:v56MonthCounts([...(c.inspections||[]),...(c.reports||[])]),view:'history'};
 if(key==='documents')return {type:'donut',title:'Documentos e validades',subtitle:'Situação dos registros',items:v56StatusCounts(records.documents||[]),view:'documents'};
 if(key==='agenda')return {type:'donut',title:'Agenda e prazos',subtitle:'Situação dos compromissos',items:v56StatusCounts(records.agenda||[]),view:'agenda'};
 if(key==='incidents')return {type:'donut',title:'Acidentes e ocorrências',subtitle:'Situação dos registros',items:v56StatusCounts(records.incidents||[]),view:'incidents'};
 if(key==='requests')return {type:'donut',title:'Solicitações à Auditar',subtitle:'Situação dos pedidos',items:v56StatusCounts(records.requests||[]),view:'requests'};
 if(key==='conformity'){const n=Number(s.conformity);if(!Number.isFinite(n))return null;const pct=Math.max(0,Math.min(100,n));return {type:'donut',title:'Conformidade',subtitle:'Indicador da publicação técnica',items:[['Conforme',pct],['A acompanhar',100-pct]],view:'overview',center:Math.round(pct)+'%'};}
 if(key==='workforce'){const wf=(mg.workforce||{});return {type:'bars',title:'Pessoas acompanhadas',subtitle:'Trabalhadores ativos cadastrados',items:[['Ativos',wf.active||0]],view:'overview'};}
 if(key==='evolution'){const acts=(mg.activities&&mg.activities.items)||[],imps=(mg.improvements&&mg.improvements.items)||[],range=v51Range(),from=range.start,to=range.end,span=Math.max(86400000,to-from),prevTo=new Date(from.getTime()-1),prevFrom=new Date(prevTo.getTime()-span),inRange=(d,a,b)=>{const x=new Date(d);return !Number.isNaN(x.getTime())&&x>=a&&x<=b;};return {type:'bars',title:'Evolução do acompanhamento',subtitle:'Período atual x anterior',items:[['Ações atuais',acts.filter(x=>inRange(x.date,from,to)).length],['Ações anteriores',acts.filter(x=>inRange(x.date,prevFrom,prevTo)).length],['Melhorias atuais',imps.filter(x=>x.kind==='EXECUTADA'&&inRange(x.completedDate||x.date,from,to)).length],['Melhorias anteriores',imps.filter(x=>x.kind==='EXECUTADA'&&inRange(x.completedDate||x.date,prevFrom,prevTo)).length]],view:'history'};}
 return null;
}
function v56ChartVisual(data,compact=false){const host=vNode('div',compact?'v56-module-chart':'');if(!data)return host;const title=vNode('div','v56-chart-title'),copy=vNode('div');copy.append(vNode('h3','',data.title),vNode('small','',data.subtitle||''));title.append(copy);host.append(title);const items=(data.items||[]).map(x=>[String(x[0]),v56SafeNum(x[1])]);const total=items.reduce((a,x)=>a+x[1],0);if(!total){host.append(vNode('div','v56-empty-chart','Ainda não há dados suficientes para montar este gráfico.'));return host;}
 if(data.type==='donut'){const wrap=vNode('div','v56-donut-wrap'),donut=vNode('div','v56-donut'),center=vNode('div','v56-donut-center'),legend=vNode('div','v56-legend');let acc=0,parts=[];items.forEach((x,i)=>{const start=acc;acc+=360*x[1]/total;parts.push(V56_COLORS[i%V56_COLORS.length]+' '+start+'deg '+acc+'deg');const row=vNode('div','v56-legend-row'),dot=vNode('span','v56-dot');dot.style.background=V56_COLORS[i%V56_COLORS.length];row.append(dot,vNode('span','',x[0]),vNode('b','',x[1]));legend.append(row);});donut.style.background='conic-gradient('+parts.join(',')+')';center.append(vNode('b','',data.center||total),vNode('span','',data.center?'indicador':'total'));donut.append(center);wrap.append(donut,legend);host.append(wrap);}else{const bars=vNode('div','v56-bars'),max=Math.max(1,...items.map(x=>x[1]));items.forEach((x,i)=>{const row=vNode('div','v56-bar-row'),track=vNode('div','v56-bar-track'),fill=vNode('div','v56-bar-fill');fill.style.width=(x[1]?Math.max(4,Math.round(100*x[1]/max)):0)+'%';fill.style.background=V56_COLORS[i%V56_COLORS.length];track.append(fill);row.append(vNode('span','',x[0]),track,vNode('b','',x[1]));bars.append(row);});host.append(bars);}return host;}
function v56HomeChart(c,key){const data=v56ChartData(c,key);if(!data)return null;const card=vNode('section','v56-chart-card clickable');const visual=v56ChartVisual(data,false);while(visual.firstChild)card.append(visual.firstChild);const target=data.view||v56ViewForModule(key);if(target&&target!=='overview'){const head=card.querySelector('.v56-chart-title');if(head)head.append(vNode('span','v56-open','Ver módulo →'));card.onclick=()=>vSectionJump(target);}return card;}
function v56ModuleChart(c,key){const data=v56ChartData(c,key);return data?v56ChartVisual(data,true):null;}
function v56AttentionCompact(c){const rows=managerOpenProblems(c),actions=(c.actions||[]).filter(r=>statusBucket(r)!=='done'),items=(rows.length?rows:actions).slice(0,3),box=vNode('section','v56-attention'),head=vNode('div','v56-attention-head');head.append(vNode('h3','','O que precisa de atenção agora'),vButton('Ver plano',()=>vSectionJump('actions'),'secondary manager-btn'));box.append(head);if(!items.length){box.append(v54Empty('Nenhuma pendência prioritária publicada no momento.'));return box;}const list=vNode('div','v56-attention-list');items.forEach(r=>{const high=/alta|cr[ií]tic|imediat/i.test(r.priority||''),row=vNode('div','v56-attention-row');row.append(vNode('span','severity '+(high?'high':''),high?'ALTA':'ATENÇÃO'));const info=vNode('div');info.append(vNode('strong','',r.title||r.description||'Providência'),vNode('small','',[r.sector,r.dueDate&&'Prazo: '+r.dueDate].filter(Boolean).join(' • ')));row.append(info,vNode('span','v56-open','Abrir →'));row.onclick=()=>vSectionJump('actions');list.append(row);});box.append(list);return box;}
function v56HomeDashboard(c){const host=vMark(vNode('section','v56-home'),'overview'),head=vNode('div','v56-home-head'),copy=vNode('div');copy.append(vNode('h2','','Visão geral'),vNode('p','','Resumo executivo. Os detalhes permanecem organizados nas abas laterais.'));head.append(copy,vNode('span','v56-home-badge','Atualização '+v51PeriodLabel()));host.append(head);const wanted=v54Order(c).filter(k=>k!=='summary'&&v5On(c,k)&&v5Home(c,k)&&v56ChartData(c,k));const chosen=wanted.slice(0,4),grid=vNode('div','v56-chart-grid');chosen.forEach(k=>{const card=v56HomeChart(c,k);if(card)grid.append(card);});if(grid.childElementCount)host.append(grid);else host.append(v54Empty('Escolha “Gráfico na Home” na personalização do painel para exibir até 4 resumos visuais aqui.'));if(wanted.length>4)host.append(vNode('div','v56-home-more','Mais '+(wanted.length-4)+' módulo(s) continuam disponíveis no menu lateral.'));if(v5Home(c,'summary'))host.append(v56AttentionCompact(c));return host;}
function v54MetricCatalog(c){
 const s=c.summary||{},t=c.trainingSummary||{},m=c.management||{},wf=m.workforce||{},imp=m.improvements||{},obs=m.safetyObservations||{},ev=c.evidenceSummary||{},records=c.managementRecords||{},
  incidents=(records.incidents||[]).filter(x=>!/concl|encerr|resolv/i.test(x.status||'')),requests=(records.requests||[]).filter(x=>!/concl|encerr|resolv|atendid/i.test(x.status||'')),
  acts=v51FilteredActivities(c),periodImp=v51FilteredImprovements(c).filter(x=>x.kind==='EXECUTADA').length,
  conf=s.total>0&&Number.isFinite(Number(s.conformity))?Math.max(0,Math.min(100,Number(s.conformity)))+'%':'—';
 return {
  actions:['!','Problemas em aberto',s.openNcs,'Situação atual.','card-red',()=>vSectionJump('actions')],
  corrections:['✓','Aguardando Auditar',ev.pending||0,'Correções enviadas pela empresa.','card-amber',()=>vSectionJump('corrections')],
  training:['◈','Treinamentos vencidos',t.expired,'Situação atual.','',()=>vSectionJump('training')],
  workforce:['◎','Trabalhadores',wf.active==null?'—':wf.active,'Ativos cadastrados.','',()=>vSectionJump('training')],
  improvements:['✓','Melhorias executadas',periodImp,'No período selecionado.','card-green',()=>v51Scroll('#v51Improvements','overview')],
  auditarActivities:['◎','Ações da Auditar',acts.length,'No período selecionado.','card-green',()=>vSectionJump('activities')],
  photoEvidence:['▧','Evidências fotográficas',(c.photoEvidenceSummary&&c.photoEvidenceSummary.total)||0,'Fotos disponíveis para consulta.','card-green',()=>vSectionJump('photoEvidence')],
  safetyObservations:['!','Situações observadas',obs.total||0,(obs.unsafeActs||0)+' atos • '+(obs.unsafeConditions||0)+' condições','card-amber',()=>vSectionJump('safety')],
  incidents:['⚠','Ocorrências abertas',incidents.length,'Registros administrativos.','card-red',()=>vSectionJump('incidents')],
  requests:['✉','Solicitações abertas',requests.length,'Pedidos à Auditar.','',()=>vSectionJump('requests')],
  conformity:['▥','Conformidade',conf,conf==='—'?'Sem dados suficientes.':'Indicador da publicação técnica.','card-green',null]
 };
}
function v54TopMetrics(c){
 const metrics=vMark(vNode('div','exec-metrics'),'overview'),cat=v54MetricCatalog(c),chosen=v54Highlights(c);
 (chosen.length?chosen:['actions','corrections','training','auditarActivities']).slice(0,4).forEach(k=>{const d=cat[k];if(d&&v5On(c,k))metrics.append(v51Metric(...d));});
 return metrics;
}
function v54Safety(c){
 const o=c.management&&c.management.safetyObservations||{},box=v54Wrap('safetyObservations','Situações de segurança observadas',(v5Home(c,'safetyObservations')?'overview ':'')+'safety',true);
 const chart=v56ModuleChart(c,'safetyObservations');if(chart)box.append(chart);
 const stats=vNode('div','v54-stat-grid');[['Ato inseguro',o.unsafeActs||0],['Condição insegura',o.unsafeConditions||0],['Recorrentes',o.recurrent||0],['Boas práticas',o.conformities||0]].forEach(([l,n])=>{const x=vNode('div','v54-stat');x.append(vNode('b','',n),vNode('span','',l));stats.append(x);});box.append(stats);
 const open=(c.nonConformities||[]).filter(x=>statusBucket(x)!=='done'),sectors={};open.forEach(x=>{const k=x.sector||'Sem setor informado';sectors[k]=(sectors[k]||0)+1;});const keys=Object.keys(sectors).sort((a,b)=>sectors[b]-sectors[a]).slice(0,6);
 if(keys.length){box.append(vNode('small','','Setores com pendências abertas'));const bars=vNode('div','v54-sector-bars'),max=Math.max(...keys.map(k=>sectors[k]));keys.forEach(k=>{const r=vNode('div','v54-sector'),track=vNode('div','v54-sector-track'),fill=vNode('div','v54-sector-fill');fill.style.width=Math.max(5,Math.round(100*sectors[k]/max))+'%';track.append(fill);r.append(vNode('span','',k),track,vNode('b','',sectors[k]));bars.append(r);});box.append(bars);}
 const list=vNode('div','v54-list');(o.recent||[]).slice(0,8).forEach(x=>{const row=vNode('div','v54-row');row.append(vNode('span','v54-badge '+(/Condição|Ato/.test(x.kind)?'warn':'good'),x.kind),vNode('b','',x.title||x.kind),vNode('small','',[x.sector,x.location,x.date,x.priority].filter(Boolean).join(' • ')));if(x.description)row.append(vNode('p','',x.description));list.append(row);});if(!list.childElementCount)list.append(v54Empty('Nenhuma observação de segurança publicada nesta empresa.'));box.append(list);return box;
}
function v54Corrections(c){
 const e=c.evidenceSummary||{},box=v54Wrap('corrections','Correções informadas pela empresa',(v5Home(c,'corrections')?'overview ':'')+'corrections',true);
 const chart=v56ModuleChart(c,'corrections');if(chart)box.append(chart);
 const stats=vNode('div','v54-stat-grid');[['Aguardando Auditar',e.pending||0],['Validadas',e.validated||0],['Precisam ajuste',e.rejected||0],['Total enviado',e.total||0]].forEach(([l,n])=>{const x=vNode('div','v54-stat');x.append(vNode('b','',n),vNode('span','',l));stats.append(x);});box.append(stats);
 if((e.pending||0)>0){const alert=vNode('div','v54-top-alert');alert.append(vNode('b','','Há '+e.pending+' correção(ões) aguardando sua validação.'),vNode('span','','Abra os envios abaixo para conferir a evidência.'));box.append(alert);
  const list=vNode('div','v54-list');(e.recent||[]).filter(x=>x.status==='PENDENTE_VALIDACAO').slice(0,8).forEach(x=>{const nc=(c.nonConformities||[]).find(n=>String(n.id||'')===String(x.ncId||'')),r=vNode('div','v54-row');r.append(vNode('span','v54-badge warn','Aguardando Auditar'),vNode('b','',nc&&(nc.title||nc.description)||'Correção enviada'),vNode('small','',[nc&&nc.sector,formatPortalDate(x.date),x.hasPhoto?'Com foto':'Sem foto'].filter(Boolean).join(' • ')));if(x.note)r.append(vNode('p','',x.note));list.append(r);});box.append(list);
 }
 if(current&&current.user&&current.user.role==='cliente'){if(v5On(c,'evidence')&&c.permissions&&c.permissions.enviarEvidencia)box.append(renderMyEvidence(c));}
 else {const q=vNode('div');renderQueue(q,c);box.append(q);}
 return box;
}

let v55EvidenceCache={};
function v55EvidenceCacheKey(c){return (c&&c.agUnitId?'unit:':'company:')+String(c&&c.agUnitId||c&&c.id||'');}
function v55LoadEvidence(c,done){const key=v55EvidenceCacheKey(c);if(v55EvidenceCache[key])return done(v55EvidenceCache[key]);const method=c&&c.agUnitId?'agPhotoEvidenceList':'clientPortalPhotoEvidenceList',args=c&&c.agUnitId?[token,c.agUnitId]:[token,c.id];call(method,args,res=>{if(!res||!res.ok){setMessage(res&&res.message||'Não foi possível consultar as evidências.',true);return done([]);}v55EvidenceCache[key]=res.items||[];done(v55EvidenceCache[key]);},err=>{setMessage(err,true);done([]);});}
function v55LoadEvidenceFile(c,id,button,holder){button.disabled=true;button.textContent='Carregando…';const method=c&&c.agUnitId?'agPhotoEvidenceFile':'clientPortalPhotoEvidenceFile',args=c&&c.agUnitId?[token,c.agUnitId,id]:[token,c.id,id];call(method,args,res=>{button.disabled=false;button.textContent='Abrir foto';if(!res||!res.ok){holder.append(vNode('p','error',res&&res.message||'Foto indisponível.'));return;}const img=document.createElement('img');img.alt='Evidência fotográfica';img.src='data:'+res.mimeType+';base64,'+res.base64;holder.append(img);button.remove();},err=>{button.disabled=false;button.textContent='Abrir foto';holder.append(vNode('p','error',err));});}
function v55OpenEvidenceGallery(c,filter){filter=filter||{};v55LoadEvidence(c,items=>{let rows=items.slice();if(filter.recordId)rows=rows.filter(x=>String(x.recordId||'')===String(filter.recordId));if(filter.category)rows=rows.filter(x=>String(x.category||'')===String(filter.category));const overlay=vNode('div','v55-gallery-overlay'),dialog=vNode('div','v55-gallery'),head=vNode('div','v55-gallery-head'),copy=vNode('div');copy.append(vNode('h2','',filter.title||'Evidências fotográficas'),vNode('p','',rows.length+' fotografia(s) disponível(is) • acesso protegido pelo painel'));const close=vButton('×',()=>overlay.remove(),'secondary v55-gallery-close');head.append(copy,close);dialog.append(head);overlay.append(dialog);overlay.onclick=e=>{if(e.target===overlay)overlay.remove();};document.body.append(overlay);const categories=[...new Set(rows.map(x=>x.category).filter(Boolean))];if(!filter.recordId&&categories.length>1){const fr=vNode('div','v55-filter-row'),all=vButton('Todas',()=>render(''),'secondary');all.classList.add('active');fr.append(all);categories.forEach(cat=>{const b=vButton(cat,()=>render(cat),'secondary');b.dataset.category=cat;fr.append(b);});dialog.append(fr);}const list=vNode('div','v55-gallery-list');dialog.append(list);function render(category){if(dialog.querySelector('.v55-filter-row'))dialog.querySelectorAll('.v55-filter-row button').forEach(b=>b.classList.toggle('active',(!category&&b.textContent==='Todas')||b.dataset.category===category));list.replaceChildren();const filtered=category?rows.filter(x=>x.category===category):rows;if(!filtered.length){list.append(v54Empty('Nenhuma fotografia disponível para este filtro.'));return;}filtered.slice(0,120).forEach(x=>{const card=vNode('article','v55-photo-card');card.append(vNode('b','',x.title||x.category||'Evidência'),vNode('small','',[x.category,x.sector,formatPortalDate(x.date)].filter(Boolean).join(' • ')));const actions=vNode('div','v55-photo-actions'),open=vButton('Abrir foto',()=>v55LoadEvidenceFile(c,x.id,open,card),'secondary');actions.append(open);card.append(actions);list.append(card);});}render('');});}
function v55EvidenceLink(c,recordId,count,label){const b=vButton(label||('📷 Ver evidências'+(count?' ('+count+')':'')),()=>v55OpenEvidenceGallery(c,{recordId:recordId,title:'Evidências da atividade'}),'v55-evidence-link');return b;}
function v55PhotoEvidence(c){const box=v54Wrap('photoEvidence','Evidências fotográficas',(v5Home(c,'photoEvidence')?'overview ':'')+'photoEvidence',true),sum=c.photoEvidenceSummary||{},total=Number(sum.total||0),top=vNode('div','v55-evidence-summary');top.append(vNode('div','v55-evidence-total',total),vNode('div','','fotografia(s) disponíveis para consulta'));const chips=vNode('div','v55-category-chips');Object.entries(sum.byType||{}).sort((a,b)=>b[1]-a[1]).slice(0,8).forEach(([k,n])=>chips.append(vNode('span','v55-category-chip',k+' '+n)));top.append(chips);box.append(top);const chart=v56ModuleChart(c,'photoEvidence');if(chart)box.append(chart);if(total){box.append(vButton('📷 Abrir Central de Evidências',()=>v55OpenEvidenceGallery(c,{}),'secondary'));const recent=vNode('div','v54-list');(sum.recent||[]).slice(0,6).forEach(x=>{const r=vNode('div','v54-row');r.append(vNode('span','v54-badge good',x.category||'Foto'),vNode('b','',x.title||'Evidência'),vNode('small','',[x.sector,formatPortalDate(x.date)].filter(Boolean).join(' • ')));recent.append(r);});box.append(recent);}else box.append(v54Empty('Nenhuma evidência fotográfica sincronizada para esta empresa.'));box.append(vNode('small','','As fotos permanecem privadas; o painel abre cada imagem somente após validar o acesso do usuário.'));return box;}

function v54Activities(c){
 const box=v54Wrap('auditarActivities','Ações realizadas pela Auditar',(v5Home(c,'auditarActivities')?'overview ':'')+'activities',true),items=v51FilteredActivities(c);
 const chart=v56ModuleChart(c,'auditarActivities');if(chart)box.append(chart);
 const list=vNode('div','v54-list');items.slice(0,16).forEach(x=>{const r=vNode('div','v54-row');r.append(vNode('span','v54-badge good',x.type||'Atividade'),vNode('b','',x.title||x.type||'Atividade'),vNode('small','',formatPortalDate(x.date)));if(Number(x.photoCount)>0&&x.recordId)r.append(v55EvidenceLink(c,x.recordId,Number(x.photoCount)));list.append(r);});if(!list.childElementCount)list.append(v54Empty('Nenhuma atividade registrada no período selecionado.'));box.append(list);return box;
}
function v54Evolution(c){
 const box=v54Wrap('evolution','Evolução do acompanhamento',(v5Home(c,'evolution')?'overview ':'')+'history'),acts=(c.management&&c.management.activities&&c.management.activities.items)||[],imps=(c.management&&c.management.improvements&&c.management.improvements.items)||[];
 const range=v51Range(),from=range.start,to=range.end,span=Math.max(86400000,to-from),prevTo=new Date(from.getTime()-1),prevFrom=new Date(prevTo.getTime()-span),inRange=(d,a,b)=>{const x=new Date(d);return !Number.isNaN(x.getTime())&&x>=a&&x<=b;};
 const curA=acts.filter(x=>inRange(x.date,from,to)).length,prevA=acts.filter(x=>inRange(x.date,prevFrom,prevTo)).length,curI=imps.filter(x=>x.kind==='EXECUTADA'&&inRange(x.completedDate||x.date,from,to)).length,prevI=imps.filter(x=>x.kind==='EXECUTADA'&&inRange(x.completedDate||x.date,prevFrom,prevTo)).length;
 const stats=vNode('div','v54-stat-grid');[['Atividades no período',curA],['Período anterior',prevA],['Melhorias executadas',curI],['Anterior',prevI]].forEach(([l,n])=>{const x=vNode('div','v54-stat');x.append(vNode('b','',n),vNode('span','',l));stats.append(x);});box.append(stats,vNode('small','','Comparação baseada apenas em registros com data publicada; não representa nota da empresa.'));return box;
}
function v54Cipa(c){
 const info=c.cipaInfo||{},box=v54Wrap('cipa','CIPA',(v5Home(c,'cipa')?'overview ':'')+'cipa');
 if(!info||info.enabled===false){box.append(v54Empty('CIPA não habilitada para esta empresa.'));return box;}
 const list=vNode('div','v54-list'),r=vNode('div','v54-row');r.append(vNode('span','v54-badge '+v54StatusClass(info.status),info.status||'Não informado'),vNode('b','','Mandato / acompanhamento'),vNode('small','',[info.possession&&'Posse: '+info.possession,info.start&&'Início: '+info.start,info.end&&'Término: '+info.end].filter(Boolean).join(' • ')));if(info.notes)r.append(vNode('p','',info.notes));list.append(r);box.append(list);return box;
}
function v54RecordsModule(c,key,title,view,type,emptyText){
 const rec=(c.managementRecords||{})[key]||[],box=v54Wrap(key,title,(v5Home(c,key)?'overview ':'')+view,key==='documents'||key==='agenda');
 const chart=v56ModuleChart(c,key);if(chart)box.append(chart);
 const list=vNode('div','v54-list');rec.slice(0,14).forEach(x=>{const r=vNode('div','v54-row');r.append(vNode('span','v54-badge '+v54StatusClass(x.status),x.status||'Registrado'),vNode('b','',x.title),vNode('small','',[x.priority,x.dueDate&&'Prazo: '+x.dueDate,x.updatedAt&&formatPortalDate(x.updatedAt)].filter(Boolean).join(' • ')));if(x.description)r.append(vNode('p','',x.description));if(current&&current.user&&current.user.role==='admin')r.append(vButton('Editar',()=>v54AdminRecordForm(box,c,type,title,x),'secondary'));list.append(r);});if(!list.childElementCount)list.append(v54Empty(emptyText));box.append(list);
 if(current&&current.user&&current.user.role==='admin'){const b=vButton('+ Adicionar registro',()=>v54AdminRecordForm(box,c,type,title,null),'secondary');b.classList.add('v54-admin-edit');box.append(b);}return box;
}
function v54AdminRecordForm(host,c,type,title,existing){
 const form=vNode('form','v54-form'),name=document.createElement('input'),desc=document.createElement('textarea'),status=document.createElement('input'),due=document.createElement('input'),priority=document.createElement('select');
 name.placeholder='Título';desc.placeholder='Descrição / observação';status.placeholder='Situação (ex.: aberto, vigente, concluído)';due.type='date';name.value=existing&&existing.title||'';desc.value=existing&&existing.description||'';status.value=existing&&existing.status||'';due.value=existing&&existing.dueDate||'';[['','Sem prioridade'],['baixa','Baixa'],['media','Média'],['alta','Alta']].forEach(([v,l])=>priority.append(new Option(l,v)));priority.value=existing&&existing.priority||'';
 const actions=vNode('div','v54-form-actions'),cancel=vButton('Cancelar',()=>form.remove(),'secondary'),save=vButton('Salvar',()=>{},'');save.type='submit';actions.append(cancel,save);form.append(name,desc,status,priority,due,actions);
 form.onsubmit=e=>{e.preventDefault();save.disabled=true;call('clientPortalAdminSaveManagementRecord',[token,{id:existing&&existing.id||'',companyId:c.id,type,title:name.value,description:desc.value,status:status.value||'aberto',priority:priority.value,dueDate:due.value}],r=>{save.disabled=false;if(r&&r.ok){setMessage(r.message);load();}else setMessage(r&&r.message||'Não foi possível salvar.',true);},err=>{save.disabled=false;setMessage(err,true);});};host.append(form);name.focus();
}
function v54Requests(c){
 const box=v54RecordsModule(c,'requests','Solicitações à Auditar','requests','request','Nenhuma solicitação registrada.');
 if(current&&current.user&&current.user.role==='cliente' && c.permissions &&
    c.permissions.tratativas===true && portalMode==='individual'){
    const hint=vNode('p','muted','Para pedir apoio e acompanhar a resposta, utilize Comunicação e tratativas. O histórico ficará no mesmo lugar.');
    const open=vButton('Solicitar apoio na comunicação',()=>{
      auditarTreatmentSetup();
      const selector=$('auditarTreatmentsCompany');
      if(![...selector.options].some(option=>option.value===String(c.id)))return;
      selector.value=String(c.id);
      const panel=$('auditarTreatmentsPanel');
      panel.classList.remove('hidden');
      $('auditarTreatmentsToggle').setAttribute('aria-expanded','true');
      auditarTreatmentFocusSupport=true;
      auditarTreatmentLoadTopics();
      $('auditarTreatmentsShell').scrollIntoView({behavior:'smooth',block:'start'});
    },'secondary');
    box.append(hint,open);
  }else if(current&&current.user&&current.user.role==='cliente'){const form=vNode('form','v54-form'),title=document.createElement('input'),desc=document.createElement('textarea'),priority=document.createElement('select');title.placeholder='Assunto da solicitação';desc.placeholder='Descreva o que precisa da Auditar';[['normal','Normal'],['alta','Alta']].forEach(([v,l])=>priority.append(new Option(l,v)));const send=vButton('Enviar solicitação',()=>{},'');send.type='submit';form.append(title,desc,priority,send);form.onsubmit=e=>{e.preventDefault();send.disabled=true;call('clientPortalSubmitRequest',[token,c.id,title.value,desc.value,priority.value],r=>{send.disabled=false;if(r&&r.ok){setMessage(r.message);load();}else setMessage(r&&r.message||'Não foi possível enviar.',true);},err=>{send.disabled=false;setMessage(err,true);});};box.append(form);}return box;
}
function v54Training(c){const box=v54Wrap('training','Treinamentos e DDS',(v5Home(c,'training')?'overview ':'')+'training',true);const chart=v56ModuleChart(c,'training');if(chart)box.append(chart);box.append(vTraining(c));if(v5On(c,'dds')&&c.ddsSummary){const d=c.ddsSummary,p=vNode('div','v54-stat-grid');[['DDS no mês',d.month],['DDS no ano',d.year],['Participações',d.participations],['Treinamentos registrados',c.trainingRecords&&c.trainingRecords.total]].forEach(([l,n])=>{const x=vNode('div','v54-stat');x.append(vNode('b','',n==null?'—':n),vNode('span','',l));p.append(x);});box.append(p);}const recent=[];if(v5On(c,'dds')&&c.ddsSummary)recent.push(...(c.ddsSummary.recent||[]).map(x=>({...x,_label:'DDS'})));if(v5On(c,'training')&&c.trainingRecords)recent.push(...(c.trainingRecords.recent||[]).map(x=>({...x,_label:'Treinamento'})));const withPhotos=recent.filter(x=>Array.isArray(x.photos)&&x.photos.length).sort((a,b)=>String(b.date||'').localeCompare(String(a.date||''))).slice(0,8);if(withPhotos.length){const list=vNode('div','v54-list');list.append(vNode('small','','Registros com evidência fotográfica'));withPhotos.forEach(x=>{const r=vNode('div','v54-row');r.append(vNode('span','v54-badge good',x._label),vNode('b','',x.title||x._label),vNode('small','',[formatPortalDate(x.date),x.participants!=null?x.participants+' participante(s)':''].filter(Boolean).join(' • ')),v55EvidenceLink(c,x.id,x.photos.length,'📷 Ver fotos ('+x.photos.length+')'));list.append(r);});box.append(list);}if(v5On(c,'training')&&c.permissions&&c.permissions.indicadores)box.append(renderTrainingWorkers(c));return box;}
function v54Actions(c){const box=v54Wrap('actions','Plano de melhorias',(v5Home(c,'actions')?'overview ':'')+'actions',true);const chart=v56ModuleChart(c,'actions');if(chart)box.append(chart);box.append(vKanban(c));box.append(renderImprovementPlan(c));return box;}
function v54Improvements(c){const box=v54Wrap('improvements','Oportunidades de melhoria',(v5Home(c,'improvements')?'overview ':'')+'history');box.id='v51Improvements';box.append(v51ImprovementBox(c));return box;}
function v54Reports(c){const box=v54Wrap('reports','Relatórios publicados',(v5Home(c,'reports')?'overview ':'')+'reports',true);const chart=v56ModuleChart(c,'reports');if(chart)box.append(chart);box.append(vReports(c));return box;}
function v54History(c){const box=v54Wrap('history','Histórico recente',(v5Home(c,'history')?'overview ':'')+'history',true);const chart=v56ModuleChart(c,'history');if(chart)box.append(chart);box.append(vHistory(c),renderRecentRecordsToNode(c));return box;}
function v54OrderedModules(c){
 const nodes={
  actions:()=>v54Actions(c),corrections:()=>v54Corrections(c),safetyObservations:()=>v54Safety(c),auditarActivities:()=>v54Activities(c),photoEvidence:()=>v55PhotoEvidence(c),
  improvements:()=>v54Improvements(c),evolution:()=>v54Evolution(c),training:()=>v54Training(c),cipa:()=>v54Cipa(c),
  incidents:()=>v54RecordsModule(c,'incidents','Acidentes e ocorrências','incidents','incident','Nenhuma ocorrência administrativa cadastrada.'),
  documents:()=>v54RecordsModule(c,'documents','Documentos e validades','documents','document','Nenhum documento/validade cadastrado neste módulo.'),
  agenda:()=>v54RecordsModule(c,'agenda','Agenda e prazos','agenda','agenda','Nenhum compromisso ou prazo cadastrado.'),
  reports:()=>v54Reports(c),history:()=>v54History(c),requests:()=>v54Requests(c)
 };
 const host=vNode('div','v54-module-layout');v54Order(c).forEach(k=>{if(!v5On(c,k)||!nodes[k])return;const n=nodes[k]();if(n)host.append(n);});return host;
}
/* Wrapper exclusivo dos avisos. Se o GS não estiver implantado, não afeta o restante do painel. */
function ctemCallPrefsV2(method,args,success,fail){window.AuditarTransport.call(method,args,success,fail);}
/* Painel do Cliente — preferências pessoais de e-mail das tratativas.
 * Requer ClientTreatmentEmailNotifications.gs e permissão tratativas.
 * Nenhum e-mail é disparado ao exibir esta interface. */
function ctemRenderEmailSettingsV1(company){
  if(!company||!company.id||!company.permissions)return null;
  const staff=!!(current&&current.user&&current.user.role!=='cliente');
  if(!staff&&company.permissions.tratativas!==true)return null;
  const cid=String(company.id),block=vMark(vNode('details','drill ctem-preferences'),'overview corrections');
  const header=vNode('summary','','✉ Avisos por e-mail das tratativas');block.append(header);
  const content=vNode('div','ctem-preferences-content');
  const explanation=vNode('p','muted','Escolha quais acontecimentos devem gerar um aviso automático por e-mail para a SUA conta. Os avisos não encerram não conformidades.');
  const status=vNode('p','muted','Abra para carregar as preferências.');status.setAttribute('role','status');
  const toggle=(label,name)=>{
    const item=vNode('label','ctem-option');const check=document.createElement('input');
    check.type='checkbox';check.dataset.ctem=name;
    item.append(check,vNode('span','',label));return {item,check};
  };
  const enabled=toggle('Habilitar meus avisos por e-mail','enabled');
  const options=staff?[
    toggle('Quando uma empresa informar correção de NC','correcoes'),
    toggle('Quando uma empresa solicitar apoio técnico','apoio')
  ]:[
    toggle('Quando a Auditar responder ou solicitar ajustes','respostas'),
    toggle('Quando a Auditar registrar a verificação técnica','validacoes')
  ];
  const save=vNode('button','secondary','Salvar meus avisos');save.type='button';save.disabled=true;
  content.append(explanation,enabled.item,...options.map(x=>x.item),save,status);block.append(content);
  function load(){
    const session=token;status.textContent='Consultando configurações...';
    ctemCallPrefsV2('clientTreatmentEmailPrefsGet',[session,cid],result=>{
      if(session!==token)return;
      if(!result||!result.ok){status.textContent=(result&&result.message)||'Avisos ainda não disponíveis nesta Central.';return;}
      enabled.check.checked=!!result.enabled;
      options.forEach(x=>{x.check.checked=!!result[x.check.dataset.ctem];});
      save.disabled=false;
      status.textContent=result.email?'E-mail cadastrado: '+result.email:'Esta conta ainda não tem um e-mail válido cadastrado.';
    },err=>{if(session===token)status.textContent=err;});
  }
  let loaded=false;
  block.addEventListener('toggle',()=>{if(block.open&&!loaded){loaded=true;load();}});
  save.onclick=()=>{
    if(save.disabled)return;
    const payload={enabled:enabled.check.checked,correcoes:false,apoio:false,respostas:false,validacoes:false};
    options.forEach(x=>{payload[x.check.dataset.ctem]=x.check.checked;});
    const session=token;save.disabled=true;status.textContent='Salvando...';
    ctemCallPrefsV2('clientTreatmentEmailPrefsSet',[session,cid,payload],result=>{
      if(session!==token)return;
      save.disabled=false;
      status.textContent=result&&result.ok
        ? (result.enabled?'Avisos habilitados.':'Avisos desabilitados.')
        : (result&&result.message)||'Não foi possível salvar. Confira seu cadastro e tente novamente.';
    },err=>{if(session===token){save.disabled=false;status.textContent=err;}});
  };
  return block;
}

function renderCompany(company){
 const shell=vNode('section','panel unified-company');v5CompanyBrand(company);v5ApplyNav(company);v51MobileNav();
 const admin=current&&current.user&&current.user.role==='admin';
 if(admin){const tools=vNode('div','v5-toolbar');tools.append(vButton('⚙ Personalizar painel',()=>v5ConfigDialog('company',company.id,company.name),'secondary'));shell.append(tools);}
 shell.append(v51ControlBar(shell,company));
 const metrics=v54TopMetrics(company);if(metrics.childElementCount)shell.append(metrics);
 const ev=company.evidenceSummary||{};if(admin&&(ev.pending||0)>0){const alert=vMark(vNode('div','v54-top-alert v54-validation-alert'),'overview corrections');alert.append(vNode('b','',ev.pending+' correção(ões) aguardando validação da Auditar'),vButton('Conferir agora',()=>vSectionJump('corrections'),'secondary'));shell.append(alert);}
 shell.append(v56HomeDashboard(company));
 shell.append(v54OrderedModules(company));
 const emails=ctemRenderEmailSettingsV1(company);if(emails)shell.append(emails);
 if(company.permissions&&company.permissions.naoConformidades&&v5On(company,'safetyObservations')){
  const ds=vMark(vNode('details','drill'),'safety');ds.append(vNode('summary','','Problemas encontrados ('+(company.nonConformities||[]).length+')'));
  (company.nonConformities||[]).slice(0,40).forEach(row=>{const e=vNode('div','entry');e.append(vNode('h3','',row.title||row.description||'Registro'));const meta=[row.sector,row.date,row.status,row.priority].filter(Boolean).join(' • ');if(meta)e.append(vNode('div','muted',meta));if(row.description)e.append(vNode('p','',row.description));ds.append(e);});shell.append(ds);
 }
 $('companies').append(shell);if(v51Search)v51ApplySearch(shell,company);v51SyncMobileNav();
}
function renderRecentRecordsToNode(company){const n=vNode('div');renderRecentRecords(n,company);return n;}
function renderClassicCompanies(companies){const select=$('contextPicker'),label=$('contextPickerLabel');select.replaceChildren();
 companies.forEach(c=>{const o=vNode('option','',c.name);o.value=c.id;select.append(o);});
 if(!selectedClassicId||!companies.some(c=>c.id===selectedClassicId))selectedClassicId=companies[0]&&companies[0].id||'';
 select.value=selectedClassicId;label.classList.toggle('hidden',companies.length<=1);select.onchange=()=>{selectedClassicId=select.value;$('companies').replaceChildren();const c=companies.find(v=>v.id===selectedClassicId);if(c){renderCompany(c);vRememberOverviewCopy();vApplyView(activePortalView);}};
 const c=companies.find(v=>v.id===selectedClassicId);if(c){renderCompany(c);vRememberOverviewCopy();vApplyView(activePortalView);}
}
function loadGroup(silent=false){if(!token)return showLogin('');if(groupBusy||(silent&&document.getElementById('groupForm')))return;groupBusy=true;
 if(!silent)setMessage('Carregando grupos e estabelecimentos…');
 const requested=token;call('agBootstrap',[token],res=>{groupBusy=false;if(requested!==token)return;
 if(!res||!res.ok){if(res&&res.code==='SESSION_INVALID')showLogin(res.message);else setMessage(res&&res.message||'Não foi possível consultar grupos.',true);return;}
 groupState=res;current={user:res.user,companies:[]};if(activePortalView==='groups'&&res.user.role!=='admin')activePortalView='overview';showDashboard();$('adminAccess').classList.add('hidden');$('companies').replaceChildren();$('groupWorkspace').classList.remove('hidden');
 if(!selectedGroupId||!res.groups.some(g=>g.id===selectedGroupId))selectedGroupId=res.groups[0]&&res.groups[0].id||'';
 if(selectedUnitId&&!res.units.some(u=>u.id===selectedUnitId&&u.groupId===selectedGroupId))selectedUnitId='';
 const g=res.groups.find(g=>g.id===selectedGroupId);vSetNavigation(true,!!(g&&g.showCipa));
 renderGroup();setMessage('Dados consultados • '+new Date().toLocaleTimeString('pt-BR'));$('welcome').textContent='Acompanhe os estabelecimentos, visitas e providências autorizadas.';
 },err=>{groupBusy=false;setMessage(err,true);});}
function renderGroup(){const host=$('groupWorkspace');host.replaceChildren();if(!groupState)return;
 const gs=groupState.groups,admin=groupState.user.role==='admin';
 const select=$('contextPicker'),label=$('contextPickerLabel');select.replaceChildren();label.classList.remove('hidden');select.disabled=!gs.length;
 if(!gs.length){const empty=vNode('option','','Nenhum grupo cadastrado');empty.value='';select.append(empty);}
 gs.forEach(g=>{const o=vNode('option','','GRUPO: '+g.name+' — Todas as unidades');o.value='group:'+g.id;select.append(o);});
 if(selectedGroupId)groupState.units.filter(u=>u.groupId===selectedGroupId).forEach(u=>{const o=vNode('option','',u.name+' • CNPJ '+u.cnpj);o.value='unit:'+u.id;select.append(o);});
 select.value=gs.length?(selectedUnitId?'unit:'+selectedUnitId:'group:'+selectedGroupId):'';
 select.onchange=()=>{if(select.value.startsWith('unit:')){selectedUnitId=select.value.slice(5);loadGroupUnit(selectedUnitId);return;}
 selectedGroupId=select.value.slice(6);selectedUnitId='';renderGroup();};
 if(admin){const toolbar=vMark(vNode('div','group-commands'),'groups');
  const base=[['← Central ADM','central'],['↻ Sincronizar grupos do app','syncApp'],['+ Cadastrar grupo','group']];
  const scoped=gs.length?[['⚙ Editar grupo atual','editGroup'],['⚙ Configurar painel','panelConfig'],['+ Cadastrar estabelecimento','unit'],['+ Importar estabelecimentos','bulk'],['+ Cadastrar acesso','user'],['+ Registrar visita / relatório','visit'],['+ Registrar pendência','action'],['+ Atualizar CIPA','cipa']]:[];
  base.concat(scoped).forEach(([label,kind])=>toolbar.append(vButton(label,()=>{if(kind==='central'){v53AdminOpen('overview');}else if(kind==='syncApp'){vRequest('agSyncGroupsFromApp',[token],()=>v53AdminGroups());}else if(kind==='editGroup'){if(!selectedGroupId)return setMessage('Selecione ou cadastre um grupo.',true);vAdminForm('group',groupState.groups.find(g=>g.id===selectedGroupId));}else if(kind==='panelConfig'){if(!selectedGroupId)return setMessage('Cadastre um grupo antes de configurar o painel.',true);v5ConfigDialog('group',selectedGroupId,(groupState.groups.find(g=>g.id===selectedGroupId)||{}).name||'Grupo');}else vAdminForm(kind);})));host.append(toolbar);}
 if(!gs.length){vHeaderContext('Gestão de grupos empresariais');const empty=vNode('div','v53-empty');empty.append(vNode('b','','Nenhum grupo cadastrado'),vNode('p','',admin?'Crie o primeiro grupo empresarial ou sincronize os grupos que já chegam do aplicativo.':'Nenhum grupo disponível para este acesso.'));if(admin)empty.append(vButton('+ Cadastrar primeiro grupo',()=>vAdminForm('group')));host.append(empty);return;}
 const g=gs.find(v=>v.id===selectedGroupId);if(!g)return;v51GroupBrand(g);
 const us=groupState.units.filter(u=>u.groupId===g.id);vHeaderContext(g.name+' — Todas as unidades',groupState.serverDate);$('mainGreeting').textContent='Painel gerencial do grupo';
 $('welcome').textContent='Acompanhe as visitas e o que cada estabelecimento precisa resolver.';vSetNavigation(true,g.showCipa&&v51GroupOn(g,'cipa'));v54ApplyGroupNav(g);v51MobileNav();setTimeout(()=>v51SyncMobileNav(),0);const v51bar=v51ControlBar(host,null);host.append(v51bar);const v51input=v51bar.querySelector('input[type=search]');if(v51input)v51input.oninput=()=>{v51Search=v51input.value.trim().toLowerCase();host.querySelectorAll('.v5-unit').forEach(card=>card.classList.toggle('hidden',!!v51Search&&!card.textContent.toLowerCase().includes(v51Search)));host.querySelectorAll('.v51-unit-compare tr').forEach((row,i)=>{if(i)row.classList.toggle('hidden',!!v51Search&&!row.textContent.toLowerCase().includes(v51Search));});};
 const allVisits=groupState.visits.filter(v=>us.some(u=>u.id===v.unitId)&&v.status==='published');
 const manualActions=groupState.actions.filter(a=>us.some(u=>u.id===a.unitId));
 const today=new Date(),months=6,monthStart=new Date(today.getFullYear(),today.getMonth()-(months-1),1);
 const visitPeriod=allVisits.filter(v=>v.date&&v51InPeriod(v.date));
 const visited=new Set(visitPeriod.map(v=>v.unitId));const open=manualActions.filter(a=>a.status!=='concluida');const overdue=open.filter(a=>a.due&&a.due<today.toISOString().slice(0,10));
 const inPeriod=us.length?Math.round(100*visited.size/us.length):null;
 const metrics=vMark(vNode('div','exec-metrics'),'overview');const trainingMetric=v51Metric('◈','Treinamentos vencidos','—','Situação atual nas unidades.','',()=>vSectionJump('training'));trainingMetric.id='groupTrainingMetric';metrics.append(v51Metric('▥','Unidades',us.length,'Clique para comparar as unidades.','card-green',()=>v51Scroll('#v51GroupCompare','units')));if(v51GroupOn(g,'actions'))metrics.append(v51Metric('!','Problemas em aberto',open.length,'Pendências cadastradas no módulo do grupo.','card-red',()=>vSectionJump('actions')));if(v51GroupOn(g,'training'))metrics.append(trainingMetric);if(v51GroupOn(g,'reports'))metrics.append(v51Metric('▧','Relatórios publicados',visitPeriod.length,'Registros publicados no período do grupo.','card-green',()=>vSectionJump('reports')));
 host.append(metrics);
 const grid=vMark(vNode('div','executive-grid'),'overview');const attention=vBox('O que precisa de atenção agora','!','Ver plano',()=>vSectionJump('actions'),'attention-box');
 if(!open.length)attention.append(vEmpty('Nenhuma pendência aberta cadastrada neste módulo. Os registros do aplicativo são consultados no painel da unidade.'));
 open.slice(0,4).forEach(a=>{const line=vNode('div','attention-row'),high=a.priority==='alta';line.append(vText(high?'ALTA':'ATENÇÃO','severity '+(high?'high':'')));const info=vNode('div'),unit=us.find(u=>u.id===a.unitId);info.append(vNode('strong','',a.title),vNode('small','',[unit&&unit.name,a.responsible&&'Responsável: '+a.responsible,a.due&&'Prazo: '+a.due].filter(Boolean).join(' • ')));line.append(info,vButton('Ver detalhes',()=>{selectedUnitId=a.unitId;loadGroupUnit(a.unitId);}));attention.append(line);});grid.append(attention);
 const trend=vTrendBox(manualActions,{visited:visited.size,total:us.length,reports:visitPeriod.length});trend.id='vCoverage';grid.append(trend);if(v51GroupOn(g,'summary')||v51GroupOn(g,'actions'))host.append(grid);
 const middle=vMark(vNode('div','executive-grid equal'),'overview actions training');const plan=vMark(vBox('Plano de melhorias','▤','Ver todos',()=>vSectionJump('actions')),'overview actions');plan.id='vPlan';const kanbanRows=manualActions.map(a=>({id:a.id,title:a.title,status:a.status==='concluida'?'Concluído':a.status==='em_andamento'?'Em andamento':a.status==='aguardando_verificacao'?'Aguardando verificação':'A fazer',sector:(us.find(u=>u.id===a.unitId)||{}).name,dueDate:a.due,responsible:a.responsible}));
 // Group cards link to the authorized unit instead of a client-portal action id.
 const k=vNode('div','kanban');[['em_aberto','A fazer'],['em_andamento','Em andamento'],['aguardando_verificacao','Aguardando conferência'],['concluida','Concluído']].forEach(([status,name])=>{const list=manualActions.filter(a=>a.status===status),col=vNode('div','kanban-col'),head=vNode('div','kanban-title');head.append(vText(name),vText(list.length));col.append(head);if(!list.length)col.append(vNode('small','compact-note','Sem registros'));list.slice(0,4).forEach(a=>{const card=vNode('div','k-card');card.append(vNode('b','',a.title),vNode('small','',(us.find(u=>u.id===a.unitId)||{}).name||''),vButton('Ver providência',()=>{selectedUnitId=a.unitId;loadGroupUnit(a.unitId);},'secondary manager-btn'));col.append(card);});k.append(col);});plan.append(k);if(v51GroupOn(g,'actions'))middle.append(plan);
 const summary=vMark(vBox('Treinamentos e DDS','◈'),'overview training');summary.id='vTraining';summary.append(vEmpty('Selecione um estabelecimento para consultar treinamentos e DDS publicados pelo aplicativo.'));if(v51GroupOn(g,'training'))middle.append(summary);if(middle.childElementCount)host.append(middle);
 const bottom=vMark(vNode('div','executive-grid bottom'),'overview reports history cipa');const reports=vMark(vBox('Relatórios publicados','▧'),'overview reports');reports.id='vReports';if(!allVisits.length)reports.append(vEmpty('Nenhum PDF publicado no módulo de grupos.'));allVisits.slice(0,5).forEach(v=>{const line=vNode('div','record-line'),unit=us.find(u=>u.id===v.unitId);line.append(vNode('strong','',unit?unit.name+' — '+v.type:v.type),vNode('small','',v.date));if(v.hasPdf){const btn=vButton('Baixar PDF',()=>vDownloadReportFile(v.id,btn));line.append(btn);}reports.append(line);});if(v51GroupOn(g,'reports'))bottom.append(reports);
 const history=vMark(vBox('Histórico recente','◴'),'overview history');history.id='vHistory';allVisits.slice().sort((a,b)=>String(b.publishedAt||b.date).localeCompare(String(a.publishedAt||a.date))).slice(0,5).forEach(v=>history.append(vNode('div','record-line',(us.find(u=>u.id===v.unitId)||{}).name+' • '+v.date+' • Relatório publicado')));if(!allVisits.length)history.append(vEmpty('Nenhuma visita publicada.'));if(v51GroupOn(g,'history'))bottom.append(history);
 if(g.showCipa&&v51GroupOn(g,'cipa')){const cipa=vMark(vBox('CIPA por unidade (opcional)','♧','Ver unidades',()=>vSectionJump('units')),'cipa');cipa.id='vCipa';us.filter(u=>u.showCipa).slice(0,8).forEach(u=>{const record=groupState.cipa.find(c=>c.unitId===u.id),line=vNode('div','record-line');line.append(vNode('strong','',u.name),vNode('small','',record?record.status+' • '+[record.start,record.end].filter(Boolean).join(' a '):'Não informado'));cipa.append(line);});if(!us.some(u=>u.showCipa))cipa.append(vEmpty('CIPA desabilitada para as unidades deste grupo.'));bottom.append(cipa);}
 if(bottom.childElementCount)host.append(bottom);
 const unitsBox=vMark(vBox('Estabelecimentos do grupo','▥'),'units');unitsBox.id='vUnits';
 const unitsTable=vNode('table','portal-table unit-list-table'),uHead=vNode('tr');['Estabelecimento','CNPJ','Última visita publicada','Situação'].forEach(x=>uHead.append(vNode('th','',x)));unitsTable.append(uHead);
 us.forEach(u=>{const visits=allVisits.filter(v=>v.unitId===u.id&&v.date).sort((a,b)=>String(b.date).localeCompare(String(a.date))),last=visits[0]||null,row=vNode('tr','click-row');
  const first=vNode('td');first.append(vNode('strong','',u.name),vNode('small','',[u.city,u.state].filter(Boolean).join(' / ')||u.segment||''));
  const status=last?'Visitada':'Sem visita publicada',badge=vNode('span','unit-status '+(last?'good':'warn'),status);row.append(first,vNode('td','',u.cnpj||'—'),vNode('td','',last?last.date:'—'));const st=vNode('td');st.append(badge);row.append(st);row.onclick=()=>loadGroupUnit(u.id);unitsTable.append(row);
 });
 if(us.length)unitsBox.append(unitsTable);else unitsBox.append(vEmpty('Nenhum estabelecimento cadastrado neste grupo.'));host.append(unitsBox);
 const note=vMark(vNode('div','group-banner','Grupos e empresas vinculados no Auditar SST entram automaticamente quando a publicação do app contém o grupo empresarial. Visitas do período consideram somente registros publicados com data; indicadores do aplicativo permanecem separados para evitar contagem duplicada.'),'overview');host.append(note);
 if(admin){const registry=vMark(vBox('Administração • Grupos e estabelecimentos','▦'),'groups');const t=vNode('table','portal-table');const hr=vNode('tr');['Nome / CNPJ','Segmento','Vínculo com o painel','Ações'].forEach(x=>hr.append(vNode('th','',x)));t.append(hr);us.forEach(u=>{const row=vNode('tr');row.append(vNode('td','',u.name+' • '+u.cnpj),vNode('td','',u.segment),vNode('td','',u.companyId?'Vinculado':'Pendente de vínculo'));const td=vNode('td');td.append(vButton('Editar',()=>vAdminForm('unit',u)));row.append(td);t.append(row);});registry.append(t);const people=groupState.users.filter(x=>x.groupId===g.id);if(people.length){registry.append(vNode('h3','small-section','Acessos da diretoria e gerentes'));people.forEach(person=>{const row=vNode('div','record-line'),head=vNode('div','row');head.append(vNode('span','',person.name+' • @'+(person.username||String(person.email||'').split('@')[0])+' • '+(person.role==='grupo'?'Grupo inteiro':'Unidade')),vButton('Editar acesso',()=>vAdminForm('user',person)));row.append(head);registry.append(row);});}host.append(registry);}
 vRememberOverviewCopy();vApplyView(activePortalView);
 // Read-only application metrics stay separate. Never derive visit dates from sync publication timestamps.
 call('agGroupRollup',[token,g.id],res=>{if(!res||!res.ok||selectedGroupId!==g.id||selectedUnitId)return;const metric=document.getElementById('groupTrainingMetric');if(metric){const value=metric.querySelector('.metric-value');if(value)value.textContent=res.counts.trainingExpired==null?'—':res.counts.trainingExpired;}const filteredActivities=(res.recentActivities||[]).filter(x=>v51InPeriod(x.date));const sTiles=vNode('div','training-tiles'),tileData=[];if(v51GroupOn(g,'workforce'))tileData.push(['Trabalhadores',res.counts.workers,'good']);if(v51GroupOn(g,'improvements'))tileData.push(['Oportunidades abertas',res.counts.opportunities,'warn'],['Melhorias executadas',(res.units||[]).reduce((t,u)=>t+(u.improvements||[]).filter(x=>x.kind==='EXECUTADA'&&v51InPeriod(x.completedDate||x.date)).length,0),'good']);if(v51GroupOn(g,'auditarActivities'))tileData.push(['Atividades no período',filteredActivities.length,'good']);if(v51GroupOn(g,'training'))tileData.push(['Treinamentos vencidos',res.counts.trainingExpired,'bad']);
 if(v51GroupOn(g,'corrections'))tileData.push(['Aguardando Auditar',res.counts.pendingValidations,'warn']);
 if(v51GroupOn(g,'safetyObservations'))tileData.push(['Atos inseguros',res.counts.unsafeActs,'warn'],['Condições inseguras',res.counts.unsafeConditions,'warn']);
 if(v51GroupOn(g,'incidents'))tileData.push(['Ocorrências abertas',res.counts.incidentsOpen,'bad']);
 if(v51GroupOn(g,'requests'))tileData.push(['Solicitações abertas',res.counts.requestsOpen,'warn']);
 tileData.push(['Unidades com painel',res.counts.withPublication,'good']);tileData.forEach(([label,n,c])=>{const tile=vNode('div','training-tile '+c);tile.append(vNode('strong','',n==null?'—':n),vNode('small','',label));sTiles.append(tile);});summary.append(sTiles);
 const ug=vNode('div','v5-unit-grid');(res.units||[]).forEach(u=>{const card=vNode('div','v5-unit v51-clickable'),ks=vNode('div','v5-kpis'),periodActs=(u.activities||[]).filter(x=>v51InPeriod(x.date)),periodDone=(u.improvements||[]).filter(x=>x.kind==='EXECUTADA'&&v51InPeriod(x.completedDate||x.date));card.tabIndex=0;card.onclick=e=>{if(e.target.closest('button'))return;loadGroupUnit(u.unitId);};card.append(vNode('h4','',u.name),vNode('small','',u.cnpj||''));[['Trabalhadores',u.workers],['Oportunidades',u.opportunities],['Melhorias período',periodDone.length],['Atividades período',periodActs.length]].forEach(([l,n])=>{const k=vNode('div','v5-kpi');k.append(vNode('b','',n==null?'—':n),vNode('span','',l));ks.append(k);});card.append(ks,vButton('Abrir unidade',()=>loadGroupUnit(u.unitId),'secondary'));ug.append(card);});if(ug.childElementCount)host.append(ug);
 const timeline=vBox('Atuação da Auditar no grupo','◷','','');const tl=vNode('div','v51-timeline');if(!filteredActivities.length)timeline.append(vEmpty('Nenhuma atividade registrada no período selecionado.'));else{filteredActivities.slice(0,12).forEach(a=>{const it=vNode('div','v51-time-item'),st=vNode('strong');st.append(vNode('span','v51-type',a.type||'Atividade'),document.createTextNode(' • '+(a.unitName||'Unidade')));it.append(st,vNode('small','',(a.title||'')+' • '+formatPortalDate(a.date)));tl.append(it);});timeline.append(tl);}if(v51GroupOn(g,'auditarActivities')||v51GroupOn(g,'history'))host.append(vMark(timeline,(v51GroupOn(g,'auditarActivities')?'overview activities ':'overview ')+(v51GroupOn(g,'history')?'history':'')));
 const extraMods=vNode('div','v54-module-layout');
 if(v51GroupOn(g,'safetyObservations')){const x=v54Wrap('safetyObservations','Situações de segurança observadas','overview safety');const st=vNode('div','v54-stat-grid');[['Atos inseguros',res.counts.unsafeActs],['Condições inseguras',res.counts.unsafeConditions]].forEach(([l,n])=>{const z=vNode('div','v54-stat');z.append(vNode('b','',n||0),vNode('span','',l));st.append(z);});x.append(st);extraMods.append(x);}
 if(v51GroupOn(g,'photoEvidence')){const x=v54Wrap('photoEvidence','Evidências fotográficas','overview photoEvidence',true);const st=vNode('div','v55-evidence-summary');st.append(vNode('div','v55-evidence-total',res.counts.photoEvidence||0),vNode('div','','fotografia(s) disponíveis nas unidades com painel publicado'));x.append(st,vNode('small','','Selecione um estabelecimento para abrir e consultar as imagens com acesso protegido.'));extraMods.append(x);}
 if(v51GroupOn(g,'corrections')){const x=v54Wrap('corrections','Correções aguardando Auditar','overview corrections');x.append((res.counts.pendingValidations||0)?vNode('div','v54-top-alert','Há '+res.counts.pendingValidations+' correção(ões) aguardando validação nas unidades.'):v54Empty('Nenhuma correção aguardando validação.'));extraMods.append(x);}
 if(v51GroupOn(g,'incidents')){const x=v54Wrap('incidents','Acidentes e ocorrências','overview incidents');x.append(vNode('div','v54-stat-grid'));const st=x.querySelector('.v54-stat-grid'),z=vNode('div','v54-stat');z.append(vNode('b','',res.counts.incidentsOpen||0),vNode('span','','Ocorrências abertas'));st.append(z);extraMods.append(x);}
 if(v51GroupOn(g,'requests')){const x=v54Wrap('requests','Solicitações à Auditar','overview requests');const z=vNode('div','v54-stat');z.append(vNode('b','',res.counts.requestsOpen||0),vNode('span','','Solicitações abertas'));const st=vNode('div','v54-stat-grid');st.append(z);x.append(st);extraMods.append(x);}
 if(v51GroupOn(g,'documents')){const x=v54Wrap('documents','Documentos e validades','documents');x.append(v54Empty('Selecione um estabelecimento para consultar ou cadastrar documentos e validades.'));extraMods.append(x);}
 if(v51GroupOn(g,'agenda')){const x=v54Wrap('agenda','Agenda e prazos','agenda');x.append(v54Empty('Selecione um estabelecimento para consultar a agenda e os prazos.'));extraMods.append(x);}
 if(extraMods.childElementCount)host.append(extraMods);
 const cmp=vNode('div','executive-box v51-compare-wrap');cmp.id='v51GroupCompare';const h=vNode('div','box-header'),bt=vNode('div','box-title');bt.append(vNode('span','icon-box','≡'),vNode('span','','Comparativo das unidades'));h.append(bt);cmp.append(h);const table=vNode('table','v51-unit-compare'),tr=vNode('tr'),cols=[['Unidade',null]];if(v51GroupOn(g,'workforce'))cols.push(['Trabalhadores','workers']);if(v51GroupOn(g,'actions'))cols.push(['Problemas abertos','openNcs']);if(v51GroupOn(g,'training'))cols.push(['Trein. vencidos','trainingExpired']);if(v51GroupOn(g,'improvements'))cols.push(['Oportunidades','opportunities'],['Melhorias período','periodDone']);if(v51GroupOn(g,'auditarActivities'))cols.push(['Atividades período','periodActs']);cols.forEach(x=>tr.append(vNode('th','',x[0])));table.append(tr);(res.units||[]).forEach(u=>{const r=vNode('tr'),name=vNode('td','v51-unit-link',u.name);name.onclick=()=>loadGroupUnit(u.unitId);const done=(u.improvements||[]).filter(x=>x.kind==='EXECUTADA'&&v51InPeriod(x.completedDate||x.date)).length,acts=(u.activities||[]).filter(x=>v51InPeriod(x.date)).length;r.append(name);cols.slice(1).forEach(c=>{const value=c[1]==='periodDone'?done:c[1]==='periodActs'?acts:u[c[1]];r.append(vNode('td','',value==null?'—':value));});table.append(r);});cmp.append(table);host.append(vMark(cmp,'overview units'));
 },()=>{});
}
function vDownloadReportFile(visitId,button){button.disabled=true;button.textContent='Preparando…';call('agGetFile',[token,'report',visitId],res=>{button.disabled=false;button.textContent='Baixar PDF';vDownloadBytes(res,'Relatorio_Auditar.pdf');},err=>{button.disabled=false;button.textContent='Baixar PDF';setMessage(err,true);});}
function loadGroupUnit(unitId){if(!groupState)return;const u=groupState.units.find(v=>v.id===unitId&&v.groupId===selectedGroupId);if(!u)return setMessage('Estabelecimento não autorizado.',true);
 selectedUnitId=unitId;portalMode='group-unit';sessionStorage.setItem('auditar_portal_mode','group-unit');sessionStorage.setItem('auditar_portal_unit',unitId);
 call('agUnitPortalData',[token,unitId],res=>{if(!res||!res.ok){setMessage(res&&res.message||'Não foi possível consultar esta unidade.',true);return;}
 const company=res.linked&&res.companies&&res.companies[0]||{id:'unlinked-'+u.id,agUnitId:u.id,name:u.name,updatedAt:'',summary:{},trainingSummary:{},ddsSummary:{},permissions:{indicadores:true,naoConformidades:false,acoesCorretivas:false,relatorios:false,enviarEvidencia:false},nonConformities:[],actions:[],reports:[],inspections:[]};
 const manualVisits=groupState.visits.filter(v=>v.unitId===u.id&&v.status==='published');
 company.reports=[...(company.reports||[]),...manualVisits.map(v=>({id:v.id,title:v.type+' — '+u.name,date:v.date,hasPdf:v.hasPdf,source:'manual'}))];
 current={user:{name:groupState.user.name,role:'grupo'},companies:[company]};$('groupWorkspace').classList.add('hidden');$('companies').replaceChildren();
 renderCompany(company);$('mainGreeting').textContent=u.name;$('welcome').textContent='CNPJ '+u.cnpj+' • '+[u.address,u.city,u.state].filter(Boolean).join(', ');vRememberOverviewCopy();vApplyView(activePortalView==='units'||activePortalView==='cipa'||activePortalView==='groups'?'overview':activePortalView);
 $('contextPickerLabel').classList.remove('hidden');const select=$('contextPicker');select.replaceChildren();
 const g=groupState.groups.find(g=>g.id===u.groupId),back=vNode('option','','← '+(g&&g.name||'Grupo')+' — Todas as unidades');back.value='group:'+u.groupId;select.append(back);groupState.units.filter(v=>v.groupId===u.groupId).forEach(v=>{const opt=vNode('option','',v.name+' • '+v.cnpj);opt.value='unit:'+v.id;select.append(opt);});select.value='unit:'+unitId;select.onchange=()=>{if(select.value.startsWith('group:')){selectedUnitId='';portalMode='group';sessionStorage.setItem('auditar_portal_mode','group');sessionStorage.removeItem('auditar_portal_unit');loadGroup();}else loadGroupUnit(select.value.slice(5));};
 const shell=$('companies').firstElementChild,extra=vBox('Registros da assessoria • '+u.name,'▧');
 const actions=groupState.actions.filter(a=>a.unitId===u.id),currentVisits=manualVisits;
 extra.id='vGroupUnitActions';extra.append(vNode('div','group-banner','Registros cadastrados pela Auditar neste portal. Os dados recebidos do aplicativo permanecem em seus respectivos blocos.'));
 if(!actions.length)extra.append(vEmpty('Nenhuma providência cadastrada no módulo de grupos.'));
 actions.forEach(a=>{const d=vNode('details','drill');d.append(vNode('summary','',a.title+' • '+({em_aberto:'A fazer',em_andamento:'Em andamento',aguardando_verificacao:'Aguardando conferência',concluida:'Concluído'}[a.status]||a.status)));d.append(vNode('p','small-note','O que fazer: '+(a.recommendation||'Consulte a Auditar.')),vNode('p','small-note','Base normativa: '+(a.normative||'Não informada.')),vNode('p','small-note','Responsável: '+(a.responsible||'Não informado')+' • Prazo: '+(a.due||'Não informado')));
 if(a.hasPhoto){const btn=vButton('Ver foto enviada',()=>{btn.disabled=true;call('agGetFile',[token,'evidence',a.id],res=>{btn.disabled=false;if(!res||!res.ok)return setMessage(res&&res.message||'Imagem indisponível.',true);const img=vNode('img','photo-preview');img.alt='Evidência enviada';img.src='data:'+res.mimeType+';base64,'+res.base64;d.append(img);},()=>{btn.disabled=false;});});d.append(btn);}
 if(a.status!=='concluida'&&groupState.user.role!=='admin')d.append(vButton('Enviar foto da correção',()=>vUpload('evidence',a.id)));
 if(a.evidenceStatus==='pending'&&groupState.user.role==='admin'){d.append(vButton('Conferir correção',()=>vRequest('agVerifyEvidence',[token,a.id,'approved'],()=>loadGroupUnit(unitId))),vButton('Solicitar ajuste',()=>vRequest('agVerifyEvidence',[token,a.id,'rejected'],()=>loadGroupUnit(unitId))));}
 extra.append(d);});
 if(u.showCipa&&g&&g.showCipa){const cipa=groupState.cipa.find(c=>c.unitId===u.id),p=vBox('CIPA • '+u.name,'♧');p.id='vCipa';p.append(vNode('p','small-note',cipa?cipa.status:'Não informado'),vNode('p','small-note',cipa&&cipa.start?'Início: '+cipa.start+' • Término: '+cipa.end:'Mandato não informado.'));shell.append(p);vSetNavigation(true,true);}else vSetNavigation(true,false);
 shell.append(extra);setMessage(res.linked?'Dados da unidade carregados.':'Esta unidade ainda não possui painel do aplicativo vinculado. Registros manuais disponíveis.');
 },err=>setMessage(err,true));}
function vRequest(method,args,success){setMessage('Salvando informação…');call(method,args,res=>{if(!res||!res.ok){setMessage(res&&res.message||'Não foi possível salvar.',true);return;}setMessage('Informação salva.');if(success)success(res);},err=>setMessage(err,true));}
function vInput(form,label,name,type='text',value='',required=false){const holder=vNode('div'),l=vNode('label','',label),i=vNode(type==='textarea'?'textarea':type==='select'?'select':'input');i.name=name;if(i.tagName==='INPUT')i.type=type;i.required=required;if(value!=null&&type!=='select')i.value=value;holder.append(l,i);form.append(holder);return i;}
function vSelect(form,label,name,choices,value){const i=vInput(form,label,name,'select','',true);choices.forEach(([val,txt])=>{const opt=vNode('option','',txt);opt.value=val;i.append(opt);});i.value=value||choices[0]&&choices[0][0]||'';return i;}
function vModal(kind,title){const host=$('groupWorkspace');host.querySelectorAll('.group-form').forEach(n=>n.remove());const form=vNode('form','group-form');form.id='groupForm';form.append(vNode('h3','',title));const body=vNode('div','columns');form.append(body);const buttons=vNode('div','row'),save=vNode('button','','Salvar'),cancel=vButton('Cancelar',()=>form.remove());save.type='submit';buttons.append(save,cancel);form.append(buttons);host.prepend(form);form.scrollIntoView({block:'start',behavior:'smooth'});return {form,body,save};}
function vFormValues(form){const val={};new FormData(form).forEach((v,k)=>val[k]=v);return val;}
function vOptionsUnits(groupId){return (groupState&&groupState.units||[]).filter(u=>u.groupId===groupId).map(u=>[u.id,u.name+' • '+u.cnpj]);}
function vAdminForm(kind,existing){if(!groupState||groupState.user.role!=='admin')return setMessage('Acesso negado.',true);
 const groupId=selectedGroupId;if(!groupId&&kind!=='group')return setMessage('Cadastre um grupo primeiro.',true);
 const names={group:'Grupo empresarial',unit:'Estabelecimento',user:'Acesso do responsável',visit:'Visita e relatório',action:'Providência',cipa:'CIPA por CNPJ',bulk:'Importação de estabelecimentos'};
 const {form,body,save}=vModal(kind,names[kind]);const add=(...args)=>vInput(body,...args),sel=(...args)=>vSelect(body,...args);
 if(kind==='group'){
 add('Nome do grupo','name','text',existing&&existing.name||'',true);add('Observação (opcional)','notes','text',existing&&existing.notes||'');sel('Mostrar CIPA neste grupo?','showCipa',[['false','Não (padrão)'],['true','Sim']],String(existing&&existing.showCipa===true));
 form.onsubmit=e=>{e.preventDefault();save.disabled=true;vRequest('agSaveGroup',[token,{...vFormValues(form),id:existing&&existing.id||''}],res=>{selectedGroupId=res.id;loadGroup();});save.disabled=false;};
 }else if(kind==='unit'){
 add('Nome fantasia','name','text',existing&&existing.name||'',true);add('Razão social','legalName','text',existing&&existing.legalName||'');add('CNPJ (14 dígitos)','cnpj','text',existing&&existing.cnpj||'',true);add('Endereço','address','text',existing&&existing.address||'');add('Bairro','district','text',existing&&existing.district||'');add('Cidade','city','text',existing&&existing.city||'Teresina');add('UF','state','text',existing&&existing.state||'PI');add('Responsável','manager','text',existing&&existing.manager||'');
 sel('Segmento','segment',[['panificacao','Panificação'],['ceramica','Cerâmica'],['construcao','Construção / obra'],['industria','Indústria'],['comercio','Comércio'],['servicos','Serviços'],['outro','Outro']],existing&&existing.segment||'panificacao');
 sel('Mostrar CIPA na unidade?','showCipa',[['false','Não'],['true','Sim']],String(existing&&existing.showCipa===true));
 const link=sel('Vincular ao painel já publicado','companyId',[['','Sem vínculo por enquanto']],existing&&existing.companyId||'');
 vRequest('agAvailablePanels',[token],res=>{if(!res||!res.ok)return;(res.panels||[]).filter(p=>!p.linkedUnitId||existing&&p.linkedUnitId===existing.id).forEach(p=>{const opt=vNode('option','',p.name+' • '+(p.cnpj||p.id));opt.value=p.id;link.append(opt);});if(existing)link.value=existing.companyId||'';},()=>{});
 form.onsubmit=e=>{e.preventDefault();save.disabled=true;vRequest('agSaveUnit',[token,{...vFormValues(form),id:existing&&existing.id||'',groupId:groupId}],()=>loadGroup());save.disabled=false;};
 }else if(kind==='bulk'){
 const csv=vInput(body,'Arquivo CSV de estabelecimentos','csv','file','',true);csv.accept='.csv,text/csv';form.append(vNode('p','small-note','Cabeçalho: name,legalName,cnpj,address,district,city,state,manager,segment,showCipa,cipaKind,cipaPossession,cipaStart,cipaEnd. Máximo de 100 por lote.'));form.onsubmit=e=>{e.preventDefault();save.disabled=true;const file=csv.files&&csv.files[0];if(!file){save.disabled=false;return;}const reader=new FileReader();reader.onload=()=>{const raw=String(reader.result||'').replace(/^\uFEFF/,'');const lines=raw.split(/\r?\n/).filter(v=>v.trim());if(lines.length<2){save.disabled=false;return setMessage('CSV sem registros.',true);}const separator=lines[0].includes(';')?';':',';const parse=line=>{const result=[];let cur='',quote=false;for(let i=0;i<line.length;i++){const c=line[i];if(c==='"'){if(quote&&line[i+1]==='"'){cur+='"';i++;}else quote=!quote;}else if(c===separator&&!quote){result.push(cur.trim());cur='';}else cur+=c;}result.push(cur.trim());return result;};const keys=parse(lines[0]),items=lines.slice(1).map(line=>{const values=parse(line),row={};keys.forEach((key,i)=>{row[key]=values[i]||'';});return row;});vRequest('agBulkUnits',[token,groupId,items],()=>loadGroup());};reader.onerror=()=>{save.disabled=false;setMessage('Não foi possível ler o CSV.',true);};reader.readAsText(file,'UTF-8');};
 }else if(kind==='user'){
 add('Nome do responsável','name','text',existing&&existing.name||'',true);add('Usuário de acesso','username','text',existing&&(existing.username||String(existing.email||'').split('@')[0])||'',true);add('Senha inicial (mínimo 12 caracteres)','password','password','',!existing);sel('Perfil','role',[['grupo','Diretoria — todas as unidades do grupo'],['unidade','Gerente — somente uma unidade']],existing&&existing.role||'grupo');sel('Unidade (para gerente)','unitId',[['','Selecionar estabelecimento'],...vOptionsUnits(groupId)],existing&&existing.unitId||'');
 sel('Acesso ativo','active',[['true','Sim'],['false','Não']],existing&&existing.active===false?'false':'true');
 form.onsubmit=e=>{e.preventDefault();save.disabled=true;const values=vFormValues(form);values.active=values.active==='true';vRequest('agSaveGroupUser',[token,{...values,id:existing&&existing.id||'',groupId}],()=>loadGroup());save.disabled=false;};
 }else if(kind==='cipa'){
 sel('Estabelecimento','unitId',vOptionsUnits(groupId),'');sel('Situação registrada','kind',[['unknown','Não informado'],['none','Não possui CIPA (informado)'],['designado','Designado registrado'],['cipa','Possui CIPA']], 'unknown');add('Data de posse','possession','date','');add('Início do mandato','start','date','');add('Término do mandato','end','date','');add('Observações','notes','textarea','');
 const loadSaved=()=>{const prior=groupState.cipa.find(c=>c.unitId===form.elements.unitId.value);['kind','possession','start','end','notes'].forEach(key=>{form.elements[key].value=prior&&prior[key]||(['kind'].includes(key)?'unknown':'');});};form.elements.unitId.onchange=loadSaved;loadSaved();form.onsubmit=e=>{e.preventDefault();save.disabled=true;vRequest('agSaveCipa',[token,vFormValues(form)],()=>loadGroup());save.disabled=false;};
 }else if(kind==='visit'){
 sel('Estabelecimento','unitId',vOptionsUnits(groupId),'');add('Data da visita','date','date',new Date().toISOString().slice(0,10),true);add('Tipo de relatório','type','text','Vistoria técnica',true);add('Técnico responsável','technician','text','');add('Resumo da visita','summary','textarea','');
 const file=add('Relatório em PDF (até 4 MB)','pdf','file','');file.accept='application/pdf';const publish=sel('Após anexar o PDF','publish',[['no','Salvar rascunho'],['yes','Publicar para a diretoria']], 'yes');
 form.onsubmit=e=>{e.preventDefault();save.disabled=true;const vals=vFormValues(form);delete vals.pdf;const f=file.files&&file.files[0];if(publish.value==='yes'&&!f){save.disabled=false;return setMessage('Selecione o PDF para publicar a visita.',true);}vRequest('agSaveVisit',[token,vals],res=>{if(f)vUpload('report',res.id,f,publish.value==='yes',()=>loadGroup());else loadGroup();});};
 }else if(kind==='action'){
 sel('Estabelecimento','unitId',vOptionsUnits(groupId),'');add('Problema encontrado','title','text','',true);add('Descrição','description','textarea','');add('O que precisa ser feito','recommendation','textarea','');add('NR / base normativa','normative','text','');sel('Prioridade','priority',[['media','Média'],['alta','Alta'],['baixa','Baixa']], 'media');add('Responsável','responsible','text','');add('Prazo','due','date','');
 form.onsubmit=e=>{e.preventDefault();save.disabled=true;vRequest('agSaveAction',[token,vFormValues(form)],()=>loadGroup());};
 }
}
function vUpload(kind,id,selectedFile,autoPublish=false,onComplete){const upload=(file)=>{if(!file)return;const max=4*1024*1024;if(file.size>max){setMessage('Arquivo maior que 4 MB.',true);return;}
 const reader=new FileReader();reader.onerror=()=>setMessage('Não foi possível ler o arquivo.',true);reader.onload=()=>{
 const base64=String(reader.result||'').split(',')[1]||'';vRequest('agUploadFile',[token,{kind:kind,entityId:id,fileName:file.name,mimeType:file.type,base64}],()=>{
 if(kind==='report'&&autoPublish)vRequest('agPublishVisit',[token,id,true],()=>onComplete&&onComplete());else if(onComplete)onComplete();else if(selectedUnitId)loadGroupUnit(selectedUnitId);else loadGroup();});
 };reader.readAsDataURL(file);};
 if(selectedFile)return upload(selectedFile);
 const input=document.createElement('input');input.type='file';input.accept=kind==='report'?'application/pdf':'image/jpeg,image/png,image/webp';input.onchange=()=>upload(input.files&&input.files[0]);input.click();}
// Admin access to unification is in the portal, never via a separate iframe/site.

$('newClient').onclick=()=>adminForm(null);
$('cancelClient').onclick=()=>{$('clientForm').classList.add('hidden');$('clientPassword').value='';adminNotice('');};
$('clientForm').onsubmit=event=>{
 event.preventDefault();
 const id=$('clientUserId').value,companyId=$('clientCompany').value;
 if(!companyId){adminNotice('Selecione uma empresa com painel publicado.',true);return;}
 const password=$('clientPassword').value;
 if(!id&&password.length<8){adminNotice('Defina uma senha de pelo menos 8 caracteres.',true);return;}
 const username=$('clientEmail').value.trim().toLowerCase();
  const contactEmail=$('clientContactEmail').value.trim().toLowerCase();
  if(contactEmail && (!/^[a-z0-9][a-z0-9._%+\-]*@[a-z0-9.-]+\.[a-z]{2,}$/i.test(contactEmail) || /\.local$/i.test(contactEmail))){
    adminNotice('Informe um e-mail real válido para receber avisos ou deixe vazio.',true);return;}
 if(!/^[a-z0-9][a-z0-9._-]{2,59}$/.test(username)){adminNotice('Use um usuário de 3 a 60 caracteres com letras, números, ponto, traço ou sublinhado.',true);return;}
 const save=$('saveClient');save.disabled=true;adminNotice('Salvando acesso…');
 const clientPermissions={};
 CLIENT_PERMISSION_KEYS.forEach(key=>{clientPermissions[key]=$('cp_'+key).checked;});
 call('clientPortalAdminSaveClient',[token,{
  id:id,name:$('clientName').value.trim(),username:username,contactEmail:contactEmail,
  password:password,companyId:companyId,active:$('clientActive').checked,
  clientPermissions:clientPermissions
 }],result=>{
  save.disabled=false;$('clientPassword').value='';
  if(!result||!result.ok){adminNotice(result&&result.message||'Não foi possível salvar.',true);return;}
  $('clientForm').classList.add('hidden');
  adminLoadUsers();adminNotice(result.message||'Acesso salvo.');
 },err=>{save.disabled=false;$('clientPassword').value='';adminNotice(err,true);});
};
$('loginForm').onsubmit=event=>{
 event.preventDefault();
 if($('enter').disabled)return;
 $('loginError').textContent='';
 setLoginBusy(true,'auth');
 const identifier=$('email').value.trim().toLowerCase();
 const credential=$('password').value;
 call('agUnifiedLogin',[identifier,credential],res=>{
  if(!res||!res.ok){
   setLoginBusy(false);$('password').value='';
   $('loginError').textContent=res&&res.message||'Não foi possível entrar.';
   return;
  }
  token=res.token;portalMode=res.portalMode==='group'?'group':'individual';selectedGroupId='';selectedUnitId='';
  sessionStorage.setItem('auditar_client_portal_session',token);sessionStorage.setItem('auditar_portal_mode',portalMode);
  setLoginBusy(true,'loading');
  if(portalMode==='individual'&&res.user&&res.user.role==='admin'){
   v53AdminUser=res.user;v53AdminView='overview';current={user:res.user,companies:[]};
   showDashboard();$('welcome').textContent=res.user.name+' • Auditar';$('mainGreeting').textContent='Central Administrativa';
   $('companies').replaceChildren();v53AdminBar(true);setMessage('Acesso liberado. Carregando informações…');
  }
  load();
 },err=>{
  setLoginBusy(false);$('password').value='';
  $('loginError').textContent=err||'Falha na comunicação. Tente novamente.';
 });
};
$('closeAdminAccess').onclick=()=>{$('adminAccess').classList.add('v52-collapsed');if(v53AdminUser)v53AdminOpen('overview');};
$('refresh').onclick=load;
$('logout').onclick=()=>{const old=token,wasGroup=portalMode==='group'||portalMode==='group-unit';showLogin('');call(wasGroup?'agLogout':'clientPortalLogout',[old],()=>{},()=>{});};
let autoRefreshTimer=null;
function armAutoRefresh(){
 if(autoRefreshTimer)clearInterval(autoRefreshTimer);
 autoRefreshTimer=setInterval(()=>{
  if(token&&!document.hidden){if(portalMode==='group')loadGroup(true);else if(portalMode==='individual'&&current&&current.user&&current.user.role==='cliente')load(true);}
 },60000);
}
document.addEventListener('visibilitychange',()=>{
 if(!document.hidden&&token){if(portalMode==='group')loadGroup(true);else if(portalMode==='individual'&&current&&current.user&&current.user.role==='cliente')load(true);}
});
window.addEventListener('focus',()=>{
 if(token){if(portalMode==='group')loadGroup(true);else if(portalMode==='individual'&&current&&current.user&&current.user.role==='cliente')load(true);}
});

// Linha do tempo de tratativas (isolada da atualização normal do portal).
let auditarTreatmentRequestId='';
let auditarTreatmentFocusSupport=false;
const auditarTreatmentTypesClient=[['mensagem','Mensagem'],['esclarecimento','Esclarecimento'],['proposta_prazo','Propor prazo'],['pedido_apoio','Solicitar apoio técnico'],['informar_correcao','Informar correção da NC']];
const auditarTreatmentTypesStaff=[['mensagem','Mensagem'],['resposta_tecnica','Resposta técnica'],['encaminhamento','Encaminhamento'],['solicitar_verificacao','Solicitar verificação'],['reuniao','Registro de reunião'],['revisao_tecnica','Revisão técnica'],['vinculo_acao','Vincular ação existente'],['eficacia_confirmada','Confirmar eficácia']];
function auditarTreatmentRole(){return String(current&&current.user&&current.user.role||'');}
function auditarTreatmentCompanies(){
 const userRole=auditarTreatmentRole();
 if(userRole==='admin'||userRole==='tecnico')return (current&&current.companies||[]);
 return (current&&current.companies||[]).filter(c=>c.permissions&&c.permissions.tratativas===true);
}
function auditarTreatmentStatus(msg,bad){const n=$('auditarTreatmentsStatus');n.textContent=msg||'';n.className=bad?'error':'muted';}
function auditarTreatmentSetup(){
 const options=auditarTreatmentCompanies(),holder=$('auditarTreatmentsShell');
 const eligible=!!token&&portalMode==='individual'&&options.length>0;
 holder.classList.toggle('hidden',!eligible);
 if(!eligible){$('auditarTreatmentsPanel').classList.add('hidden');$('auditarTreatmentsToggle').setAttribute('aria-expanded','false');return;}
 const selector=$('auditarTreatmentsCompany'),previous=selector.value;
 selector.replaceChildren();
 options.forEach(c=>{const el=text('option',c.name||c.id);el.value=String(c.id);selector.append(el);});
 if(options.some(c=>String(c.id)===previous))selector.value=previous;
 const ty=$('auditarTreatmentsType');ty.replaceChildren();
 (auditarTreatmentRole()==='cliente'?auditarTreatmentTypesClient:auditarTreatmentTypesStaff).forEach(p=>{const option=text('option',p[1]);option.value=p[0];ty.append(option);});
 $('auditarTreatmentsExtra').querySelectorAll('input,select').forEach(e=>{e.disabled=auditarTreatmentRole()==='cliente'&&e.id!=='auditarTreatmentsDue';});
}
/** Opções de cliente sempre limitadas ao contexto já autorizado no GS. */
function auditarTreatmentSyncTypes(){
 if(auditarTreatmentRole()!=='cliente')return;
 const topic=String($('auditarTreatmentsTopic').value||'GERAL');
 const ty=$('auditarTreatmentsType'),previous=ty.value;
 const options=auditarTreatmentTypesClient.filter(([id])=>
   (id!=='pedido_apoio'||topic==='GERAL')&&
   (id!=='informar_correcao'||topic!=='GERAL'));
 ty.replaceChildren();
 options.forEach(([id,label])=>{const item=text('option',label);item.value=id;ty.append(item);});
 if(options.some(([id])=>id===previous))ty.value=previous;
}
function auditarTreatmentLoadTopics(){
 const company=$('auditarTreatmentsCompany').value;
 if(!company)return;
 auditarTreatmentStatus('Consultando assuntos…');
 call('clientPortalTreatmentTopics',[token,company],result=>{
  if(!result||!result.ok){auditarTreatmentStatus(result&&result.message||'Não foi possível consultar assuntos.',true);return;}
  const choice=$('auditarTreatmentsTopic'),old=choice.value;choice.replaceChildren();
  (result.topics||[]).forEach(t=>{const el=text('option',t.title||t.id);el.value=t.id;choice.append(el);});
  if([...choice.options].some(o=>o.value===old))choice.value=old;
  auditarTreatmentSyncTypes();
  if(auditarTreatmentFocusSupport){
    if([...choice.options].some(opt=>opt.value==='GERAL'))choice.value='GERAL';
    auditarTreatmentSyncTypes();
    const ty=$('auditarTreatmentsType');
    if([...ty.options].some(opt=>opt.value==='pedido_apoio'))ty.value='pedido_apoio';
    auditarTreatmentFocusSupport=false;
    $('auditarTreatmentsMessage').focus();
  }
  auditarTreatmentLoadInbox();auditarTreatmentLoadEvents();
 },err=>auditarTreatmentStatus(err,true));
}
function auditarTreatmentLoadInbox(){
 const company=$('auditarTreatmentsCompany').value;
 call('clientPortalTreatmentInbox',[token,company],res=>{
  const holder=$('auditarTreatmentsThreads');holder.replaceChildren();
  if(!res||!res.ok){auditarTreatmentStatus(res&&res.message||'Sem acesso à caixa de entrada.',true);return;}
  const counts=res.summary||{};
  auditarTreatmentStatus('Aguardando Auditar: '+(counts.awaitingAuditar||0)+' • Aguardando cliente: '+(counts.awaitingClient||0)+' • Atrasados: '+(counts.overdue||0));
  (res.threads||[]).forEach(t=>{
   const option=text('button',(t.title||'Assunto')+' • '+(t.status||'Em acompanhamento'));option.type='button';option.className='secondary';
   option.onclick=()=>{$('auditarTreatmentsTopic').value=t.topicId;auditarTreatmentSyncTypes();auditarTreatmentLoadEvents();};holder.append(option);
  });
 },err=>auditarTreatmentStatus(err,true));
}
function auditarTreatmentLoadEvents(){
 const company=$('auditarTreatmentsCompany').value,topic=$('auditarTreatmentsTopic').value;
 if(!company||!topic)return;
 const el=$('auditarTreatmentsEvents');el.replaceChildren(text('p','Carregando histórico…','muted'));
 call('clientPortalTreatmentList',[token,company,topic],res=>{
  el.replaceChildren();
  if(!res||!res.ok){el.append(text('p',res&&res.message||'Sem acesso ao histórico.','error'));return;}
  if(res.hasEarlier)el.append(text('p','Exibindo os 150 eventos mais recentes.','muted'));
  (res.events||[]).forEach(ev=>{
    const row=text('div','','auditar-event');row.append(text('strong',(ev.author||'Participante')+' • '+(ev.type||'Mensagem')),
      text('div',ev.message||''),text('small',formatPortalDate(ev.at)+(ev.dueDate?' • Prazo: '+ev.dueDate:'')));
    el.append(row);
  });
  if(!(res.events||[]).length)el.append(text('p','Ainda não há mensagens para este assunto.','muted'));
 },err=>{el.replaceChildren(text('p',err,'error'));});
}
function auditarTreatmentNewId(){
 const uuid=typeof crypto!=='undefined'&&typeof crypto.randomUUID==='function'?crypto.randomUUID().replace(/-/g,''):'';
 return 'msg_'+(uuid||Date.now().toString(36)+'_'+Math.random().toString(36).slice(2,12));
}
function auditarTreatmentPost(e){
 e.preventDefault();
 const company=$('auditarTreatmentsCompany').value,topic=$('auditarTreatmentsTopic').value;
 const type=$('auditarTreatmentsType').value,message=$('auditarTreatmentsMessage').value.trim();
 if(!company||!topic||!message){auditarTreatmentStatus('Selecione a empresa, o assunto e escreva a mensagem.',true);return;}
 if(!auditarTreatmentRequestId)auditarTreatmentRequestId=auditarTreatmentNewId();
 const entry={requestId:auditarTreatmentRequestId,type,message};
 if(auditarTreatmentRole()==='cliente'){
  if(type==='proposta_prazo')entry.dueDate=$('auditarTreatmentsDue').value;
 }else{
  entry.responsible=$('auditarTreatmentsResponsible').value.trim();entry.dueDate=$('auditarTreatmentsDue').value;
  entry.actionId=$('auditarTreatmentsAction').value.trim();entry.verificationMethod=$('auditarTreatmentsVerification').value;
 }
 const btn=$('auditarTreatmentsSend');btn.disabled=true;
 call('clientPortalTreatmentPost',[token,company,topic,entry],res=>{
  btn.disabled=false;
  if(!res||!res.ok){auditarTreatmentStatus(res&&res.message||'Não foi possível registrar. Tente novamente.',true);return;}
  auditarTreatmentRequestId='';$('auditarTreatmentsMessage').value='';
  auditarTreatmentStatus(res.duplicate?'Mensagem já registrada.':'Mensagem registrada.');
  auditarTreatmentLoadEvents();auditarTreatmentLoadInbox();
 },err=>{btn.disabled=false;auditarTreatmentStatus(err,true);});
}
$('auditarTreatmentsToggle').onclick=()=>{
 const box=$('auditarTreatmentsPanel'),wasHidden=box.classList.contains('hidden');box.classList.toggle('hidden',!wasHidden);
 $('auditarTreatmentsToggle').setAttribute('aria-expanded',String(wasHidden));
 if(wasHidden)auditarTreatmentLoadTopics();
};
$('auditarTreatmentsRefresh').onclick=auditarTreatmentLoadTopics;
$('auditarTreatmentsCompany').onchange=()=>{auditarTreatmentRequestId='';auditarTreatmentLoadTopics();};
$('auditarTreatmentsTopic').onchange=()=>{auditarTreatmentRequestId='';auditarTreatmentSyncTypes();auditarTreatmentLoadEvents();};
$('auditarTreatmentsForm').onsubmit=auditarTreatmentPost;
$('auditarTreatmentsMessage').addEventListener('input',()=>{auditarTreatmentRequestId='';});

armAutoRefresh();
if(token)load();
})();
