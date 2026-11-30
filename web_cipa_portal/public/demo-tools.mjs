import {THEMES,validateReport,createRecord,attachCorrection,filterRecords,minuteDraft,demoCalendar} from './demo-field-logic.mjs';
const $=id=>document.getElementById(id);
const el=(tag,text,cl)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;if(cl)n.className=cl;return n;};
const btn=(label,fn)=>{const b=el('button',label);b.type='button';b.addEventListener('click',fn);return b;};
const field=(label,input)=>{const l=el('label');l.append(el('span',label),input);return l;};
const input=(type,max)=>{const x=el('input');x.type=type;x.maxLength=max;return x;};
const area=max=>{const t=el('textarea');t.maxLength=max;t.rows=3;return t;};
const message=(node,fn)=>async()=>{try{await fn();}catch(e){node.textContent=e instanceof Error?e.message:'Não foi possível concluir.';}};
function download(text,type,name){
  const u=URL.createObjectURL(new Blob([text],{type}));const a=el('a');a.href=u;a.download=name;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),1000);
}
async function encodePhoto(file){
  if(!file||!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>8*1024*1024)throw Error('Use JPG, PNG ou WebP de até 8 MB.');
  const data=await new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(reader.result);reader.onerror=()=>reject(Error('Não foi possível ler a foto.'));reader.readAsDataURL(file);});
  const img=await new Promise((resolve,reject)=>{const i=new Image();i.onload=()=>resolve(i);i.onerror=()=>reject(Error('Imagem inválida.'));i.src=data;});
  if(!img.naturalWidth||!img.naturalHeight||img.naturalWidth*img.naturalHeight>40000000)throw Error('Imagem muito grande. Use uma foto menor.');
  const scale=Math.min(1,1200/Math.max(img.naturalWidth,img.naturalHeight)),canvas=el('canvas');
  canvas.width=Math.max(1,Math.round(img.naturalWidth*scale));canvas.height=Math.max(1,Math.round(img.naturalHeight*scale));
  const ctx=canvas.getContext('2d');if(!ctx)throw Error('Seu navegador não permite preparar a foto.');
  ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(img,0,0,canvas.width,canvas.height);
  return canvas.toDataURL('image/jpeg',.78);
}
function picture(data,alt){
  const img=el('img');img.alt=alt;img.loading='lazy';img.src=data;return img;
}
export function mountDemoTools(){
  // No personal records: all new functions are isolated to the demonstration.
  if(!/^\/demo(?:\/|$)/.test(location.pathname)||!$('portal')||$('photoTools'))return;
  const style=el('link');style.rel='stylesheet';style.href='/demo-tools.css';document.head.append(style);
  let records=[],photo='',draft=null,session=0,photoVersion=0;
  const portal=$('portal'),home=$('home'),inspection=$('inspection'),history=$('history'),meetings=$('meetings'),info=$('info');
  if(!home||!inspection||!history||!meetings||!info)return;
  const card=(id,title,subtitle)=>{const section=el('section',null,'card demo-feature');section.id=id;section.append(el('div','EXPERIMENTAL · SOMENTE DEMONSTRAÇÃO','eyebrow'),el('h2',title),el('p',subtitle,'hint'));return section;};
  const report=card('photoTools','Registro rápido com foto','Use apenas uma foto de objeto ou ambiente fictício, sem pessoas, nomes ou informações da empresa. Nenhum arquivo é enviado.');
  const place=input('text',120),detail=area(1200),camera=input('file',0),gallery=input('file',0);
  for(const f of [camera,gallery]){f.accept='image/jpeg,image/png,image/webp';f.hidden=true;}
  camera.setAttribute('capture','environment');
  const preview=el('div',null,'photo-preview'),result=el('p',null,'feature-feedback');result.setAttribute('role','status');
  function showPhoto(){preview.replaceChildren();if(photo)preview.append(picture(photo,'Foto de exemplo selecionada'),btn('Remover foto',()=>{photoVersion++;photo='';showPhoto();}));else preview.append(el('p','Nenhuma foto selecionada.','hint'));}
  for(const f of [camera,gallery])f.addEventListener('change',message(result,async()=>{
    const file=f.files?.[0];f.value='';if(!file)return;
    const v=++photoVersion,epoch=session;result.textContent='Preparando imagem…';
    const next=await encodePhoto(file);if(v!==photoVersion||epoch!==session||portal.hidden)return;
    photo=next;showPhoto();result.textContent='Foto pronta, somente neste dispositivo.';
  }));
  const chooser=el('div',null,'feature-actions');chooser.append(btn('Tirar foto',()=>camera.click()),btn('Escolher imagem',()=>gallery.click()));
  const controls=el('div',null,'feature-actions');
  const save=btn('Registrar exemplo',message(result,async()=>{
    if(portal.hidden)throw Error('Entre na demonstração.');
    if(records.length>=12)throw Error('Limite de 12 registros de exemplo nesta sessão.');
    const data=validateReport(place.value,detail.value,photo);
    records.unshift(createRecord(data,crypto.randomUUID(),new Date().toISOString()));
    clearForm();draft=null;restore.disabled=true;renderMural();result.textContent='Registro salvo no mural de demonstração. Nada foi enviado.';
  }));
  const saveDraft=btn('Guardar rascunho',()=>{draft={place:place.value,detail:detail.value,photo};restore.disabled=false;result.textContent='Rascunho guardado nesta sessão. Não permanece após fechar ou sair.';});saveDraft.className='secondary';
  const restore=btn('Recuperar rascunho',()=>{if(!draft)return;photoVersion++;place.value=draft.place;detail.value=draft.detail;photo=draft.photo;showPhoto();result.textContent='Rascunho recuperado.';});restore.className='secondary';restore.disabled=true;
  const clear=btn('Limpar campos',()=>{clearForm();result.textContent='Campos limpos.';});clear.className='secondary';
  function clearForm(){photoVersion++;place.value='';detail.value='';photo='';camera.value='';gallery.value='';showPhoto();}
  controls.append(save,saveDraft,restore,clear);report.append(field('Local observado',place),field('Descreva a situação',detail),camera,gallery,chooser,preview,controls,result);showPhoto();
  inspection.before(report);
  const mural=card('photoMural','Mural de fotos e Antes e Depois','Acompanhe os registros que você criou nesta sessão. A foto de correção é somente uma simulação; não comprova regularização.');
  const search=input('search',120);search.placeholder='Buscar setor ou descrição';search.setAttribute('aria-label','Buscar no mural');
  const filter=el('select');filter.setAttribute('aria-label','Filtrar situação');for(const [v,l] of [['all','Todos os registros'],['before','Sem foto de correção'],['after','Com foto de correção']]){const o=el('option',l);o.value=v;filter.append(o);}
  const entries=el('div'),muralStatus=el('p',null,'feature-feedback');muralStatus.setAttribute('role','status');
  mural.append(search,filter,entries,muralStatus);history.closest('.card').after(mural);
  search.oninput=renderMural;filter.onchange=renderMural;
  function renderMural(){
    entries.replaceChildren();
    const rows=filterRecords(records,search.value,filter.value);
    if(!rows.length)entries.append(el('p','Nenhum registro de foto neste filtro.','hint'));
    for(const r of rows){
      const article=el('article',null,'photo-item');article.append(el('h3',r.place),el('p',r.detail),el('p',r.status,'record-status'));
      const pair=el('div',null,'photo-pair'),before=el('figure');before.append(picture(r.photo,'Antes: registro de exemplo'),el('figcaption','ANTES'));pair.append(before);
      if(r.after){const after=el('figure');after.append(picture(r.after,'Depois: correção simulada'),el('figcaption','DEPOIS · SIMULAÇÃO'));pair.append(after);}
      const track=el('ol',null,'photo-timeline');track.append(el('li','Registro do integrante'),el('li',r.after?'Correção simulada informada':'Aguardando foto de correção'),el('li','Conferência do TST — não realizada'));
      const attach=input('file',0);attach.accept='image/jpeg,image/png,image/webp';attach.hidden=true;
      attach.addEventListener('change',message(muralStatus,async()=>{
        const f=attach.files?.[0];attach.value='';if(!f)return;
        const epoch=session,encoded=await encodePhoto(f);if(epoch!==session||portal.hidden)return;
        const index=records.findIndex(x=>x.id===r.id);if(index<0)return;
        records[index]=attachCorrection(records[index],encoded);renderMural();muralStatus.textContent='Foto de correção simulada adicionada. Nenhuma validação técnica foi realizada.';
      }));
      const remove=btn('Excluir exemplo',()=>{records=records.filter(x=>x.id!==r.id);renderMural();muralStatus.textContent='Registro de exemplo removido.';});remove.className='secondary';
      const actions=el('div',null,'feature-actions');actions.append(btn(r.after?'Trocar foto de correção':'Adicionar foto de correção',()=>attach.click()),remove);
      article.append(pair,track,attach,actions);entries.append(article);
    }
    document.dispatchEvent(new Event('cipa-demo-records'));
  }
  renderMural();
  const calendar=card('calendarTools','Lembrete no calendário','Exemplo de reunião em 10/12/2026 às 9h, horário de Brasília. O arquivo inclui lembrete de 15 minutos; importe somente se quiser testar.');
  calendar.append(btn('Baixar evento fictício (.ics)',()=>download(demoCalendar(),'text/calendar;charset=utf-8','reuniao-cipa-exemplo.ics')));meetings.closest('.card').after(calendar);
  const learning=card('knowledge','Orientações rápidas','Selecione um tema para consultar orientações educativas. Não é análise por IA, laudo ou substituição da orientação do TST.');
  const theme=el('select');theme.setAttribute('aria-label','Tema educativo');for(const k of Object.keys(THEMES)){const o=el('option',k);o.value=k;theme.append(o);}
  const tips=el('ul',null,'learning-tips');
  const renderTips=()=>tips.replaceChildren(...THEMES[theme.value].map(t=>el('li',t)));
  theme.onchange=renderTips;renderTips();learning.append(theme,tips);info.closest('.card').after(learning);
  const minute=card('minuteTools','Assistente de minuta','Monte um rascunho de exemplo com tema, discussão e encaminhamentos. Não registra presença, não assina e não gera ata oficial.');
  const discussion=area(1200),actions=area(1200),output=el('pre'),minuteStatus=el('p',null,'feature-feedback');output.hidden=true;minuteStatus.setAttribute('role','status');
  const exportMinute=btn('Baixar rascunho (.txt)',()=>{if(output.hidden||!output.textContent)return;download(output.textContent,'text/plain;charset=utf-8','minuta-cipa-exemplo.txt');});exportMinute.hidden=true;
  const invalidate=()=>{output.hidden=true;output.textContent='';exportMinute.hidden=true;};
  discussion.oninput=invalidate;actions.oninput=invalidate;theme.addEventListener('change',invalidate);
  minute.append(field('Discussão',discussion),field('Encaminhamentos',actions),btn('Gerar rascunho',message(minuteStatus,async()=>{
    output.textContent=minuteDraft(theme.value,discussion.value,actions.value);output.hidden=false;exportMinute.hidden=false;minuteStatus.textContent='Rascunho criado. Deve ser revisado pela comissão.';
  })),output,exportMinute,minuteStatus);
  learning.after(minute);
  const extras=el('section',null,'card demo-extras');extras.append(el('div','MAIS RECURSOS','eyebrow'),el('h2','Experimente as novas ferramentas'));
  const grid=el('div',null,'extra-grid');
  for(const [id,title,sub] of [['photoTools','Registro com foto','Câmera ou galeria'],['photoMural','Mural e Antes/Depois','Veja a evolução do exemplo'],['calendarTools','Lembrete de reunião','Exportar para calendário'],['knowledge','Aprender sobre CIPA','Orientações por tema'],['minuteTools','Minuta da reunião','Crie um rascunho']]){
    const a=el('a',null,'extra-link');a.href='#'+id;a.append(el('strong',title),el('small',sub),el('span','›','extra-arrow'));grid.append(a);
  }extras.append(grid);home.append(extras);
  new MutationObserver(()=>{if(portal.hidden){session++;records=[];draft=null;restore.disabled=true;clearForm();search.value='';filter.value='all';renderMural();result.textContent='';muralStatus.textContent='';discussion.value='';actions.value='';theme.selectedIndex=0;renderTips();invalidate();minuteStatus.textContent='';}}).observe(portal,{attributes:true,attributeFilter:['hidden']});
}
