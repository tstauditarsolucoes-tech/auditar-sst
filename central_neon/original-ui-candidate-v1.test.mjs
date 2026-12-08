import test from 'node:test';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {loadOriginalUiCandidate} from './original-ui-candidate-v1.mjs';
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