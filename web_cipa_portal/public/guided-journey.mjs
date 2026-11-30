import {mountMonthlyGuide} from './monthly-guide.mjs';
import {journeyFor,journeyProgress,meetingTopics} from './guided-journey-logic.mjs';
export function mountJourney(section,role,mode,sec,portal){
 const node=(tag,text)=>{const e=document.createElement(tag);if(text!=null)e.textContent=text;return e;};
 const box=node('section');box.className='card';box.id='guidedJourney';
 const progressByProfile=new Map();let selectedStage=null,lastProfile='';
 const title=node('h2','Minha jornada na CIPA'),description=node('p','Aprenda e organize sua participação durante o mandato. Marque apenas o que você já conheceu ou praticou.');description.className='hint';
 const progress=node('progress');progress.max=100;progress.style.cssText='width:100%;height:14px;accent-color:#00864a';progress.setAttribute('aria-label','Progresso educativo da jornada');
 const result=node('p');result.setAttribute('role','status');const stageList=node('div');
 const next=node('p');next.style.cssText='font-weight:700;color:#006b3b';box.append(title,description,progress,result,next,stageList);
 function render(){
   box.hidden=mode.value!=='guided';
   const key=role.value+':'+(sec.checked?'secretary':'member');
   if(lastProfile!==key){selectedStage=null;lastProfile=key;}
   if(!progressByProfile.has(key))progressByProfile.set(key,new Set());
   const done=progressByProfile.get(key),stages=journeyFor(role.value,sec.checked),p=journeyProgress(stages,done);
   progress.value=p.percent;result.textContent=p.count+' de '+p.total+' passos educativos concluídos ('+p.percent+'%).';
   const first=stages.find(s=>p.next?.startsWith(s.id+':'));
   next.textContent=first?'Próximo passo sugerido: '+first.title:'Você explorou todos os passos desta trilha. Continue acompanhando as ações.';
   stageList.replaceChildren();
   for(const [i,stage] of stages.entries()){
     const details=node('details');details.className='journey-stage';details.style.cssText='border:1px solid #dbe6e0;border-radius:12px;padding:12px;margin:10px 0;background:#fff';
     const count=stage.tasks.filter(t=>done.has(stage.id+':'+t[0])).length;
     const summary=node('summary',(i+1)+'. '+stage.title+' · '+count+'/'+stage.tasks.length);summary.style.cssText='font-weight:750;cursor:pointer;color:#192257';
     details.append(summary,node('p',stage.desc));
     if(selectedStage===stage.id||(!selectedStage&&first?.id===stage.id))details.open=true;
     for(const [id,label,target] of stage.tasks){
       const item=node('div');item.style.cssText='display:grid;grid-template-columns:24px 1fr;gap:8px;align-items:start;margin:12px 0';
       const input=node('input');input.type='checkbox';input.id='journey-'+stage.id+'-'+id;input.checked=done.has(stage.id+':'+id);input.style.cssText='width:18px;height:18px;accent-color:#00864a;margin-top:4px';
       const body=node('div'),lab=node('label',label);lab.htmlFor=input.id;lab.style.cssText='margin:0;font-weight:500';
       const a=node('a','Abrir orientação →');a.href='#'+target;a.style.cssText='display:inline-block;font-size:13px;margin-top:4px';
       input.onchange=()=>{const k=stage.id+':'+id;if(input.checked)done.add(k);else done.delete(k);selectedStage=stage.id;render();document.getElementById(input.id)?.focus({preventScroll:true});};
       body.append(lab,a);item.append(input,body);details.append(item);
     }
     stageList.append(details);
   }
   const note=node('p','Progresso educativo pessoal nesta sessão. Não comprova reunião, treinamento, vistoria realizada ou conformidade legal.');note.className='hint';stageList.append(note);
 }
 const topic=node('section');topic.className='card';topic.id='meetingPreparation';
 topic.append(node('h2','Prepare a próxima conversa'),node('p','Escolha um tema para levar à comissão ou conversar com o TST. Não é uma pauta oficial.'));
 const select=node('select');select.setAttribute('aria-label','Tema sugerido');
 for(const [i,t] of meetingTopics.entries()){const o=node('option',t[0]);o.value=String(i);select.append(o);}
 const prompt=node('p');prompt.style.cssText='padding:14px;background:#edf7f0;border-radius:10px;color:#24583c';prompt.setAttribute('role','status');
 const link=node('a','Abrir orientações educativas →');link.href='#knowledge';
 const update=()=>{prompt.textContent=meetingTopics[Number(select.value)]?.[1]??meetingTopics[0][1];};
 select.onchange=update;update();topic.append(select,prompt,link);
 section.after(box);box.after(topic);
 for(const control of [role,mode,sec])control.addEventListener('change',()=>{selectedStage=null;render();topic.hidden=mode.value!=='guided';});
 new MutationObserver(()=>{if(portal.hidden){progressByProfile.clear();selectedStage=null;lastProfile='';select.selectedIndex=0;update();render();topic.hidden=mode.value!=='guided';}}).observe(portal,{attributes:true,attributeFilter:['hidden']});
 render();
 mountMonthlyGuide(topic,role,mode,sec,portal);
}
