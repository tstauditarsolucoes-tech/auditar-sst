import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {privateMediaService,MAX_MEDIA_BYTES} from './private-media.mjs';
const a='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const b='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const scope={companyId:a,recordId:'vistoria-1',kind:'pdf',assetId:b};
const bytes=Buffer.from('%PDF-1.7\\nQA only');
const sum=x=>createHash('sha256').update(x).digest('hex');
function fixture(){
 const map=new Map();let calls=0,revoked=false;
 const service=privateMediaService({
  authorize:async q=>!revoked&&q.subject==='tech1'&&q.companyId===a&&q.recordId==='vistoria-1',
  storage:{putIfAbsent:async(k,v)=>{calls++;if(map.has(k))return 'exists';map.set(k,v);return 'created';},
   get:async k=>{calls++;return map.get(k);}}
 });
 const upload=(o={})=>service.upload({subject:'tech1',scope,mime:'application/pdf',bytes,checksum:sum(bytes),...o});
 return {map,service,upload,calls:()=>calls,revoke:()=>{revoked=true;}};
}
test('private PDF upload, retry and authenticated download',async()=>{
 const f=fixture();
 const first=await f.upload();assert.equal(first.status,201);
 assert.equal(first.data.asset.sha256,sum(bytes));assert.equal(first.data.asset.url,undefined);
 assert.equal((await f.upload()).status,200);assert.equal(f.map.size,1);
 const r=await f.service.download({subject:'tech1',scope});
 assert.equal(r.status,200);assert.deepEqual(r.bytes,bytes);
 assert.equal(r.headers['Cache-Control'],'private, no-store');
 assert.equal(r.headers['X-Content-SHA256'],sum(bytes));
 assert.match(r.headers['Content-Disposition'],/^attachment/);
});
test('cross-company, foreign record and revoked access do not reach storage',async()=>{
 const f=fixture();await f.upload();const n=f.calls();
 for(const s of [{...scope,companyId:b},{...scope,recordId:'other-record'}]){
  assert.equal((await f.upload({scope:s})).status,403);
  assert.equal((await f.service.download({subject:'tech1',scope:s})).status,403);
 }
 assert.equal((await f.service.download({subject:'other',scope})).status,403);
 f.revoke();assert.equal((await f.service.download({subject:'tech1',scope})).status,403);
 assert.equal(f.calls(),n);
});
test('type, size, digest, path and immutable ID guards',async()=>{
 const f=fixture();
 assert.equal((await f.upload({checksum:'0'.repeat(64)})).status,400);
 assert.equal((await f.upload({mime:'text/html'})).status,400);
 assert.equal((await f.upload({scope:{...scope,kind:'signature'}})).status,400);
 assert.equal((await f.upload({scope:{...scope,recordId:'../private'}})).status,400);
 assert.equal((await f.upload({bytes:Buffer.alloc(MAX_MEDIA_BYTES+1)})).status,413);
 const bad=Buffer.from('<html>not a pdf');assert.equal((await f.upload({bytes:bad,checksum:sum(bad)})).status,400);
 await f.upload();
 const different=Buffer.from('%PDF-1.7 different');
 assert.equal((await f.upload({bytes:different,checksum:sum(different)})).status,409);
 assert.equal(f.map.size,1);
});
test('corruption is rejected on read and retry',async()=>{
 const f=fixture();await f.upload();
 f.map.values().next().value.bytes[5]=0;
 assert.equal((await f.service.download({subject:'tech1',scope})).status,503);
 assert.equal((await f.upload()).status,503);
});
test('photo and signature types allowed only with matching magic bytes',async()=>{
 const f=fixture();const png=Buffer.from([137,80,78,71,13,10,26,10,0]);
 for(const kind of ['photo','signature']){
  assert.equal((await f.upload({scope:{...scope,kind},bytes:png,mime:'image/png',checksum:sum(png)})).status,201);
 }
 assert.equal(f.map.size,2);
});
test('storage failures return generic error, not sensitive internals',async()=>{
 const s=privateMediaService({authorize:async()=>true,storage:{
  putIfAbsent:async()=>{throw Error('private storage location');},get:async()=>{throw Error('secret');}
 }});
 const r=await s.upload({subject:'tech1',scope,mime:'application/pdf',bytes,checksum:sum(bytes)});
 assert.equal(r.status,503);assert.equal(r.data.error,'media_unavailable');
 assert.equal((await s.download({subject:'tech1',scope})).status,503);
});
