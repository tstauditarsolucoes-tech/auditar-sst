// Runtime regression on the actual minified deployment bundle (not only unbundled source).
import assert from 'node:assert/strict';
import {Script} from 'node:vm';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
const {default:handler}=await import(pathToFileURL(resolve(process.argv[2])).href);
const base='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech';
const get=async p=>{const r=await handler.fetch(new Request(base+p));assert.equal(r.status,200);return r.text();};
const html=await get('/');
assert.ok(html.includes('/panel-professional-v15.css'));
const css=await get('/panel-professional-v15.css');
assert.ok(css.includes('V21 — visual hierarchy'));
const code=await get('/cliente-original.js');
new Script(code);
const start=code.indexOf('function ncPriority('),end=code.indexOf('function renderCompany(company){',start);
assert.ok(start>=0&&end>start);
class Element {
 constructor(tag,cls='',text=''){this.tag=tag;this.className=cls;this.textContent=String(text??'');this.children=[];this.value='';this.dataset={};}
 append(...nodes){this.children.push(...nodes);if(this.tag==='select'&&this.children.length===nodes.length)this.value=nodes[0]?.value||'';}
 replaceChildren(...nodes){this.children=nodes;}
 setAttribute(){}
}
const ctx={vNode:(...args)=>new Element(...args),vMark:(n,view)=>{n.view=view;return n;},v5On:()=>true,document:{createElement:t=>new Element(t)},Option:class {constructor(label,value){this.label=label;this.value=value;}},vButton:(label,click,cls)=>{const n=new Element('button',cls,label);n.onclick=click;return n;},vSectionJump:k=>{ctx.view=k;},formatPortalDate:s=>s};
new Script(code.slice(start,end)).runInNewContext(ctx);
assert.equal(typeof ctx.renderNcCenter,'function');
const shell=new Element('main');
const data={permissions:{naoConformidades:true},dataLevel:'full',nonConformities:[{title:'Proteção de máquina',priority:'critical',status:'open',dueDate:'2000-01-01T00:00:00Z',description:'Teste',recommendation:'Adequação'},{title:'Sinalização',priority:'medium',status:'resolved'}]};
ctx.renderNcCenter(data,shell);
assert.equal(shell.children.length,2);
const [home,center]=shell.children;
assert.equal(home.view,'overview');assert.equal(center.view,'safety');
const cards=home.children.find(n=>n.className==='nc20-grid');
assert.equal(cards.children.length,4);
assert.equal(cards.children[0].children[1].textContent,'1');
const hero=home.children.find(n=>n.className==='nc23-hero');
assert.equal(hero.children[1].children[1].textContent,'50%');
const stats=home.children.find(n=>n.className==='nc23-stats');
assert.equal(stats.children.length,4);
assert.equal(stats.children[1].children[1].textContent,'1');
assert.equal(stats.children[2].children[1].textContent,'0');
assert.equal(stats.children[3].children[1].textContent,'1');
const quick=home.children.find(n=>n.className==='nc23-quick');
assert.equal(quick.children[1].children.length,2);
assert.ok(css.includes('V23 — executive overview'));
assert.ok(css.includes('V24 — structured navigation'));
const analytics=home.children.find(n=>n.className==='nc24-analysis');
const [chart,alerts]=analytics.children;
assert.equal(chart.children[2].children[1].value,1);
assert.equal(chart.children[2].children[1].max,1);
assert.equal(alerts.children[3].children[1].textContent,'1');
alerts.children[3].onclick();
assert.equal(ctx.view,'safety');
assert.equal(ctx.ncFiltered(data.nonConformities,'all','overdue').length,1);
assert.equal(ctx.nc24Overdue({status:'awaiting_validation',dueDate:'2000-01-01'}),false);
assert.equal(ctx.nc24Overdue({status:'open',dueDate:'invalid'}),false);
const navButtons=['overview','actions','safety','requests','reports'].map(k=>{const b=new Element('button');b.dataset.portalNav=k;return b;});
const nav={children:[...navButtons],querySelectorAll:s=>s==='[data-portal-nav]'?nav.children.filter(n=>n.dataset.portalNav):nav.children.filter(n=>n.className==='nc24-nav-label'),append:(...nodes)=>{for(const node of nodes){nav.children=nav.children.filter(n=>n!==node);nav.children.push(node);node.remove=()=>{nav.children=nav.children.filter(n=>n!==node);};}}};
ctx.document.querySelector=()=>nav;ctx.portalMode='individual';
ctx.nc24GroupNav();ctx.nc24GroupNav();
assert.equal(nav.children.filter(n=>n.className==='nc24-nav-label').length,4);
assert.equal(nav.children.filter(n=>n.dataset.portalNav).length,5);
assert.equal(nav.children.filter(n=>n.dataset.portalNav)[0],navButtons[0]);
ctx.portalMode='group';ctx.nc24GroupNav();
assert.equal(nav.children.length,5);


