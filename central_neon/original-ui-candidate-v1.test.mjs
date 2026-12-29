import test from 'node:test';
import {Script} from 'node:vm';
import {ncPriority,ncStatus,ncFiltered} from './original-panel-priority-v1.mjs';
import {patchOriginalNavigation} from './original-panel-navigation-fix-v1.mjs';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {loadOriginalUiCandidate,loadEmbeddedOriginalUi} from './original-ui-candidate-v1.mjs';
const directory=fileURLToPath(new URL('../reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa/',import.meta.url));
const origin='https://example.test';
test('recovered original UI exact bytes and routes',async()=>{
 const handler=await loadOriginalUiCandidate({directory,environment:'homologacao',compatibilityReady:true});
 for(const [path,expected] of [['/','6b36c9e2b31f03dcb2d119d7a5ee4fd8525e1196'],['/cliente-original.js','4deba2d7356c37320bf30ff9f04c6939c497855f'],['/auditar-transport.js','fc3d1ada58669e570a930956246eb38b5071d9e9']]){
 const r=handler(new Request(origin+path));assert.equal(r.status,200);
 assert.equal(createHash('sha1').update(Buffer.from(await r.arrayBuffer())).digest('hex'),expected);
 assert.equal(r.headers.get('Cache-Control'),'private, no-store');
 }
 const html=await handler(new Request(origin+'/')).text();
 assert.ok(html.includes('/cliente-original.js'));assert.ok(html.includes('/auditar-transport.js'));
 assert.equal(handler(new Request(origin+'/api/legacy')),null);
 assert.equal(handler(new Request(origin+'/',{method:'POST'})).status,405);
});
test('UI candidate cannot mount by default or production',async()=>{
 await assert.rejects(loadOriginalUiCandidate({directory,environment:'homologacao'}),/candidate_disabled/);
 await assert.rejects(loadOriginalUiCandidate({directory,environment:'production',compatibilityReady:true}),/candidate_disabled/);
});
test('professional layer patches navigation only and preserves form IDs and rollback',async()=>{
 const names=['src/public/index.html','src/public/cliente-original.js','src/public/auditar-transport.js'];
 const source={};
 for(const n of names)source[n]=(await readFile(resolve(directory,n))).toString('base64');
 const css=await readFile(new URL('../feature_sources/panel-professional-v15.css',import.meta.url));source.professionalCss=css.toString('base64');
 const base=loadEmbeddedOriginalUi({source,environment:'homologacao',compatibilityReady:true});
 const pro=loadEmbeddedOriginalUi({source,environment:'homologacao',compatibilityReady:true,professional:true});
 const old=await base(new Request(origin+'/')).text(),html=await pro(new Request(origin+'/')).text();
 assert.equal(html.replace('<link rel="stylesheet" href="/panel-professional-v15.css">\r\n',''),old);
 const original=await base(new Request(origin+'/cliente-original.js')).text();
 const patched=await pro(new Request(origin+'/cliente-original.js')).text();
 assert.notEqual(patched,original);
 assert.equal(patched,patchOriginalNavigation(original));
 assert.equal(await pro(new Request(origin+'/auditar-transport.js')).text(),await base(new Request(origin+'/auditar-transport.js')).text());
 assert.doesNotThrow(()=>new Script(patched));
 assert.throws(()=>patchOriginalNavigation('not the original'),/anchor_mismatch/);
 assert.throws(()=>patchOriginalNavigation(patched),/anchor_mismatch/);
 const r=pro(new Request(origin+'/panel-professional-v15.css'));assert.equal(r.status,200);assert.equal(r.headers.get('Content-Type'),'text/css; charset=utf-8');assert.deepEqual(Buffer.from(await r.arrayBuffer()),css);
 assert.equal(base(new Request(origin+'/panel-professional-v15.css')),null);
 assert.equal(pro(new Request(origin+'/panel-professional-v15.css',{method:'POST'})).status,405);
});

test('navigation routes admin and client views independently',async()=>{
 const raw=await readFile(resolve(directory,'src/public/cliente-original.js'),'utf8');
 const code=patchOriginalNavigation(raw).replace(/\r\n/g,'\n');
 const start=code.indexOf('function vSectionJump(key){');
 const end=code.indexOf("document.querySelectorAll('[data-portal-nav]')",start);
 assert.ok(start>=0&&end>start);
 const sandbox={v53AdminUser:{},current:{user:{role:'admin'}},v53AdminView:'groups',activePortalView:'groups',portalMode:'individual'};
 const calls=[];
 sandbox.v53AdminOpen=k=>calls.push(['admin',k]);sandbox.setMessage=()=>{};
 sandbox.vApplyView=k=>calls.push(['view',k]);sandbox.loadGroup=()=>calls.push(['group']);
 sandbox.sessionStorage={setItem:()=>{}};
 new Script(code.slice(start,end)).runInNewContext(sandbox);
 sandbox.vSectionJump('overview');sandbox.vSectionJump('documents');
 assert.deepEqual(calls.splice(0),[['admin','overview'],['admin','companies']]);
 sandbox.v53AdminView='company';
 for(const key of ['overview','actions','photoEvidence','documents','requests'])sandbox.vSectionJump(key);
 assert.deepEqual(calls.splice(0),['overview','actions','photoEvidence','documents','requests'].map(k=>['view',k]));
 sandbox.vSectionJump('groups');assert.deepEqual(calls.splice(0),[['admin','groups']]);
 sandbox.v53AdminUser=null;sandbox.portalMode='group';sandbox.current={user:{role:'admin'}};
 sandbox.$=()=>({classList:{add:()=>{}}});sandbox.load=()=>calls.push(['load']);
 sandbox.vSectionJump('overview');assert.deepEqual(calls.splice(0),[['load']]);
 assert.equal(sandbox.portalMode,'individual');assert.equal(sandbox.v53AdminView,'overview');
 sandbox.current={user:{role:'cliente'}};
 sandbox.vSectionJump('actions');assert.deepEqual(calls.splice(0),[['view','actions']]);
});

