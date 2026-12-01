// Public demonstration only: never store personal/company data or claim synchronization.
import {demoMemberName} from './daily-welcome.mjs';
import {rightsFor} from './member-rights.mjs';
export function personalActions({meeting=null,minute=null,taskCount=0,inspectionCount=0}={}){
 const rows=[];
 if(minute?.pending)rows.push({id:'minute',title:'Ata para conferir',detail:'Leia a minuta de exemplo e confirme.',target:'minuteTools'});
 if(meeting)rows.push({id:'meeting',title:meeting.days===0?'Reunião hoje':meeting.days===1?'Reunião amanhã':'Próxima reunião',detail:meeting.title+' · '+meeting.date.split('-').reverse().join('/')+' às '+meeting.time,target:'calendarTools'});
 if(inspectionCount>0)rows.push({id:'inspection',title:'Vistoria programada',detail:inspectionCount+' registro(s) programado(s)',target:'scheduled'});
 if(taskCount>0)rows.push({id:'tasks',title:'Minhas tarefas',detail:taskCount+' tarefa(s) em acompanhamento',target:'tasks'});
 return rows;
}
export function absenceDraft(rows,role,meeting,reason){
 if(!rightsFor(role)||role==='representative'||!meeting?.date)throw Error('Selecione uma reunião da comissão.');
 if(!['Imprevisto','Compromisso de trabalho','Motivo pessoal','Outro'].includes(reason))throw Error('Selecione um motivo.');
 const key=role+'|'+meeting.date+'T'+meeting.time;
 return [...rows.filter(x=>x.key!==key),{key,role,date:meeting.date,time:meeting.time,reason,status:'Rascunho local de teste'}];
}
export function mountMemberDay(){
 if(!/^\/demo(?:\/|$)/.test(location.pathname))return;
 const $=id=>document.getElementById(id),home=$('home'),portal=$('portal'),role=$('learningRole');
 if(!home||!portal||!role||$('memberDay'))return;
 const n=(tag,text,cl)=>{const el=document.createElement(tag);if(text!=null)el.textContent=text;if(cl)el.className=cl;return el;};
 const root=n('section',null,'card member-day');root.id='memberDay';
 const list=n('div'),personal=n('details'),stats=n('div'),absences=n('div'),status=n('p',null,'hint');
 status.setAttribute('role','status');
 const reason=n('select');reason.setAttribute('aria-label','Motivo da ausência');for(const v of ['Selecione','Imprevisto','Compromisso de trabalho','Motivo pessoal','Outro']){const o=n('option',v);o.value=v;reason.append(o);}
 const save=n('button','Registrar justificativa de teste');save.type='button';
 const form=n('details');form.append(n('summary','Não poderei participar da próxima reunião'),n('p','Informe apenas a categoria do motivo. Não inclua informações médicas. O registro é fictício, não foi enviado ao TST.','hint'),reason,save,status,absences);
 const card=n('details');card.append(n('summary','Minha carteirinha CIPA'));
 const identity=n('div');card.append(identity);
 personal.append(n('summary','Minha participação'),stats);
 root.append(n('h2','O que preciso fazer?'),n('p','Atividades desta demonstração','hint'),list,form,personal,card);
 const welcome=$('dailyWelcome');if(welcome)welcome.after(root);else home.prepend(root);
 let meeting=null,minute=null,attendance=null,drafts=[];
 const number=id=>{const value=Number($(id)?.textContent);return Number.isSafeInteger(value)&&value>0?value:0;};
 function render(){
  if(portal.hidden){root.hidden=true;return;}root.hidden=false;
  const r=rightsFor(role.value);
  const actions=personalActions({meeting:r?.representative?null:meeting,minute:r?.representative?null:minute,taskCount:number('metricTasks'),inspectionCount:number('metricScheduled')});
  list.replaceChildren();if(!actions.length)list.append(n('p','Nenhuma atividade pendente neste exemplo.'));
  for(const item of actions){const a=n('a',null,'member-day-action');a.href='#'+item.target;a.append(n('strong',item.title),n('span',item.detail),n('span','›','member-day-arrow'));list.append(a);}
  form.hidden=!meeting||!r||r.representative;
  absences.replaceChildren();for(const a of drafts.filter(x=>x.role===role.value)){absences.append(n('p',a.date.split('-').reverse().join('/')+' · '+a.reason+' · '+a.status,'hint'));}
  stats.replaceChildren(n('p','Somente registros desta sessão. Sem ranking e sem indicadores inventados.','hint'));
  stats.append(n('p',attendance==='present'?'Presença conferida: 1 reunião de exemplo':attendance==='absent'?'Ausência registrada: 1 reunião de exemplo':'Presença: ainda não conferida'),n('p',minute?.confirmed?'Minuta: leitura confirmada (teste)':'Minuta: nenhuma confirmação registrada'),n('p','Assinaturas digitais, vistorias e tarefas concluídas: aguardando dados oficiais do Auditar SST.'));
  identity.replaceChildren(n('strong',demoMemberName(role.value)),n('p',r?.representation||''),n('p','Empresa e mandato: exemplo · consulte Meus direitos e meu mandato'),n('p','Carteirinha ilustrativa, não é documento oficial.','hint'));
 }
 save.onclick=()=>{try{drafts=absenceDraft(drafts,role.value,meeting,reason.value);reason.selectedIndex=0;status.textContent='Justificativa de teste registrada nesta sessão.';render();}catch(e){status.textContent=e.message;}};
 document.addEventListener('cipa-calendar-summary',e=>{meeting=e.detail?.meeting||null;render();});
 document.addEventListener('cipa-minute-summary',e=>{minute=e.detail?.minute||null;attendance=e.detail?.attendance||null;render();});
 role.addEventListener('change',()=>{status.textContent='';reason.selectedIndex=0;render();});
 for(const id of ['metricTasks','metricScheduled'])if($(id))new MutationObserver(render).observe($(id),{childList:true,characterData:true,subtree:true});
 new MutationObserver(()=>{if(portal.hidden){drafts=[];meeting=null;minute=null;attendance=null;status.textContent='';reason.selectedIndex=0;}render();}).observe(portal,{attributes:true,attributeFilter:['hidden']});
 const style=n('link');style.rel='stylesheet';style.href='/member-day.css';document.head.append(style);render();
}
