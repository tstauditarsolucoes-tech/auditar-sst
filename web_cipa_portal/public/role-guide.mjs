import {mountJourney} from './guided-journey.mjs';
// Educational profiles only; never use these selections for authorization.
const common=[
 ['Ouça os trabalhadores e registre sugestões de melhoria.','inspection'],
 ['Observe condições de trabalho a partir de um local seguro.','guided'],
 ['Acompanhe os encaminhamentos e as pendências.','history']
];
const leader=[
 ['Revise com a outra representação o plano de trabalho.','tasks'],
 ['Divulgue as decisões da comissão aos trabalhadores pelos meios autorizados.','info']
];
const roles={
 president:{title:'Presidente',representation:'Organização · indicado pelo empregador entre seus representantes',basis:'NR-5, 5.3.4, 5.3.6 e 5.4.5',duties:['Convocar integrantes para as reuniões.','Conduzir as reuniões e encaminhar as deliberações à organização e ao SESMT, quando existir.','Coordenar e acompanhar as atividades junto ao vice-presidente, divulgando as decisões.'],today:[['Conferir a convocação da próxima reunião.','meetings'],['Preparar os assuntos e acompanhar os encaminhamentos.','tasks'],...leader]},
 vice:{title:'Vice-presidente',representation:'Empregados · escolhido pelos representantes eleitos, entre titulares',basis:'NR-5, 5.3.5, 5.3.6 e 5.4.5',duties:['Assumir temporariamente a presidência quando necessário.','Dividir a coordenação e supervisão das atividades com o presidente.','Apoiar a divulgação das decisões da comissão.'],today:[['Verificar com o presidente as próximas atividades.','meetings'],...leader,['Ouvir sugestões dos colegas.','inspection']]},
 titularOrg:{title:'Titular da organização',representation:'Organização · designado',basis:'NR-5, 5.3.1, 5.4.3 e 5.6.6',duties:['Participar das reuniões e das ações coletivas.','Colaborar com a prevenção e encaminhar demandas à organização.','Acompanhar medidas de prevenção sem assumir obrigações exclusivas da empresa.'],today:[['Consultar as reuniões e justificar eventual ausência.','meetings'],...common]},
 titularEmp:{title:'Titular dos empregados',representation:'Empregados · eleito',basis:'NR-5, 5.3.1, 5.4.4 e 5.6.6',duties:['Participar das reuniões e das ações coletivas.','Levar a percepção de riscos e as sugestões dos trabalhadores à comissão.','Acompanhar os encaminhamentos de prevenção.'],today:[['Consultar as reuniões e justificar eventual ausência.','meetings'],...common]},
 suplOrg:{title:'Suplente da organização',representation:'Organização · designado',basis:'NR-5, 5.3.1, 5.4.3, 5.6.7 e 5.7.1',duties:['Acompanhar as atividades e colaborar com as ações de prevenção.','Manter-se informado sobre as atas e capacitação.','Assumir eventual substituição conforme a composição formal da CIPA.'],today:[['Consultar convocações e orientações da comissão.','meetings'],...common]},
 suplEmp:{title:'Suplente dos empregados',representation:'Empregados · eleito',basis:'NR-5, 5.3.1, 5.4.4, 5.6.7 e 5.7.1',duties:['Manter participação nas ações preventivas e contato com os trabalhadores.','Acompanhar as decisões e a capacitação.','Assumir a vaga definitiva conforme a ordem eleitoral aplicável.'],today:[['Consultar convocações e atas.','meetings'],...common]},
 representative:{title:'Representante nomeado da NR-5',representation:'Nomeado pela organização quando aplicável · não equivale a uma comissão completa',basis:'NR-5, 5.4.13 a 5.4.15 e 5.7.1',duties:['Auxiliar nas ações de prevenção de segurança e saúde.','Comunicar necessidades e colaborar com a organização.','Acompanhar as orientações e a formalização anual de sua atuação.'],today:[['Consultar orientações de prevenção.','knowledge'],['Registrar uma situação observada.','inspection'],['Acompanhar as ações encaminhadas.','history']]}
};
export const roleOptions=Object.keys(roles).map(key=>({key,title:roles[key].title}));
export function guideFor(role,secretary=false){
 if(!Object.hasOwn(roles,role))return null;
 const r=roles[role],secretaryActive=secretary===true&&role!=='representative';
 return {...r,duties:[...r.duties],today:r.today.map(x=>[...x]),secretaryActive,
  secretary:secretaryActive?['Registrar discussões e encaminhamentos da reunião.','Preparar a minuta para conferência e assinatura dos presentes.','Contribuir para disponibilizar a ata aos integrantes.']:[],
  secretaryBasis:'NR-5, 5.6.3 a 5.6.5'};
}
export const DEFAULT_MODE='guided';
export const learningModes=Object.freeze([
 Object.freeze({value:'guided',title:'CIPA Guiada',description:'Orientação passo a passo, conforme sua função. Recomendado para começar.'}),
 Object.freeze({value:'autonomous',title:'CIPA Autônoma',description:'Acesso direto às atividades e orientações resumidas. Consulte o guia completo quando desejar.'})
]);
export function mountRoleGuide(){
 if(!/^\/demo(?:\/|$)/.test(location.pathname)||document.getElementById('roleGuide'))return;
 const home=document.getElementById('home'),portal=document.getElementById('portal');
 if(!home||!portal)return;
 const node=(tag,value)=>{const n=document.createElement(tag);if(value!=null)n.textContent=value;return n;};
 const section=node('section');section.id='roleGuide';section.className='card';
 const eyebrow=node('p','MINHA CIPA · PERFIL SIMULADO');eyebrow.className='eyebrow';
 section.append(eyebrow,node('h2','Minha função na CIPA'),node('p','Escolha um cargo para aprender suas atribuições. Esta escolha é educativa e não altera seu cargo nem suas permissões.'));
 const role=node('select');role.id='learningRole';for(const item of roleOptions){const o=node('option',item.title);o.value=item.key;role.append(o);}role.value='titularEmp';
 const label=node('label','Qual função deseja conhecer?');label.htmlFor=role.id;
 const sec=node('input');sec.type='checkbox';sec.id='learningSecretary';sec.style.cssText='display:inline-block;width:18px;height:18px;vertical-align:middle;margin-right:8px';
 const secLabel=node('label');secLabel.append(sec,document.createTextNode('Simular designação como secretário desta reunião'));
 const mode=node('select');mode.id='learningMode';for(const {value,title} of learningModes){const o=node('option',title);o.value=value;mode.append(o);}mode.value=DEFAULT_MODE;
 const modeLabel=node('label','Como deseja utilizar a CIPA?');modeLabel.htmlFor=mode.id;
 const modeHelp=node('p');modeHelp.id='learningModeHelp';modeHelp.className='hint';mode.setAttribute('aria-describedby',modeHelp.id);
 const body=node('div');body.setAttribute('aria-live','polite');body.style.cssText='margin-top:18px;padding:16px;border:1px solid #dbe6e0;border-radius:14px;background:#f8fcf9';
 const list=(items)=>{const l=node('ul');l.style.cssText='padding-left:20px;line-height:1.65';for(const x of items){const li=node('li',x);li.style.marginBottom='7px';l.append(li);}return l;};
 function render(){
  if(role.value==='representative')sec.checked=false;
  sec.disabled=role.value==='representative';
  const g=guideFor(role.value,sec.checked);if(!g)return;
  const activeMode=learningModes.find(m=>m.value===mode.value)||learningModes[0];
  modeHelp.textContent=activeMode.description+' A escolha não altera o cargo ou as permissões.';
  body.replaceChildren(node('h3',g.title),node('p',g.representation));
  if(activeMode.value==='guided')body.append(node('h3','O que é minha responsabilidade?'),list(g.duties),node('p','Base: '+g.basis));
  else {
   const details=node('details');details.append(node('summary','Consultar todas as atribuições'),list(g.duties),node('p','Base: '+g.basis));
   body.append(node('p','Orientação resumida: '+g.duties[0]),details);
  }
  if(g.secretaryActive)body.append(node('h3','Secretário desta reunião'),list(g.secretary),node('p','Base: '+g.secretaryBasis));
  body.append(node('h3','O que posso fazer hoje?'));
  const actions=node('div');actions.style.cssText='display:grid;gap:8px';
  const today=g.secretaryActive?[['Preparar a minuta de exemplo.','minuteTools'],...g.today]:g.today;
  for(const [t,href] of today){const a=node('a',t+' →');a.href='#'+href;a.style.cssText='display:block;padding:10px;border:1px solid #c7dfd0;border-radius:9px;background:white;text-decoration:none;color:#006b3b;font-weight:650';actions.append(a);}
  body.append(actions,node('p','Estas sugestões de uso não criam obrigações individuais extras. A empresa deve garantir condições e tempo para as atividades.'));
 }
 role.onchange=render;sec.onchange=render;mode.onchange=render;
 section.append(label,role,secLabel,modeLabel,mode,modeHelp,body);
 const hero=home.querySelector('.hero');if(hero)hero.after(section);else home.prepend(section);
 render();
 new MutationObserver(()=>{if(portal.hidden){role.value='titularEmp';mode.value=DEFAULT_MODE;sec.checked=false;render();}}).observe(portal,{attributes:true,attributeFilter:['hidden']});
 mountJourney(section,role,mode,sec,portal);
}