test('individual company navigation hides group management while the administrative view retains it',async()=>{
 const raw=await readFile(resolve(directory,'src/public/cliente-original.js'),'utf8');
 const code=patchOriginalNavigation(raw).replace(/\r\n/g,'\n');
 const start=code.indexOf('function vSetNavigation(group,showCipa){');
 const end=code.indexOf('function vMark(',start);
 assert.ok(start>=0&&end>start);
 const hidden={};
 const sandbox={current:{user:{role:'admin'}},groupState:null,portalMode:'individual',v53AdminView:'company',$:id=>({classList:{toggle:(key,value)=>{if(key==='hidden')hidden[id]=value;},remove:()=>{}}})};
 new Script(code.slice(start,end)).runInNewContext(sandbox);
 sandbox.vSetNavigation(false,false);
 assert.equal(hidden.navGroups,true);assert.equal(hidden.navUnits,true);
 sandbox.v53AdminView='groups';sandbox.vSetNavigation(true,false);
 assert.equal(hidden.navGroups,false);assert.equal(hidden.navUnits,false);
});

test('priority normalization follows SST report vocabulary and never guesses unknown priority',()=>{
 for(const [key,values] of Object.entries({critical:['Imediata','IMEDIATO','Crítica','Grave','critical'],high:['Alta','alto','high'],medium:['Média','médio','medium'],low:['Baixa','baixo','low'],unknown:[null,'','not classified']}))for(const value of values)assert.equal(ncPriority(value),key);
 assert.equal(ncStatus('AGUARDANDO VALIDACAO'),'awaiting');
 assert.equal(ncStatus('RESOLVIDA'),'resolved');
 const data=[{title:'Média',priority:'Média',status:'open'},{title:'Proteção elétrica',priority:'critical',status:'PENDENTE'},{title:'Alta',priority:'high',status:'resolved'},{title:'Baixa',priority:'low',status:'awaiting_validation'}];
 assert.deepEqual(ncFiltered(data).map(x=>x.title),['Proteção elétrica','Alta','Média','Baixa']);
 assert.deepEqual(ncFiltered(data,'all','active').map(x=>x.title),['Proteção elétrica','Média','Baixa']);
 assert.equal(ncFiltered(data,'critical','open','protecao eletrica').length,1);
 assert.equal(ncFiltered(data,'high','active').length,0);
});
test('new priority center integrates with navigation patch and leaves original baseline intact',async()=>{
 const source={};
 for(const n of ['src/public/index.html','src/public/cliente-original.js','src/public/auditar-transport.js'])source[n]=(await readFile(resolve(directory,n))).toString('base64');
 const base=loadEmbeddedOriginalUi({source,environment:'homologacao',compatibilityReady:true});
 const upgraded=loadEmbeddedOriginalUi({source,environment:'homologacao',compatibilityReady:true,navigationFix:true,priorityCenter:true});
 const old=await base(new Request(origin+'/cliente-original.js')).text(),code=await upgraded(new Request(origin+'/cliente-original.js')).text();
 assert.doesNotThrow(()=>new Script(code));
 assert.ok(code.includes('function renderNcCenter'));
 assert.ok(code.includes('renderNcCenter(company,shell)'));
 assert.ok(code.includes('Selecione uma empresa para consultar este módulo.'));
 assert.ok(!old.includes('function renderNcCenter'));
 assert.equal(await upgraded(new Request(origin+'/')).text(),await base(new Request(origin+'/')).text());
});

// Read the actual patched browser code, not a duplicate implementation.
test('recovered ADM CNPJ/CPF label formatter does not break company cards',async()=>{
 const raw=await readFile(resolve(directory,'src/public/cliente-original.js'),'utf8');
 const code=patchOriginalNavigation(raw).replace(/\r\n/g,'\n');
 const start=code.indexOf('function formatCpfCnpj(value){');
 const end=code.indexOf('function formatPortalDate(value){',start);
 assert.ok(start>=0&&end>start);
 const sandbox={};new Script(code.slice(start,end)).runInNewContext(sandbox);
 for(const [input,expected] of [[null,''],['',''],['00000000000','000.000.000-00'],['00000000000100','00.000.000/0001-00'],['00.000.000/0001-00','00.000.000/0001-00'],['AB123456789012','AB123456789012'],['unknown','unknown']]){
  assert.equal(sandbox.formatCpfCnpj(input),expected);
 }
 assert.ok(!raw.includes('function formatCpfCnpj('),'original reference unmodified');
});
