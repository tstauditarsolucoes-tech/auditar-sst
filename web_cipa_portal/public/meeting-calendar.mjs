import {exampleCalendar,reviewCalendar,upcomingMeetings,reminderLabel,calendarEvent,calendarDay,normalizeMeeting,meetingKey} from './meeting-calendar-logic.mjs';
export function mountMeetingCalendar(){
 if(!/^\/demo(?:\/|$)/.test(location.pathname)||document.getElementById('cipaCalendar'))return;
 const $=id=>document.getElementById(id),portal=$('portal'),home=$('home'),target=$('calendarTools');
 if(!portal||!target||!home)return;
 const n=(tag,text,cl)=>{const el=document.createElement(tag);if(text!=null)el.textContent=text;if(cl)el.className=cl;return el;};
 const button=(label,fn)=>{const b=n('button',label);b.type='button';b.onclick=fn;return b;};
 const field=(label,input)=>{const l=n('label',label);l.append(input);return l;};
 const input=(type)=>{const el=n('input');el.type=type;return el;};
 let published=exampleCalendar.map(r=>({...r})),draft=[],attachment=null;
 const card=n('section',null,'cipa-calendar');card.id='cipaCalendar';
 const note=n('p','Escolha uma reunião do calendário para abrir a pauta, conferir presenças e preparar a ata. A publicação oficial deverá ser feita pelo Auditar SST.','hint');
 const next=n('div',null,'cipa-calendar-next'),list=n('div',null,'cipa-calendar-list');
 const heading=n('h3','Calendário da CIPA');
 const details=n('details');details.append(n('summary','Ver todas as reuniões'),list);
 const test=n('details');test.append(n('summary','Simular importação pelo TST'));
 const status=n('p',null,'hint');status.setAttribute('role','status');
 const upload=input('file');upload.accept='image/jpeg,image/png,image/webp,application/pdf';
 const preview=n('div');const date=input('date'),time=input('time');time.value='09:00';
 const title=input('text');title.value='Reunião ordinária';title.maxLength=120;
 const mode=n('select');for(const x of ['Presencial','Online','Híbrida']){const o=n('option',x);o.value=x;mode.append(o);}
 const place=input('text');place.maxLength=160;place.placeholder='Ex.: sala de reuniões';
 const placeField=field('Local da reunião (presencial ou híbrida)',place);placeField.hidden=mode.value==='Online';mode.onchange=()=>{placeField.hidden=mode.value==='Online';};
 const draftList=n('div');
 function clearAttachment(){if(attachment){URL.revokeObjectURL(attachment.url);attachment=null;}preview.replaceChildren();upload.value='';}
 upload.onchange=()=>{
  const f=upload.files?.[0];clearAttachment();
  if(!f)return;
  if(!['image/jpeg','image/png','image/webp','application/pdf'].includes(f.type)||f.size>10*1024*1024){status.textContent='Selecione foto ou PDF de até 10 MB.';return;}
  attachment={url:URL.createObjectURL(f),name:f.name};
  preview.append(n('p','Arquivo selecionado: '+f.name));
  if(f.type.startsWith('image/')){const img=n('img');img.alt='Calendário físico selecionado';const chosen=attachment;const reader=new FileReader();reader.onload=()=>{if(attachment===chosen&&typeof reader.result==='string')img.src=reader.result;};reader.readAsDataURL(f);preview.append(img);}
  else {const a=n('a','Consultar PDF original');a.href=attachment.url;a.target='_blank';a.rel='noopener noreferrer';preview.append(a);}
  status.textContent='Confira o documento e digite as datas abaixo. Não há reconhecimento automático nesta demonstração.';
 };
 const form=n('div',null,'cipa-calendar-fields');
 form.append(field('Data',date),field('Horário',time),field('Reunião',title),field('Modalidade',mode),placeField);
 function drawDraft(){
  draftList.replaceChildren(n('p',draft.length+' reunião(ões) para conferência'));
  for(const [i,r] of draft.entries()){
   const row=n('div',null,'cipa-calendar-row');row.append(n('span',r.date.split('-').reverse().join('/')+' · '+r.time+' · '+r.title),button('Remover',()=>{draft=draft.filter((_,j)=>i!==j);drawDraft();}));draftList.append(row);
  }
 }
 const add=button('Adicionar data',()=>{try{draft=reviewCalendar([...draft,normalizeMeeting({title:title.value,date:date.value,time:time.value,mode:mode.value,place:place.value})]);drawDraft();status.textContent='Data adicionada à conferência.';}catch(e){status.textContent=e.message;}});
 const publish=button('Publicar calendário de teste',()=>{try{published=reviewCalendar(draft);draft=[];drawDraft();clearAttachment();status.textContent='Calendário atualizado apenas nesta sessão de demonstração.';render();}catch(e){status.textContent=e.message;}});
 test.append(n('p','Simulação de uma função futura do Auditar SST. Use somente dados fictícios. Nada é enviado ou salvo no servidor.','hint'),field('Foto ou PDF do calendário (opcional)',upload),preview,form,add,draftList,publish,status);
 function download(r){const url=URL.createObjectURL(new Blob([calendarEvent(r)],{type:'text/calendar;charset=utf-8'}));const a=n('a');a.href=url;a.download='cipa-'+r.date+'.ics';document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1500);}
 const homeNotice=n('section',null,'cipa-calendar-alert');homeNotice.hidden=true;homeNotice.append(n('strong','Próxima reunião'),n('p'));const link=n('a','Consultar calendário');link.href='#calendarTools';homeNotice.append(link);// The unified personal dashboard displays the calendar notice.
 function selectMeeting(row){document.dispatchEvent(new CustomEvent('cipa-open-meeting',{detail:{meeting:row}}));}
 function render(){
  document.dispatchEvent(new CustomEvent('cipa-calendar-rows',{detail:{rows:published.map(x=>({...x}))}}));
  const upcoming=upcomingMeetings(published),r=upcoming[0];document.dispatchEvent(new CustomEvent('cipa-calendar-summary',{detail:{meeting:portal.hidden?null:r||null}}));next.replaceChildren();
  if(r){const label=reminderLabel(r.days);next.append(n('strong',label||'Próxima reunião'),n('p',r.title+' · '+r.date.split('-').reverse().join('/')+' às '+r.time),n('small',r.mode+' · '+r.days+' dia(s)'),button('Abrir reunião',()=>selectMeeting(r)),button('Adicionar lembretes ao calendário (.ics)',()=>download(r)));homeNotice.querySelector('strong').textContent=label||'Próxima reunião';homeNotice.querySelector('p').textContent=r.title+' · '+r.date.split('-').reverse().join('/')+' às '+r.time;homeNotice.hidden=portal.hidden;}
  else{next.append(n('p','Nenhuma reunião futura neste calendário de exemplo.'));homeNotice.hidden=true;}
  list.replaceChildren();
  for(const row of published){const item=n('div',null,'cipa-calendar-row');const info=n('div');info.append(n('strong',row.date.split('-').reverse().join('/')+' · '+row.time),n('p',row.title+' · '+row.mode));item.append(info,button('Abrir reunião',()=>selectMeeting(row)),button('Lembretes',()=>download(row)));list.append(item);}
 }
 card.append(heading,note,next,details,test);
 target.replaceChildren(card);
 const style=n('link');style.rel='stylesheet';style.href='/meeting-calendar.css';document.head.append(style);
 new MutationObserver(()=>{if(portal.hidden){published=exampleCalendar.map(r=>({...r}));draft=[];drawDraft();clearAttachment();status.textContent='';}render();}).observe(portal,{attributes:true,attributeFilter:['hidden']});
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)render();});
 setInterval(()=>{if(!document.hidden&&!portal.hidden)render();},60000);
 drawDraft();render();
}
