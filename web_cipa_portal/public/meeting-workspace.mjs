import {meetingExample,initialMeeting,meetingAccess,addSuggestion,addAgendaItem,addDecision,draftMeeting,demoRoster,reviewAttendance,releaseMinute,acknowledgeMinute,reopenMinute,minuteProgress,meetingChecklist,updateDecision,removeDecision,requestMinuteCorrection,currentCorrections,setDemoMeetRoom} from './meeting-workspace-logic.mjs';
import {createDemoMinutePdf} from './meeting-pdf.mjs';
import {demoMemberName} from './daily-welcome.mjs';
import {meetingKey,participationOptions} from './meeting-calendar-logic.mjs';
export function mountMeetingWorkspace(){
 if(!/^\/demo(?:\/|$)/.test(location.pathname)||document.getElementById('meetingWorkspace'))return;
 const $=id=>document.getElementById(id),portal=$('portal'),meetings=$('meetings'),role=$('learningRole'),secretary=$('learningSecretary'),mode=$('learningMode');
 if(!portal||!meetings||!role||!secretary||!mode)return;
 const n=(tag,text,cl)=>{const x=document.createElement(tag);if(text!=null)x.textContent=text;if(cl)x.className=cl;return x;};
 const field=(text,input)=>{const l=n('label');l.append(n('span',text),input);return l;};
 const inp=(type,max,placeholder)=>{const x=n('input');x.type=type;if(max)x.maxLength=max;if(placeholder)x.placeholder=placeholder;return x;};
 const button=(text,fn)=>{const b=n('button',text);b.type='button';b.onclick=fn;return b;};
 const list=(el,rows,empty)=>{el.replaceChildren();if(!rows.length){el.append(n('p',empty,'hint'));return;}const ul=n('ul');ul.style.paddingLeft='21px';for(const row of rows)ul.append(n('li',row));el.append(ul);};
 let state=initialMeeting(),active='before',draft='',editing=-1;
 const sessions=new Map();let calendarRows=[];
 const workspace=n('section',null,'card meeting-workspace');workspace.id='meetingWorkspace';
 const banner=n('div',null,'meeting-banner');
 const bannerContent=n('div',null,'meeting-banner-content'),bannerStatus=n('span','Em preparação','meeting-status-pill');
 const bannerTitle=n('h2'),bannerDate=n('p'),bannerMode=n('span');
 bannerContent.append(n('p','REUNIÃO DE EXEMPLO','eyebrow'),bannerTitle,bannerDate);
 const bannerMeta=n('div',null,'meeting-banner-meta');bannerMeta.append(bannerMode,bannerStatus);bannerContent.append(bannerMeta);
 banner.append(bannerContent);
 const explanation=n('p','Uma única tela para preparar, participar e acompanhar. Use somente dados fictícios. Nenhum registro é enviado.','hint');
 const controls=n('div',null,'meeting-tabs');controls.setAttribute('role','group');controls.setAttribute('aria-label','Etapas da reunião');
 const tabNames=[['before','Preparar'],['during','Reunião'],['after','Ata e assinaturas']];
 const tabButtons=new Map(),panels=new Map();
 for(const [id,label] of tabNames){const p=n('div');p.className='meeting-stage';p.id=id==='after'?'minuteTools':id==='during'?'meetingDuring':'meetingBefore';panels.set(id,p);const b=button(label,()=>open(id));b.replaceChildren(n('span',String(tabButtons.size+1),'meeting-step-number'),n('span',label));b.setAttribute('aria-controls',p.id);controls.append(b);tabButtons.set(id,b);}
 const status=n('p',null,'feature-feedback');status.setAttribute('role','status');
 const handle=fn=>()=>{try{fn();}catch(e){status.textContent=e.message||'Não foi possível concluir.';}};
 const before=panels.get('before'),during=panels.get('during'),after=panels.get('after');
 const previous=$('minuteTools');if(previous)previous.remove();
 const agenda=n('div'),suggestions=n('div'),suggestion=inp('text',200,'Ex.: organização dos corredores');
 const agendaInput=inp('text',200,'Assunto para a pauta');
 const organizer=n('div');organizer.append(n('h3','Organizar a pauta'),field('Novo assunto (fictício)',agendaInput),button('Incluir na pauta',handle(()=>{state=addAgendaItem(state,agendaInput.value,role.value);agendaInput.value='';draft='';render();status.textContent='Assunto incluído na pauta simulada.';})));
 const suggestBox=n('div');suggestBox.append(n('h3','Sugerir assunto'),field('Sua sugestão (fictícia)',suggestion),button('Registrar sugestão',handle(()=>{state=addSuggestion(state,suggestion.value,role.value);suggestion.value='';render();status.textContent='Sugestão salva neste exemplo.';})),suggestions);
 before.append(n('h3','Pauta da reunião'),agenda,suggestBox,organizer);
 const originalCard=meetings.closest('.card');
 // Reuse the actual existing demo controls, with their original IDs and listeners.
 if(originalCard){const inner=n('div');inner.className='meeting-original';inner.hidden=true;const h=originalCard.querySelector('h2');if(h)h.remove();while(originalCard.firstChild)inner.append(originalCard.firstChild);before.prepend(inner);originalCard.replaceWith(workspace);}else return;
 const calendar=$('calendarTools');if(calendar){calendar.classList.remove('card');before.append(calendar);}
 const selected=n('select');selected.setAttribute('aria-label','Reunião selecionada');
 const selectionBox=n('div');selectionBox.append(field('Escolha uma reunião do calendário',selected));before.prepend(selectionBox);
 const accessBox=n('div',null,'meeting-join');
 const joinTitle=n('h3','Como participar'),joinText=n('p'),joinNote=n('p',null,'hint');const joinLink=n('a','Entrar pelo Google Meet','meeting-join-link');joinLink.target='_blank';joinLink.rel='noopener noreferrer';joinLink.hidden=true;
 const roomSetup=n('details');roomSetup.append(n('summary','Configurar sala online (teste)'));
 const meetHome=n('a','Criar reunião no Google Meet');meetHome.href='https://meet.google.com/';meetHome.target='_blank';meetHome.rel='noopener noreferrer';
 const meetInput=inp('url',150,'https://meet.google.com/abc-defg-hij');
 const saveRoom=button('Vincular link',handle(()=>{state=setDemoMeetRoom(state,meetInput.value,role.value);meetInput.value='';render();status.textContent='Link vinculado somente a esta reunião nesta sessão. Nenhum dado foi enviado à Central.';}));
 const removeRoom=button('Retirar link',handle(()=>{state=setDemoMeetRoom(state,null,role.value);meetInput.value='';render();status.textContent='Link retirado desta reunião de teste.';}));
 roomSetup.append(n('p','Crie uma sala no Google Meet, copie o link e cole aqui. Use uma sala de teste. O link fica somente nesta sessão, não é enviado a outros dispositivos.','hint'),meetHome,field('Link da sala',meetInput),saveRoom,removeRoom);
 accessBox.append(joinTitle,joinText,joinLink,joinNote,roomSetup);during.prepend(accessBox);
 const preparation=$('meetingPreparation');if(preparation){preparation.classList.remove('card');before.append(preparation);}
 const instructions=n('ol',null,'meeting-guide');
 for(const text of ['Confira os participantes, sem presumir presença pelo acesso ao Meet.','Revise as pendências anteriores.','Discuta os assuntos da pauta.','Combine encaminhamentos, responsáveis e prazos.','Confira os registros ao final.'])instructions.append(n('li',text));
 const guided=n('div');guided.append(n('h3','Roteiro de condução'),instructions);
 const decisions=n('div'),action=inp('text',300,'Ex.: verificar a sinalização'),owner=inp('text',100,'Ex.: setor responsável'),due=inp('date');
 const pendingDecision=()=>editing>=0||!!(action.value.trim()||owner.value.trim()||due.value);
 const cancelEdit=button('Cancelar encaminhamento',()=>{editing=-1;action.value='';owner.value='';due.value='';render();});
 const saveDecision=button('Adicionar encaminhamento',handle(()=>{
  const values={action:action.value,owner:owner.value,due:due.value};
  state=editing<0?addDecision(state,values,role.value,secretary.checked):updateDecision(state,editing,values,role.value,secretary.checked);
  editing=-1;action.value='';owner.value='';due.value='';draft='';render();status.textContent='Encaminhamento salvo na simulação.';
 }));
 const decisionForm=n('div');decisionForm.append(n('h3','Registrar encaminhamento'),field('Ação',action),field('Responsável (função ou setor)',owner),field('Prazo (opcional)',due),saveDecision,cancelEdit);
 during.append(guided,n('h3','Participação'),n('p','Participe da discussão e acompanhe os assuntos. O acesso à sala e a ciência da convocação não comprovam presença.','hint'),decisionForm,n('h3','Encaminhamentos registrados'),decisions);
 const afterDecisions=n('div'),discussion=n('textarea');discussion.maxLength=1200;discussion.rows=4;discussion.placeholder='Ex.: a comissão discutiu a circulação no setor...';
 const pre=n('pre');pre.hidden=true;pre.style.whiteSpace='pre-wrap';
 const exportPdf=body=>{
  const bytes=createDemoMinutePdf(body);
  const u=URL.createObjectURL(new Blob([bytes],{type:'application/pdf'}));
  const a=n('a');a.href=u;a.download='minuta-cipa-'+state.meeting.date+'-'+state.meeting.time.replace(':','')+'-revisao-'+state.revision+'.pdf';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),3000);
 };
 const pdfDraft=button('Baixar PDF da minuta (teste)',handle(()=>{
  if(!draft||!meetingAccess(role.value,secretary.checked).record||state.released||pendingDecision())throw Error('Gere a minuta atual para exportar.');
  exportPdf(draft);
 }));
 pdfDraft.hidden=true;
 const secretaryForm=n('div');const download=button('Baixar minuta de exemplo',()=>{if(!draft||!meetingAccess(role.value,secretary.checked).record)return;const u=URL.createObjectURL(new Blob([draft],{type:'text/plain;charset=utf-8'}));const a=n('a');a.href=u;a.download='minuta-reuniao-cipa-exemplo.txt';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),1000);});download.hidden=true;
 secretaryForm.append(n('h3','Minuta da ata'),field('Resumo das discussões (fictício)',discussion),button('Gerar minuta para conferência',handle(()=>{if(pendingDecision())throw Error('Salve ou descarte o encaminhamento em edição antes de gerar a minuta.');draft=draftMeeting(state,discussion.value,role.value,secretary.checked);render();status.textContent='Rascunho criado; não é ata oficial.';})),pre,pdfDraft,download);
 discussion.oninput=()=>{draft='';pre.hidden=true;download.hidden=true;pdfDraft.hidden=true;releaseButton.disabled=true;renderChecklist(meetingAccess(role.value,secretary.checked));};
 const afterSummary=n('details',null,'meeting-after-summary');afterSummary.append(n('summary','Encaminhamentos da reunião'),afterDecisions);after.append(secretaryForm);

 // Meeting review stays in the original workspace; all participants are fictitious.
 const attendanceBox=n('div');attendanceBox.append(n('h3','Conferir participantes'),n('p','Confira cada participante uma vez, indicando se esteve no local, online ou ausente. Abrir o Meet não registra presença.','hint'));
 const attendanceSummary=n('p',null,'meeting-count');const attendanceRows=n('div',null,'meeting-attendance');attendanceBox.append(attendanceSummary,attendanceRows);during.prepend(attendanceBox);
 const reviewBox=n('div');reviewBox.append(n('h3','Resumo da reunião'));
 // Move the existing discussion field to the live meeting stage.
 const discussionField=discussion.parentElement;reviewBox.append(discussionField);during.append(reviewBox);
 const releaseButton=button('Liberar minuta revisada (teste)',handle(()=>{
  if(pendingDecision())throw Error('Salve ou descarte o encaminhamento em edição antes de liberar.');
  if(!draft)throw Error('Gere e confira a minuta antes de liberar.');
  state=releaseMinute(state,discussion.value,role.value,secretary.checked);draft=state.released.body;open('after');render();status.textContent='Minuta bloqueada para revisão '+state.revision+'. Confirmações são apenas uma simulação.';
 }));
 const releasedBox=n('div',null,'meeting-release'),releasedText=n('pre'),progressText=n('p',null,'meeting-signature-count'),signatureRows=n('div',null,'meeting-signature-list'),historyRows=n('div');
 const signatureProgress=n('progress',null,'meeting-signature-progress');signatureProgress.setAttribute('aria-label','Confirmações de teste dos presentes');
 const signHeader=n('div',null,'meeting-sign-header'),revisionLabel=n('span',null,'meeting-revision');
 signHeader.append(n('h3','Ata da reunião'),revisionLabel);
 const myStatus=n('p',null,'meeting-my-status');const myAction=n('section',null,'meeting-my-action');
 const documentDetails=n('details',null,'meeting-document-details');documentDetails.append(n('summary','Ler a ata completa'),releasedText);
 const tracking=n('details',null,'meeting-tracking');tracking.append(n('summary','Acompanhar participantes'),signatureRows);
 const administrative=n('details',null,'meeting-admin-details');administrative.append(n('summary','Correções e histórico'));
 releasedText.style.whiteSpace='pre-wrap';
 const consent=inp('checkbox');
 const consentLabel=field('Li e conferi esta versão da ata.',consent);consentLabel.className='meeting-consent';
 const correctionReason=inp('text',200,'O que precisa ser corrigido?');
 const correctionButton=button('Solicitar correção',handle(()=>{
  state=requestMinuteCorrection(state,role.value,state.released?.revision,correctionReason.value);correctionReason.value='';consent.checked=false;render();status.textContent='Correção solicitada na demonstração. Aguarde nova revisão.';
 }));
 const correctionForm=n('details',null,'meeting-correction');correctionForm.append(n('summary','Precisa de uma correção?'),field('O que deve ser corrigido?',correctionReason),correctionButton);
 const correctionsList=n('div');
 const signButton=button('Confirmar leitura · teste',handle(()=>{
  if(!consent.checked)throw Error('Leia e confira a minuta antes de confirmar.');
  state=acknowledgeMinute(state,role.value,state.released?.revision);consent.checked=false;render();status.textContent='Confirmação de teste registrada. Não é assinatura digital.';
 }));
 const reason=inp('text',200,'Motivo da correção');
 const reopenButton=button('Reabrir minuta para corrigir',handle(()=>{
  state=reopenMinute(state,reason.value,role.value,secretary.checked);documentDetails.open=false;tracking.open=false;administrative.open=false;correctionForm.open=false;consent.checked=false;correctionReason.value='';reason.value='';draft='';render();status.textContent='Nova revisão aberta. As confirmações anteriores não valem para ela.';
 }));
 const reopenBox=n('div');reopenBox.append(field('Motivo da reabertura',reason),reopenButton);
 const pdfReleased=button('Baixar PDF da revisão liberada (teste)',handle(()=>{if(!state.released||!meetingAccess(role.value,secretary.checked).eligible)throw Error('Minuta indisponível.');exportPdf(state.released.body);}));
 pdfReleased.className='meeting-secondary-button';
 signButton.className='meeting-primary-button';
 const documentActions=n('div',null,'meeting-document-actions');documentActions.append(pdfReleased);
 const myName=n('h4','Sua participação');myAction.append(myName,myStatus,documentDetails,documentActions,consentLabel,signButton,correctionForm);
 const overview=n('section',null,'meeting-sign-overview');overview.append(n('h4','Confirmações dos presentes'),progressText,signatureProgress,tracking);
 administrative.append(correctionsList,reopenBox,n('h4','Histórico de revisões'),historyRows);
 releasedBox.append(signHeader,n('p','Ambiente de teste: confirmações de leitura, não assinaturas digitais.','meeting-demo-note'),myAction,overview,administrative);
 after.append(releaseButton,releasedBox,afterSummary);
 function renderReview(access){
  const edit=!state.released;bannerStatus.textContent=edit?(active==='before'?'Em preparação':'Minuta em elaboração'):(minuteProgress(state).complete?'Conferência concluída':'Aguardando confirmações');attendanceRows.replaceChildren();const c=meetingChecklist(state,discussion.value,draft);attendanceSummary.textContent=c.checked+' de '+c.total+' conferidos · '+c.present+' presentes';
  for(const person of demoRoster){
   const row=n('div',null,'meeting-person');const a=state.attendance.find(x=>x.id===person.id);const info=n('div');info.append(n('strong',demoMemberName(person.id)),n('small',person.label+' · exemplo'),n('p',a?.result==='present'?(a.channel==='remote'?'Presente online (teste)':'Presente no local (teste)'):a?.result==='absent'?'Ausente (teste)':'A conferir','hint'));row.append(info);const actions=n('div',null,'meeting-person-actions');
   if(edit&&(access.organize||access.record)){
    for(const option of [...participationOptions(state.meeting.mode),{value:'absent',label:'Ausente'}]){
     const present=option.value!=='absent';
     const b=button(option.label,handle(()=>{state=reviewAttendance(state,person.id,present?'present':'absent',role.value,secretary.checked,present?option.value:null);draft='';render();}));b.setAttribute('aria-pressed',String(present?a?.result==='present'&&a?.channel===option.value:a?.result==='absent'));actions.append(b);
    }
   }row.append(actions);attendanceRows.append(row);
  }
  reviewBox.hidden=!access.record;discussion.disabled=!edit;
  releaseButton.hidden=!edit||!access.record;releaseButton.disabled=!draft||!c.attendanceReady||pendingDecision();
  releasedBox.hidden=edit||!access.eligible;
  if(!edit){
   releasedText.textContent=state.released.body;
   const p=minuteProgress(state);revisionLabel.textContent='Revisão '+String(state.released.revision).padStart(2,'0');progressText.textContent=p.confirmed+' de '+p.total+' confirmados';signatureProgress.max=Math.max(1,p.total);signatureProgress.value=p.confirmed;
   const corrections=currentCorrections(state);
   signatureRows.replaceChildren();
   for(const person of demoRoster.filter(x=>state.released.signers.includes(x.id))){
    const confirmed=state.acknowledgements.includes(person.id),contested=corrections.some(r=>r.role===person.id);
    const row=n('div',null,'meeting-signature-row'),info=n('div');
    info.append(n('strong',demoMemberName(person.id)),n('small',person.label+' · exemplo'));
    if(confirmed)info.append(n('small',new Date(state.confirmationTimes[person.id]).toLocaleString('pt-BR')));
    const badge=n('span',confirmed?'Confirmado':contested?'Correção':'Pendente','meeting-signature-badge '+(confirmed?'is-confirmed':contested?'is-contested':'is-pending'));
    row.append(info,badge);signatureRows.append(row);
   }
   const canRespond=state.released.signers.includes(role.value)&&!state.acknowledgements.includes(role.value)&&!corrections.some(r=>r.role===role.value);
   signButton.hidden=!canRespond;consentLabel.hidden=!canRespond;correctionForm.hidden=!canRespond;
   myName.textContent=demoMemberName(role.value)+' · sua participação';
   myStatus.textContent=canRespond?'Leia a ata e confirme se o conteúdo está correto.':state.acknowledgements.includes(role.value)?'Sua leitura já foi confirmada nesta revisão.':corrections.some(r=>r.role===role.value)?'Sua solicitação foi registrada. Aguarde a revisão.':'Você não consta entre os presentes desta reunião de exemplo.';
   myStatus.dataset.state=canRespond?'pending':state.acknowledgements.includes(role.value)?'confirmed':'neutral';
   administrative.hidden=!(access.record||access.organize);
   signButton.disabled=!consent.checked;
   correctionsList.hidden=!(access.record||access.organize);
   list(correctionsList,corrections.map(r=>demoRoster.find(p=>p.id===r.role)?.label+': '+r.reason),'Nenhuma correção solicitada nesta revisão.');
   reopenBox.hidden=!(access.record||access.organize);
   list(historyRows,state.history.map(h=>'Revisão '+h.revision+' — '+h.event),'Sem histórico.');
  }
 }

 const checklist=n('section',null,'meeting-next');const checklistTitle=n('h3','Sua próxima ação'),checklistText=n('p'),checklistBar=n('progress');checklistBar.max=3;checklistBar.setAttribute('aria-label','Progresso de preparação da ata');
 const nextButton=button('Continuar',()=>{
  const access=meetingAccess(role.value,secretary.checked),c=meetingChecklist(state,discussion.value,draft);
  if(pendingDecision()&&!state.released&&(access.organize||access.record)){open('during');action.focus();return;}
  if(c.next==='attendance'){open('during');attendanceBox.scrollIntoView({block:'start'});}
  else if(c.next==='summary'){open('during');discussion.focus();}
  else {open('after');(c.next==='review'?secretaryForm:c.next==='release'?releaseButton:releasedBox).scrollIntoView({block:'start'});}
 });
 checklist.append(checklistTitle,checklistText,checklistBar,nextButton);
 function renderChecklist(access){
  const c=meetingChecklist(state,discussion.value,draft);
  checklist.hidden=!access.eligible;
  checklistBar.value=Number(c.attendanceReady)+Number(c.summary)+Number(c.released);
  let label='',detail='';
  if(pendingDecision()&&!state.released&&(access.organize||access.record)){checklistText.textContent='Salve ou descarte o encaminhamento que está em edição.';nextButton.textContent='Conferir encaminhamento';nextButton.hidden=false;return;}
  if(c.next==='attendance'){label='Conferir participantes';detail=(access.organize||access.record)?(c.checked+' de '+c.total+' conferidos. Marque os presentes e ausentes.'): 'A coordenação ou o secretário confere a presença.';}
  if(c.next==='summary'){label='Preencher resumo';detail=access.record?'Registre o que foi discutido e os encaminhamentos.':'Aguarde o registro do secretário.';}
  if(c.next==='review'){label='Revisar minuta';detail=access.record?'Gere e confira a minuta antes de liberar.':'O secretário prepara a minuta.';}
  if(c.next==='release'){label='Liberar minuta';detail='Confira o documento antes de iniciar as confirmações.';}
  if(c.next==='confirm'){label='Ver minuta liberada';detail=c.progress.confirmed+' de '+c.progress.total+' confirmações de teste. Não são assinaturas digitais.';}
  if(c.next==='complete'){label='Consultar minuta';detail='Todas as confirmações de teste foram registradas. O arquivamento oficial ainda não está disponível.';}
  checklistText.textContent=detail;nextButton.textContent=label;
  nextButton.hidden=(c.next==='attendance'&&!(access.organize||access.record))||(['summary','review','release'].includes(c.next)&&!access.record);
 }
 function renderDecisionRows(access){
  decisions.replaceChildren();
  if(!state.decisions.length){decisions.append(n('p','Nenhum encaminhamento registrado.','hint'));return;}
  state.decisions.forEach((d,i)=>{
   const card=n('div',null,'meeting-decision');card.append(n('strong',d.action),n('p',d.owner+' · Prazo: '+d.due,'hint'));
   if(!state.released&&(access.organize||access.record)){
    const actions=n('div',null,'meeting-person-actions');
    actions.append(button('Editar',()=>{editing=i;action.value=d.action;owner.value=d.owner;due.value=d.due==='A definir'?'':d.due;render();action.focus();}),button('Remover',handle(()=>{
     if(!confirm('Remover este encaminhamento da minuta de teste?'))return;
     state=removeDecision(state,i,role.value,secretary.checked);editing=-1;action.value='';owner.value='';due.value='';draft='';render();
    })));card.append(actions);
   }decisions.append(card);
  });
 }
 const tasksLink=n('a','Acompanhar as tarefas →','meeting-task-link');tasksLink.href='#tasks';after.append(tasksLink);
 workspace.append(banner,explanation,controls,checklist,status,...panels.values());
 function open(tab){active=panels.has(tab)?tab:'before';bannerStatus.textContent=state.released?(minuteProgress(state).complete?'Conferência concluída':'Aguardando confirmações'):(active==='before'?'Em preparação':'Minuta em elaboração');for(const [id,p] of panels){p.hidden=id!==active;tabButtons.get(id).setAttribute('aria-pressed',String(id===active));}}
 function render(){
  bannerTitle.textContent=state.meeting.title;bannerDate.textContent=state.meeting.date.split('-').reverse().join('/')+' · '+state.meeting.time+' · Brasília';bannerMode.textContent=state.meeting.mode+' · simulação';
  joinText.textContent=state.meeting.mode==='Presencial'?'Compareça ao local: '+(state.meeting.place||'a definir.'):state.meeting.mode==='Online'?'A participação será pelo Google Meet.':'Compareça ao local: '+(state.meeting.place||'a definir')+' ou participe pelo Google Meet.';
  const remote=state.meeting.mode!=='Presencial',eligible=meetingAccess(role.value,secretary.checked).eligible;
  joinLink.hidden=!remote||!eligible||!state.meetUrl;
  if(!joinLink.hidden)joinLink.href=state.meetUrl;else joinLink.removeAttribute('href');
  roomSetup.hidden=!remote||!meetingAccess(role.value,false).organize||!!state.released;
  removeRoom.hidden=!state.meetUrl;
  joinNote.textContent=!remote?'A coordenação confere a presença no local.':(state.meetUrl?'Sala de teste vinculada.':'Sala online ainda não vinculada.')+' Abrir o Meet não registra presença; a coordenação precisa conferi-la.';
  selected.value=state.key;
  const access=meetingAccess(role.value,secretary.checked);organizer.hidden=!access.organize||!!state.released;decisionForm.hidden=!!state.released||!(access.organize||access.record);secretaryForm.hidden=!access.record||!!state.released;suggestBox.hidden=!access.eligible;
  guided.hidden=mode.value!=='guided';
  list(agenda,state.agenda,'Nenhum assunto na pauta.');list(suggestions,state.suggestions,'Nenhuma sugestão registrada.');
  const rows=state.decisions.map(d=>d.action+' · '+d.owner+' · '+d.due+' · '+d.status);renderDecisionRows(access);saveDecision.textContent=editing<0?'Adicionar encaminhamento':'Salvar correção';cancelEdit.hidden=!pendingDecision();list(afterDecisions,rows,'Nenhum encaminhamento registrado.');
  pre.textContent=access.record?draft:'';pre.hidden=!draft||!access.record;download.hidden=pre.hidden;pdfDraft.hidden=pre.hidden||!!state.released;pdfDraft.disabled=pendingDecision();
  renderReview(access);
  renderChecklist(access);
  document.dispatchEvent(new CustomEvent('cipa-minute-summary',{detail:{attendance:portal.hidden?null:state.attendance.find(x=>x.id===role.value)?.result||null,minute:portal.hidden||!state.released?null:{pending:state.released.signers.includes(role.value)&&!state.acknowledgements.includes(role.value)&&!currentCorrections(state).some(r=>r.role===role.value),confirmed:state.acknowledgements.includes(role.value)}}}));
  open(active);
 }
 consent.addEventListener('change',()=>{signButton.disabled=!consent.checked;});
 for(const input of [action,owner,due])input.addEventListener('input',()=>{cancelEdit.hidden=!pendingDecision();pdfDraft.disabled=pendingDecision();releaseButton.disabled=!draft||!meetingChecklist(state,discussion.value,draft).attendanceReady||pendingDecision();renderChecklist(meetingAccess(role.value,secretary.checked));});
 for(const control of [role,secretary])control.addEventListener('change',()=>{documentDetails.open=false;correctionForm.open=false;consent.checked=false;correctionReason.value='';draft='';editing=-1;action.value='';owner.value='';due.value='';render();});
 function switchMeeting(row){
  const key=meetingKey(row);if(key===state.key){open('during');return;}
  if(pendingDecision()){status.textContent='Salve ou descarte o encaminhamento em edição antes de trocar de reunião.';selected.value=state.key;return;}
  sessions.set(state.key,{state,discussion:discussion.value,draft});
  const saved=sessions.get(key);state=saved?.state||initialMeeting(row);discussion.value=saved?.discussion||'';draft=saved?.draft||'';
  for(const x of [suggestion,agendaInput,action,owner,due,reason,correctionReason])x.value='';
  editing=-1;meetInput.value='';roomSetup.open=false;consent.checked=false;documentDetails.open=false;correctionForm.open=false;tracking.open=false;administrative.open=false;
  status.textContent='Reunião selecionada: '+state.meeting.date.split('-').reverse().join('/');open('during');render();
 }
 function syncCalendar(rows){
  calendarRows=rows;selected.replaceChildren();
  const combined=rows.some(r=>meetingKey(r)===state.key)?rows:[state.meeting,...rows];
  for(const r of combined){const o=n('option',r.date.split('-').reverse().join('/')+' · '+r.time+' · '+r.mode);o.value=meetingKey(r);selected.append(o);}
  selected.value=state.key;
 }
 selected.onchange=()=>{const row=calendarRows.find(r=>meetingKey(r)===selected.value);if(row)switchMeeting(row);};
 document.addEventListener('cipa-calendar-rows',e=>{if(Array.isArray(e.detail?.rows))syncCalendar(e.detail.rows);});
 document.addEventListener('cipa-open-meeting',e=>{const row=e.detail?.meeting;if(row&&calendarRows.some(r=>meetingKey(r)===meetingKey(row)))switchMeeting(row);});
 syncCalendar([state.meeting]);
 mode.addEventListener('change',render);
 document.addEventListener('cipa-route',e=>{const target=e.detail;if(['meetings','meetingWorkspace','calendarTools','meetingPreparation','meetingBefore'].includes(target))open('before');else if(target==='meetingDuring')open('during');else if(target==='minuteTools')open('after');});
 new MutationObserver(()=>{if(portal.hidden){meetInput.value='';roomSetup.open=false;sessions.clear();state=initialMeeting();syncCalendar(calendarRows);documentDetails.open=false;tracking.open=false;administrative.open=false;correctionForm.open=false;consent.checked=false;correctionReason.value='';draft='';editing=-1;active='before';for(const x of [suggestion,agendaInput,action,owner,due,discussion,reason])x.value='';status.textContent='';render();}}).observe(portal,{attributes:true,attributeFilter:['hidden']});
 const style=n('link');style.rel='stylesheet';style.href='/meeting-workspace.css';document.head.append(style);render();
}
