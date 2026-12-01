import {monthlyPlan,findQuestions,planProgress} from './monthly-guide-logic.mjs';
import {helpFor} from './member-rights.mjs';
export function mountMonthlyGuide(anchor,role,mode,sec,portal){
 const n=(tag,text)=>{const e=document.createElement(tag);if(text!=null)e.textContent=text;return e;};
 const link=(label,target)=>{const a=n('a',label+' →');a.href='#'+target;return a;};
 const plan=n('section');plan.id='monthlyGuide';plan.className='card';
 const head=n('p','CIPA GUIADA · SUGESTÕES');head.className='eyebrow';
 const month=n('input');month.type='month';month.id='monthlyPeriod';
 const localMonth=()=>{const d=new Date();return d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0');};month.value=localMonth();
 const label=n('label','Mês de referência');label.htmlFor=month.id;
 const progress=n('p');progress.setAttribute('role','status');
 const content=n('div');const records=new Map();
 plan.append(head,n('h2','Minha rotina de prevenção'),n('p','Organize um ciclo de participação com a comissão e o TST. As sugestões não criam prazos obrigatórios nem substituem o calendário oficial.'),label,month,progress,content);
 function render(){
  plan.hidden=mode.value!=='guided';
  const key=JSON.stringify([role.value,!!sec.checked,month.value||localMonth()]);
  if(!records.has(key))records.set(key,new Set());
  const done=records.get(key),steps=monthlyPlan(role.value,sec.checked),p=planProgress(steps,done);
  progress.textContent=p.completed+' de '+p.total+' atividades exploradas.';
  content.replaceChildren();
  for(const step of steps){
   const item=n('div');item.className='monthly-step';item.style.cssText='display:grid;grid-template-columns:24px 1fr;gap:10px;padding:12px 0;border-top:1px solid #dbe6e0';
   const check=n('input');check.type='checkbox';check.id='monthly-'+step.id;check.checked=done.has(step.id);check.style.cssText='width:19px;height:19px;accent-color:#00864a;margin-top:4px';
   const b=n('div'),l=n('label',step.title);l.htmlFor=check.id;l.style.cssText='margin:0;font-weight:750';
   const desc=n('p',step.description);desc.className='hint';desc.style.margin='5px 0';
   b.append(l,desc,link('Abrir ferramenta',step.target));
   check.onchange=()=>{if(check.checked)done.add(step.id);else done.delete(step.id);render();document.getElementById(check.id)?.focus({preventScroll:true});};
   item.append(check,b);content.append(item);
  }
  const note=n('p','Acompanhamento de aprendizagem nesta sessão, sem registro oficial de atividade.');note.className='hint';content.append(note);
 }
 const faq=n('section');faq.id='helpGuide';faq.className='card';
 const search=n('input');search.type='search';search.placeholder='Ex.: vistoria, reunião, cargo';search.maxLength=120;search.setAttribute('aria-label','Buscar dúvidas frequentes');
 const results=n('div');
 function showQuestions(){
  results.replaceChildren();
  const normalize=s=>String(s).normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
  const words=normalize(search.value).trim().split(/\s+/).filter(Boolean);
  const extra=helpFor(role.value).map(([q,a])=>({q,a})).filter(x=>words.every(w=>normalize(x.q+' '+x.a).includes(w)));
  const rows=[...extra,...findQuestions(search.value)];
  if(!rows.length)results.append(n('p','Nenhuma resposta encontrada. Consulte o TST responsável.'));
  for(const q of rows){
   const d=n('details');d.style.cssText='border:1px solid #dbe6e0;border-radius:10px;padding:12px;margin:9px 0';
   const s=n('summary',q.q);s.style.cssText='cursor:pointer;font-weight:700';
   d.append(s,n('p',q.a));if(q.target)d.append(link('Ver orientação',q.target));results.append(d);
  }
 }
 search.oninput=showQuestions;role.addEventListener('change',showQuestions);faq.append(n('h2','Precisa de ajuda?'),n('p','Respostas práticas, predefinidas, para orientar sua participação. Não é um serviço de IA nem atendimento de emergência.'),search,results);
 anchor.after(plan);const home=document.getElementById('home');if(home)home.append(faq);else plan.after(faq);
 for(const c of [role,mode,sec,month])c.addEventListener('change',render);
 new MutationObserver(()=>{if(portal.hidden){records.clear();month.value=localMonth();search.value='';showQuestions();render();}}).observe(portal,{attributes:true,attributeFilter:['hidden']});
 render();showQuestions();
}
