const $=id=>document.getElementById(id);
let token='',generation=0,busy=false;
const pending=new Map();
const text=(v)=>typeof v==='string'?v:'';
const status=(s)=>{$('status').textContent=s;};
function reset(){
  generation++;token='';pending.clear();
  $('portal').hidden=true;$('login').hidden=false;
  $('codeForm').hidden=true;$('code').value='';$('email').value='';
  $('place').value='';$('detail').value='';
  for(const id of ['name','scope','meetings','tasks','history','info'])$(id).textContent='';
}
const messages={SESSION_INVALID:'Sessão expirada. Entre novamente.',FEATURE_DISABLED:'Portal ainda não conectado à Central de homologação.',
  ACCESS_DENIED:'Acesso não autorizado.',CENTRAL_UNAVAILABLE:'Central indisponível. Tente novamente.',
  INVALID_INPUT:'Confira as informações.',MEET_NOT_PUBLISHED:'A sala ainda não foi publicada.'};
async function call(action,fields={}){
  const response=await fetch('/api/member',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({action,...fields})});
  const data=await response.json();
  if(data.ok!==true){
    if(data.code==='SESSION_INVALID')reset();
    throw Error(messages[data.code]??'Operação não concluída. Confira os dados ou tente novamente.');
  }
  return data;
}
async function run(fn){
  if(busy)return;busy=true;
  document.querySelectorAll('button').forEach(x=>x.disabled=true);
  try{status('');await fn();}catch(e){status(e.message||'Não foi possível concluir.');}
  finally{busy=false;document.querySelectorAll('button').forEach(x=>x.disabled=false);}
}
function el(tag,value){const n=document.createElement(tag);n.textContent=value;return n;}
function button(label,action){const b=el('button',label);b.type='button';b.onclick=()=>run(action);return b;}
function list(id,items,render){
  const root=$(id);root.replaceChildren();
  if(!items.length){root.append(el('p','Nenhum registro disponível.'));return;}
  for(const item of items){const card=el('div','');card.className='entry';render(card,item);root.append(card);}
}
function base(card,item){
  card.append(el('strong',text(item.title)||'Registro'));
  if(item.status)card.append(el('p',text(item.status)));
  if(item.date)card.append(el('p','Data: '+text(item.date)));
  if(item.description)card.append(el('p',text(item.description)));
}
function safeRows(rows,p,privateRows=true){
  return (Array.isArray(rows)?rows:[]).filter(r=>r&&typeof r.id==='string'&&r.companyId===p.companyId&&
    r.mandateId===p.mandateId&&(privateRows?r.assignedMemberId===p.memberId:r.visibleToAllMembers===true)).slice(0,100);
}
async function event(kind,target,detail,location=''){
  const key=JSON.stringify([kind,target,detail,location]);
  if(!pending.has(key))pending.set(key,crypto.randomUUID());
  await call('cipa_member_event',{sessionToken:token,kind,targetId:target,detail,location,requestId:pending.get(key)});
  pending.delete(key);
}
async function refresh(){
  const g=generation,d=await call('cipa_member_dashboard',{sessionToken:token}),p=d.profile;
  if(g!==generation)return;
  if(!p||!['userId','companyId','mandateId','memberId'].every(k=>typeof p[k]==='string'&&p[k])){reset();throw Error('Vínculo não confirmado.');}
  $('name').textContent=text(p.fullName)+' — '+text(p.cipaRole);
  $('scope').textContent=text(d.companyName)+' • '+text(d.mandateTitle);
  list('meetings',safeRows(d.meetings,p),(card,item)=>{
    base(card,item);
    if(item.status==='Agendada'){
      if(item.onlineAvailable===true)card.append(button('Entrar na reunião online',async()=>{
        const out=await call('cipa_member_meet_join',{sessionToken:token,meetingId:item.id});
        if(g!==generation)return;
        if(typeof out.meetUrl!=='string'||!/^https:\/\/meet\.google\.com\/[a-z]{3}-[a-z]{4}-[a-z]{3}$/.test(out.meetUrl))throw Error('Link inválido.');
        // A second explicit click opens a real external link, avoiding popup blocking.
        const a=el('a','Abrir Google Meet');a.href=out.meetUrl;a.target='_blank';a.rel='noopener noreferrer';a.className='meetLink';
        card.querySelector('.meetLink')?.remove();card.append(a);
      }));
      card.append(button('Confirmar ciência',async()=>{await event('acknowledge',item.id,'Ciência da convocação registrada; não é presença.');status('Ciência registrada.');}));
    }
  });
  list('tasks',safeRows(d.actions,p),base);
  list('history',safeRows(d.observations,p),(card,item)=>{
    base(card,item);
    if(item.feedback)card.append(el('p','Orientação: '+text(item.feedback)));
    if(item.reviewId&&item.feedbackRead!==true)card.append(button('Li a orientação',async()=>{
      const key='feedback:'+item.id+':'+item.reviewId;
      if(!pending.has(key))pending.set(key,crypto.randomUUID());
      await call('cipa_member_ack_feedback',{sessionToken:token,observationId:item.id,reviewId:item.reviewId,requestId:pending.get(key)});
      pending.delete(key);await refresh();status('Leitura registrada.');
    }));
  });
  list('info',[...safeRows(d.notices,p,false),...safeRows(d.trainings,p),...safeRows(d.documents,p,false)],base);
  $('login').hidden=true;$('portal').hidden=false;
}
$('emailForm').onsubmit=e=>{e.preventDefault();run(async()=>{await call('cipa_member_begin',{email:$('email').value.trim()});$('codeForm').hidden=false;status('Se o e-mail estiver autorizado, você receberá um código.');});};
$('codeForm').onsubmit=e=>{e.preventDefault();run(async()=>{
  const d=await call('cipa_member_verify',{email:$('email').value.trim(),code:$('code').value.trim()});
  if(typeof d.sessionToken!=='string'||d.sessionToken.length<64)throw Error('Sessão não confirmada.');
  token=d.sessionToken;generation++;$('code').value='';await refresh();
});};
$('refresh').onclick=()=>run(refresh);
$('logout').onclick=()=>run(async()=>{const previous=token;reset();try{await call('cipa_member_logout',{sessionToken:previous});}catch{}status('Sessão local encerrada.');});
$('observation').onsubmit=e=>{e.preventDefault();run(async()=>{
  await event('observation','',$('detail').value.trim(),$('place').value.trim());
  $('place').value='';$('detail').value='';status('Relato recebido pela Central.');
  try{await refresh();}catch{status('Relato enviado. Atualize o histórico quando a conexão voltar.');}
});};
fetch('/api/status').then(r=>r.json()).then(d=>{
  if(!d.configured){status('Ambiente de homologação: conexão com a Central ainda não configurada.');$('emailForm').querySelector('button').disabled=true;}
}).catch(()=>status('Não foi possível consultar a disponibilidade.'));
