import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPrivateMediaRoute} from './private-media-route.mjs';
import {privateMediaService,MAX_MEDIA_BYTES} from './private-media.mjs';
const a='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',b='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const epoch='sst-homologacao-20261207',url='https://central.example/api/v1/companies/'+a+'/media/pdf/inspection-1/'+b+'?epoch='+epoch;
const bytes=Buffer.from('%PDF-1.7 QA'),checksum=createHash('sha256').update(bytes).digest('hex');
function fixture(){
 const map=new Map();let verified=0,storage=0;
 const service=privateMediaService({authorize:async q=>q.subject==='tech'&&q.companyId===a&&q.recordId==='inspection-1',
  storage:{putIfAbsent:async(k,v)=>{storage++;if(map.has(k))return 'exists';map.set(k,v);return 'created';},
  get:async k=>{storage++;return map.get(k);}}});
 const handle=createPrivateMediaRoute({service,syncEpoch:epoch,verify:async t=>{verified++;if(t!=='qa.qa.qa')throw Error('invalid');return 'tech';}});
 function put(target=url,extra={},body=bytes){return new Request(target,{method:'PUT',headers:{authorization:'Bearer qa.qa.qa','content-type':'application/pdf','x-content-sha256':checksum,...extra},body});}
 return {handle,put,storage:()=>storage,verified:()=>verified};
}
test('binary upload and retry then authenticated binary download',async()=>{
 const f=fixture();let r=await f.handle(f.put());assert.equal(r.status,201);assert.equal((await r.json()).asset.sha256,checksum);
 assert.equal((await f.handle(f.put())).status,200);
 r=await f.handle(new Request(url,{headers:{authorization:'Bearer qa.qa.qa'}}));
 assert.equal(r.status,200);assert.deepEqual(Buffer.from(await r.arrayBuffer()),bytes);assert.equal(r.headers.get('cache-control'),'private, no-store');
});
test('invalid epoch, token, route and foreign company',async()=>{
 const f=fixture();
 assert.equal((await f.handle(f.put(url.replace(epoch,'old')))).status,409);
 assert.equal((await f.handle(f.put(url,{authorization:'Bearer bad.bad.bad'}))).status,401);
 assert.equal((await f.handle(new Request(url))).status,401);
 assert.equal((await f.handle(f.put(url.replace('/inspection-1/','/other/')))).status,403);
 assert.equal((await f.handle(f.put(url.replace(a,b)))).status,403);
 assert.equal(f.storage(),0);
});
test('reject oversized, encoded and wrong hash before storage',async()=>{
 const f=fixture();
 assert.equal((await f.handle(f.put(url,{'content-length':String(MAX_MEDIA_BYTES+1)}))).status,413);
 assert.equal((await f.handle(f.put(url,{},Buffer.alloc(MAX_MEDIA_BYTES+1)))).status,413);
 assert.equal((await f.handle(f.put(url,{'content-encoding':'gzip'}))).status,415);
 assert.equal((await f.handle(f.put(url,{'x-content-sha256':'0'.repeat(64)}))).status,400);
 assert.equal(f.storage(),0);
});
