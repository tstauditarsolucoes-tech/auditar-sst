import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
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
 assert.match(patch,/grid-auto-flow:column/);
 assert.match(patch,/grid-template-rows:repeat\(2,minmax\(44px,auto\)\)/);
 assert.match(patch,/overflow-x:auto/);
 assert.match(patch,/:focus-visible\{outline:2px/);
 assert.match(patch,/min-height:44px/);
 assert.match(patch,/\.nav-active,\.v57-active/);
 assert.doesNotMatch(patch,/\.module-off|\bvisibility\s*:|\bdisplay\s*:\s*(?:none|flex|block)|\bpointer-events\s*:|\bcontent\s*:|\bposition\s*:/);
 assert.equal((patch.match(/display:grid/g)||[]).length,1);
 // Only the navigation container has its display property changed; button
 // display, hidden state and per-profile controls remain as in the original.
 assert.match(patch,/\.portal-nav nav\s*\{\s*display:grid/);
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
