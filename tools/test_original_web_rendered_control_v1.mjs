import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';

// Test the actual browser evaluator used by the Playwright flow, with
// the observed Flutter title + subtitle accessibility format.
const source = readFileSync(new URL('./test_fly_original_publication_media_v1.mjs',import.meta.url),'utf8');
const anchor = 'return page.evaluate(({label,xMin,xMax,prefix})=>{';
const end = '},{label,xMin,xMax,prefix});';
assert.equal(source.split(anchor).length,2);
const start = source.indexOf(anchor)+ 'return page.evaluate('.length;
const stop = source.indexOf(end,start)+1;
assert.ok(stop>start);
const callback = source.slice(start,stop);
const title = 'Investigação guiada de acidente/incidente';
const subtitle = 'Assistente em seis etapas, coleta de evidências e PDF revisado.';
function node(label,textContent,rect,tag='flt-semantics',shadowRoot=null){
  return {tagName:tag,textContent,shadowRoot,getAttribute:k=>k==='aria-label'?label:null,getBoundingClientRect:()=>rect};
}
const rect=(left,top,width,height)=>({left,top,width,height});
const parent=node('Central de Relatórios SST '+title+'\n'+subtitle,'',rect(350,75,725,700));
const card=node(title+'\n'+subtitle,'',rect(358,440,724,100));
const checklist=node('Biblioteca de checklists','',rect(12,680,250,50));
const offscreen=node(title+'\n'+subtitle,'',rect(358,1200,724,100));
const nested=node(null,'',rect(0,0,0,0),'flt-glass-pane',{querySelectorAll:()=>[parent,card,checklist,offscreen]});
function hit(label,xMin=0,xMax=1440,nodes=[nested],prefix=false){
  const context={document:{querySelectorAll:()=>nodes},innerWidth:1440,innerHeight:900,args:{label,xMin,xMax,prefix}};
  return runInNewContext('('+callback+')(args)',context);
}
test('matches multiline Flutter card from real CI evidence, not a generic ancestor',()=>{
  const p=hit(title,276,1440,[nested],true);
  assert.equal(p.x,720);
  assert.equal(p.y,490);
});
test('requires explicit prefix mode and prefers exact match over a decorated card',()=>{
  assert.equal(hit(title,276),null);
  const flat=node(title+' '+subtitle,'',rect(358,440,724,100));
  const exact=node(title,'',rect(358,200,724,100));
  assert.equal(hit(title,276,1440,[flat],true).y,490);
  assert.equal(hit(title,276,1440,[flat,exact],true).y,250);
});
test('keeps exact old sidebar controls and rejects offscreen or wrong-pane targets',()=>{
  assert.equal(hit('Biblioteca de checklists',0,275).x,137);
  assert.equal(hit(title,0,275,[nested],true),null);
  assert.equal(hit(title,276,1440,[offscreen],true),null);
  assert.equal(hit(title,276,1440,[parent],true),null);
  assert.equal(hit('Investigação guiada',276),null);
});
