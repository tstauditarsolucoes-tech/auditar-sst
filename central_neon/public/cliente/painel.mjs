import {ClientPanelSession,permitted,filterFindings} from './session.mjs';
const $=id=>document.getElementById(id);
let selected=null,catalog=null,company=null,tab='overview',generation=0,busy=false,idle;
const session=new ClientPanelSession(fetch,()=>reset('Acesso encerrado. Entre novamente.'));
const fmt=s=>{const d=new Date(s);return s&&Number.isFinite(d.valueOf())?new Intl.DateTimeFormat('pt-BR',{timeZone:'America/Fortaleza',dateStyle:'short'}).format(d):'Não informado';};
const status={open:'Pendente',awaiting_validation:'Aguardando validação técnica',resolved:'Resolvida'};
const priority={low:'Baixa',medium:'Média',high:'Alta',critical:'Crítica'};
function node(tag,text,cls){const x=document.createElement(tag);if(text!=null)x.textContent=String(text);if(cls)x.className=cls;return x;}
function message(text='',error=false){$('notice').textContent=text;$('notice').hidden=!text;$('notice').classList.toggle('error',error);}
function clearContent(){company=null;$('workspace').replaceChildren();$('navigation').replaceChildren();$('content').hidden=true;$('companyName').textContent='Empresas vinculadas';}
function reset(text=''){generation++;session.logout();clearTimeout(idle);selected=null;catalog=null;busy=false;clearContent();$('companySelect').replaceChildren();$('accountName').textContent='';$('companyLimit').hidden=true;$('password').value='';$('email').value='';$('dashboard').hidden=true;$('logout').hidden=true;$('login').hidden=false;$('enter').disabled=false;message(text);}
function activity(){if(!session.signedIn)return;clearTimeout(idle);idle=setTimeout(()=>reset('Sessão encerrada por inatividade.'),15*60*1000);}
for(const event of ['pointerdown','keydown'])document.addEventListener(event,activity,{passive:true});
window.addEventListener('pagehide',()=>reset());document.addEventListener('visibilitychange',()=>{if(document.hidden&&session.signedIn)reset('Acesso encerrado ao sair da página.');});
$('logout').addEventListener('click',()=>reset('Você saiu da conta.'));
function setBusy(v){busy=v;$('enter').disabled=v;$('refresh').disabled=v;}
function applyCatalog(c){
 catalog=c;$('companySelect').replaceChildren();$('accountName').textContent='Olá, '+String(c.profile?.name??'cliente');
 $('companyLimit').hidden=c.truncated!==true;
 for(const item of c.companies){const opt=node('option',item.name);opt.value=item.id;$('companySelect').append(opt);}
 if(!c.companies.length){selected=null;clearContent();message('Nenhuma empresa vinculada à sua conta. Solicite liberação à Auditar.');return;}
 selected=c.companies.some(x=>x.id===selected)?selected:c.companies[0].id;$('companySelect').value=selected;
}
async function load(id){
 const g=++generation;clearContent();selected=id;setBusy(true);message('Consultando registros publicados…');
 try{
  const c=await session.company(id);
  if(g!==generation||!session.signedIn)return;
  company=c;$('companyName').textContent=c.name;$('content').hidden=false;tab='overview';render();message('Dados atualizados.');
 }catch(e){if(g===generation){clearContent();message(e.message,true);}}
 finally{if(g===generation)setBusy(false);}
}
$('loginForm').addEventListener('submit',async e=>{
 e.preventDefault();if(busy)return;const g=++generation;setBusy(true);message('Validando acesso…');
 const password=$('password').value,email=$('email').value.trim();$('password').value='';
 try{
  const c=await session.login(email,password);if(g!==generation||!session.signedIn)return;
  $('email').value='';$('login').hidden=true;$('dashboard').hidden=false;$('logout').hidden=false;activity();applyCatalog(c);
  if(selected)await load(selected);
 }catch(e){if(g===generation)reset(e.message);}
 finally{if(g===generation)setBusy(false);}
});
$('companySelect').addEventListener('change',()=>{if(session.signedIn)load($('companySelect').value);});
$('refresh').addEventListener('click',async()=>{
 if(busy||!session.signedIn)return;const g=++generation;clearContent();setBusy(true);message('Atualizando vínculos…');
 try{const c=await session.catalog();if(g!==generation)return;applyCatalog(c);if(selected)await load(selected);}
 catch(e){if(g===generation){clearContent();message(e.message,true);}}
 finally{if(g===generation)setBusy(false);}
});
function tabs(){return [['overview','Visão geral'],...(permitted(company,'naoConformidades')?[['findings','Não conformidades']]:[]),...(permitted(company,'relatorios')?[['visits','Visitas e relatórios']]:[])];}
function go(id){tab=id;render();}
function section(title){const card=node('section',null,'card');card.append(node('h2',title));$('workspace').append(card);return card;}
function render(){
 $('navigation').replaceChildren();$('workspace').replaceChildren();if(!company)return;
 for(const [id,title] of tabs()){const b=node('button',title);b.type='button';if(id===tab)b.setAttribute('aria-current','page');b.addEventListener('click',()=>go(id));$('navigation').append(b);}
 if(tab==='findings')return findings();
 if(tab==='visits')return visits();
 const box=section('Situação da empresa');
 if(permitted(company,'indicadores')&&company.summary){
  const grid=node('div',null,'metrics');
  for(const [key,label,cls] of [['inspections','Inspeções publicadas',''],['open','Pendências abertas','alert'],['awaitingValidation','Aguardando validação',''],['resolved','Adequações concluídas','good'],['overdue','Pendências atrasadas','alert']]){
   const v=company.summary[key];const card=node('div',null,'metric '+cls);card.append(node('strong',Number.isSafeInteger(v)&&v>=0?v:'—'),node('span',label));grid.append(card);
  }box.append(grid);
 }else box.append(node('p','Indicadores não liberados para sua conta.','muted'));
 const quick=node('div',null,'quick');
 for(const [id,title] of tabs().slice(1)){const b=node('button',title);b.addEventListener('click',()=>go(id));quick.append(b);}box.append(quick);
 box.append(node('p','Somente registros publicados. A confirmação de adequações depende da avaliação técnica da Auditar.','muted'));
 const info=section('Funcionalidades em integração');
 info.append(node('p','Download de relatórios, envio de evidências, tratativas, plano de ação, treinamentos e documentos serão conectados nas próximas etapas. Não estão disponíveis nesta prévia.','muted'));
}
function selectFilter(label,values){const wrap=node('div'),select=node('select');const id='filter-'+label;const l=node('label',label);l.htmlFor=id;select.id=id;for(const [v,t] of values){const opt=node('option',t);opt.value=v;select.append(opt);}wrap.append(l,select);return [wrap,select];}
function findings(){
 const box=section('Não conformidades publicadas'),filters=node('div',null,'filters');
 const searchBox=node('div'),label=node('label','Pesquisar por local ou ocorrência'),search=node('input');label.htmlFor='findSearch';search.id='findSearch';search.type='search';searchBox.append(label,search);
 const [a,s]=selectFilter('Situação',[['','Todas'],...Object.entries(status)]),[b,p]=selectFilter('Prioridade',[['','Todas'],...Object.entries(priority)]);
 filters.append(searchBox,a,b);box.append(filters);const list=node('div');box.append(list);
 function update(){list.replaceChildren();const rows=filterFindings(company,{search:search.value,status:s.value,priority:p.value});
  if(company.findingsTruncated===true)list.append(node('p','Exibindo até 200 registros recentes; resultados filtrados apenas nesta lista.','muted'));
  list.append(node('p',rows.length+' ocorrência(s) exibida(s).','meta'));
  if(!rows.length)list.append(node('p','Nenhuma ocorrência nesta consulta.','empty'));
  for(const f of rows){const item=node('article',null,'entry');item.append(node('h3',f.title),node('p',status[f.status]+' • Prioridade: '+(priority[f.priority]??'Não informada'),'status'),node('p','Local: '+(f.site||'Não informado')+' • Prazo: '+fmt(f.due_at),'meta'),node('p',f.description),node('p','Recomendação: '+(f.recommendation||'Não informada')));list.append(item);}
 }
 search.addEventListener('input',update);s.addEventListener('change',update);p.addEventListener('change',update);update();
}
function visits(){
 const box=section('Histórico de inspeções publicadas'),rows=Array.isArray(company.inspections)?company.inspections:[];
 if(company.inspectionsTruncated===true)box.append(node('p','Exibindo até 200 visitas recentes.','muted'));
 if(!rows.length)box.append(node('p','Nenhuma inspeção publicada.','empty'));
 for(const i of rows){const item=node('article',null,'entry');item.append(node('h3',i.title),node('p','Local: '+(i.site||'Não informado')+' • Data: '+fmt(i.inspected_at),'meta'),node('p','Publicado • Download ainda em integração','status'));box.append(item);}
}
