import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync,mkdtempSync,rmSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {Script} from 'node:vm';
import {createFullPanelPage} from '../../fly_sst_prod/original-panel-runtime.mjs';

const bytes=readFileSync(new URL('../../feature_sources/panel-professional-v15.css',import.meta.url));
const marker='/* V48 — portal navigation refinement (visual only). */';
const css=bytes.toString('utf8');
const boundary=css.indexOf(marker);
assert.equal(css.split(marker).length,2);
const original=Buffer.from(css.slice(0,boundary).replace(/\n$/,''));
const patch=css.slice(boundary);
const ref=new URL('../../reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa/',import.meta.url);
const source={};
for(const name of ['src/public/index.html','src/public/cliente-original.js','src/public/auditar-transport.js'])source[name]=readFileSync(new URL(name,ref)).toString('base64');

test('the original theme is unchanged before the append-only navigation layer',()=>{
 const hash=createHash('sha1').update('blob '+original.length+'\0').update(original).digest('hex');
 assert.equal(hash,'1bf69299a9cba1b37f7cd72ed57a734eb8b1e6af');
 assert.equal(original.length,59245);
 assert.ok(bytes.length<=64000,'embedded theme byte budget');
});

test('refinement is scoped to screen navigation, not module visibility or role logic',()=>{
 assert.match(patch,/@media screen\{/);
 assert.match(patch,/@media\(min-width:901px\)/);
 assert.match(patch,/@media\(max-width:900px\)/);
 assert.match(patch,/grid-auto-flow:row/);
 assert.doesNotMatch(patch,/grid-auto-flow:column|grid-auto-flow:.*dense|\border\s*:|row-reverse|column-reverse/);
 assert.match(patch,/grid-auto-rows:minmax\(44px,auto\)/);
 assert.match(patch,/overflow-x:auto/);
 assert.match(patch,/:focus-visible\{outline:2px/);
 assert.match(patch,/min-height:44px/);
 assert.match(patch,/\.nav-active,\.v57-active/);
 assert.doesNotMatch(patch,/\bvisibility\s*:|\bdisplay\s*:\s*(?:none|block)|\bpointer-events\s*:|\bcontent\s*:|\bposition\s*:/);
 assert.equal((patch.match(/display:grid/g)||[]).length,1);
 assert.equal((patch.match(/display:flex/g)||[]).length,1);
 // Only the navigation container gets a display change. Hidden button
 // classes appear in the count selectors, not in any new visibility rule.
 assert.match(patch,/\.portal-nav nav\s*\{\s*display:grid/);
 assert.match(patch,/body\.nc32-client-mode:has\(#dashboard:not\(\.hidden\)\) \.portal-nav nav\{display:flex;flex-wrap:nowrap\}/);
 assert.match(patch,/body\.nc32-client-mode \.portal-nav nav button\{flex:0 0 auto;width:max-content;min-width:110px;max-width:190px\}/);
 const desktop=patch.slice(0,patch.indexOf(' @media(max-width:900px){'));
 assert.equal(createHash('sha256').update(desktop).digest('hex'),'e3662656f5992884d41f9a66d3796f3e7f2079c58847e88f8e5d9af27c468a0b');
});

test('mobile ADM has three columns; group uses one or two rows in DOM order for every enabled count',()=>{
 assert.match(patch,/body\.v57-admin-central \.portal-nav nav\{--sst-nav-cols:3;--sst-nav-min:116px\}/);
 assert.match(patch,/grid-template-columns:repeat\(var\(--sst-nav-cols,1\),minmax\(var\(--sst-nav-min,160px\),1fr\)\)/);
 assert.match(patch,/body:not\(\.v57-admin-central,\.nc32-client-mode\) \.portal-nav nav button span\{overflow-wrap:normal;word-break:normal;min-width:min-content\}/);
 const rules=[...patch.matchAll(/body:not\(\.v57-admin-central,\.nc32-client-mode\) \.portal-nav nav:has\(> :nth-child\((\d+) of button\[data-portal-nav\]:not\(\.hidden,\.module-off,\.v54-module-off,\.nc32-unavailable\)\)\)\{--sst-nav-cols:(\d+)\}/g)].map(m=>m.slice(1).map(Number));
 assert.deepEqual(rules,[[3,2],[5,3],[7,4],[9,5],[11,6],[13,7],[15,8]]);
 const html=Buffer.from(source['src/public/index.html'],'base64').toString('utf8');
 const nav=html.split('<aside class="portal-nav" id="portalNav"')[1].split('</nav>')[0];
 const keys=[...nav.matchAll(/<button[^>]*data-portal-nav="([^"]+)"/g)].map(m=>m[1]);
 assert.equal(keys.length,16,'all original menu destinations covered');
 // The grid is row-major, without dense placement or CSS order. Verify the
 // column count and resulting logical reading order for every enabled count.
 // Geometry of the real rendered menu is checked separately in the browser test.
 for(let n=1;n<=keys.length;n++){
  const columns=rules.filter(([minimum])=>n>=minimum).at(-1)?.[1]??1;
  assert.equal(columns,Math.ceil(n/2));
  const visible=keys.slice(0,n);
  const rows=[];
  for(let i=0;i<visible.length;i+=columns)rows.push(visible.slice(i,i+columns));
  assert.ok(rows.length<=2);
  assert.deepEqual(rows.flat(),visible);
 }
});

async function collect(theme){
 const handler=await createFullPanelPage({source:{...source,professionalCss:theme.toString('base64')},firstAccess:true,firstAccessLabel:'Primeiro acesso do cliente'});
 const assets={};
 for(const route of ['/cliente','/cliente-original.js','/auditar-transport.js','/panel-professional-v15.css']){
  let body;
  assert.equal(await handler({method:'GET'},{setHeader(){},end(data){body=Buffer.from(data)}},route),true);
  assert.ok(body?.length,route);
  assets[route]=body;
 }
 return assets;
}

test('only CSS response changes: real HTML, scripts, permissions and feature wiring remain byte-identical',async()=>{
 const [before,after]=await Promise.all([collect(original),collect(bytes)]);
 for(const route of ['/cliente','/cliente-original.js','/auditar-transport.js'])assert.deepEqual(after[route],before[route],route);
 assert.deepEqual(after['/panel-professional-v15.css'],bytes);
 assert.deepEqual(before['/panel-professional-v15.css'],original);
});

// Run the actual generated offline page's transport in isolation (no browser/network).
// Assert it includes the exact runtime-patched client script, including the missing
// formatting helper, and returns the same roll-up shape as the real API.
test('offline preview uses the served client script and complete fictitious group indicators',async()=>{
 const dir=mkdtempSync(join(tmpdir(),'sst-preview-fixture-'));
 try{
  const generator=fileURLToPath(new URL('./portal-preview.cjs',import.meta.url));
  const theme=fileURLToPath(new URL('../../feature_sources/panel-professional-v15.css',import.meta.url));
  execFileSync(process.execPath,[generator,theme,dir]);
  const assets=await collect(bytes);
  const served=assets['/cliente-original.js'].toString('utf8').replaceAll('</script','<\\/script');
  for(const role of ['cliente','admin','grupo']){
   const html=readFileSync(join(dir,role+'.html'),'utf8');
   assert.ok(html.includes('<script>'+served+'</script>'),role+' uses real server patches');
   assert.ok(html.includes("connect-src 'none'"));
   const scripts=[...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m=>m[1]);
   assert.equal(scripts.length,2);
   assert.doesNotThrow(()=>new Script(scripts[1]));
   const context={window:{},queueMicrotask:fn=>fn(),addEventListener(){}};
   new Script(scripts[0]).runInNewContext(context);
   const call=method=>new Promise(resolve=>context.window.AuditarTransport.call(method,[],resolve));
   const r=await call('agGroupRollup');
   assert.equal(r.ok,true);
   assert.equal(r.partial,true);
   assert.equal(r.counts.trainingExpired,null);
   assert.equal(r.counts.withPublication,r.units.length);
   assert.equal(r.units[0].trainingExpired,null);
   assert.equal(r.units[0].unitId,'00000000-0000-4000-8000-000000000103');
   assert.equal(r.recentActivities.length,0);
   await assert.rejects(context.window.fetch(),/offline screenshot fixture/);
  }
 }finally{rmSync(dir,{recursive:true,force:true});}
});