cards.children[0].onclick();assert.equal(ctx.view,'safety');
const list=center.children.find(n=>n.className==='nc20-list');assert.equal(list.children.length,1);
assert.equal(list.children[0].children[1].textContent,'Proteção de máquina');
const denied=new Element('main');ctx.renderNcCenter({permissions:{naoConformidades:false}},denied);assert.equal(denied.children.length,0);
const empty=new Element('main');ctx.renderNcCenter({permissions:{naoConformidades:true},dataLevel:'summary'},empty);assert.equal(empty.children.length,2);
assert.ok(css.includes('V25 — action plan'));
const plan=ctx.nc25Plan({...data,permissions:{naoConformidades:true,enviarEvidencia:true},id:'company'});
const planList=plan.children.find(n=>n.className==='nc25-plan-list');
assert.equal(planList.children.length,1);
assert.equal(planList.children[0].children[1].textContent,'Proteção de máquina');
assert.ok(planList.children[0].children.some(n=>n.textContent==='Consultar Antes × Depois')===false); // fixture has no finding ID
const services=ctx.nc25Services(data,[{type:'DDS'},{type:'Vistoria'},{type:'DDS'}]);
assert.equal(services.children.find(n=>n.className==='nc25-service-total').children[0].textContent,'3');
assert.equal(services.children.find(n=>n.className==='nc25-service-grid').children[0].children[0].textContent,'2');
const host=new Element('div');host.isConnected=true;ctx.token='session';
ctx.call=(method,args,done)=>{assert.equal(method,'clientPortalFindingCorrections');assert.deepEqual(Array.from(args),['session','company','finding']);done({ok:true,items:[{id:'correction',status:'pending',created_at:'2026-01-01',photos:[{kind:'after',size:50}]}]});};
const compareBtn=new Element('button');ctx.nc25Compare({id:'company'},{id:'finding'},host,compareBtn);
assert.equal(host.children.length,1);
const photoGrid=host.children[0].children.find(n=>n.className==='nc25-photo-grid');
assert.equal(photoGrid.children.length,2);
assert.equal(photoGrid.children[0].children[1].textContent,'Fotografia não disponível neste registro.');
assert.equal(photoGrid.children[1].children[1].textContent,'Visualizar fotografia');
assert.ok(css.includes('V26 — report library'));
ctx.current={user:{role:'cliente'}};
const companyReport={id:'company',permissions:{relatorios:true,naoConformidades:true,indicadores:true},inspections:[{title:'Relatório técnico',site:'Setor A',date:'2026-01-01'}]};
const reportClient=ctx.nc26Reports(companyReport);assert.equal(reportClient.children.some(n=>n.className==='nc26-admin'),false);
assert.equal(reportClient.children.find(n=>n.className==='nc26-report-list').children.length,1);
ctx.current={user:{role:'admin'}};
const reportAdmin=ctx.nc26Reports(companyReport);assert.ok(reportAdmin.children.some(n=>n.className==='nc26-admin'));
const follow=ctx.nc26Followup(companyReport);follow.isConnected=true;
ctx.call=(method,args,done)=>{assert.equal(method,'clientPortalFollowupOverview');assert.deepEqual(Array.from(args),['session','company']);done({ok:true,total:201,summary:{open:1,possibleRecurrences:1,external:1},items:[{title:'Proteção',site:'Produção',priority:'critical',status:'open',possible_recurrence_visits:2}]});};
follow.children.find(n=>n.tag==='button').onclick();
const out=follow.children.at(-1);
assert.ok(out.children.some(n=>n.textContent.includes('1 de 201')));
assert.ok(out.children.some(n=>n.children?.some(x=>x.textContent==='Produção')));
console.log('BUNDLED_CLIENT_RENDER_OK');
