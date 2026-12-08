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
 constructor(tag,cls='',text=''){this.tag=tag;this.className=cls;this.textContent=String(text??'');this.children=[];this.value='';}
 append(...nodes){this.children.push(...nodes);if(this.tag==='select'&&this.children.length===nodes.length)this.value=nodes[0]?.value||'';}
 replaceChildren(...nodes){this.children=nodes;}
 setAttribute(){}
}
const ctx={vNode:(...args)=>new Element(...args),vMark:(n,view)=>{n.view=view;return n;},v5On:()=>true,document:{createElement:t=>new Element(t)},Option:class {constructor(label,value){this.label=label;this.value=value;}},vButton:(label,click,cls)=>{const n=new Element('button',cls,label);n.onclick=click;return n;},vSectionJump:k=>{ctx.view=k;},formatPortalDate:s=>s};
new Script(code.slice(start,end)).runInNewContext(ctx);
assert.equal(typeof ctx.renderNcCenter,'function');
const shell=new Element('main');
const data={permissions:{naoConformidades:true},dataLevel:'full',nonConformities:[{title:'Proteção de máquina',priority:'critical',status:'open',description:'Teste',recommendation:'Adequação'},{title:'Sinalização',priority:'medium',status:'resolved'}]};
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

cards.children[0].onclick();assert.equal(ctx.view,'safety');
const list=center.children.find(n=>n.className==='nc20-list');assert.equal(list.children.length,1);
assert.equal(list.children[0].children[1].textContent,'Proteção de máquina');
const denied=new Element('main');ctx.renderNcCenter({permissions:{naoConformidades:false}},denied);assert.equal(denied.children.length,0);
const empty=new Element('main');ctx.renderNcCenter({permissions:{naoConformidades:true},dataLevel:'summary'},empty);assert.equal(empty.children.length,2);
console.log('BUNDLED_CLIENT_RENDER_OK');
