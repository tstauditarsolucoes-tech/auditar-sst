import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createProductionR2} from './r2-production.mjs';
import {createR2BridgeStorage} from '../central_neon/cloudflare-r2-media-v1.mjs';
import {createProductionMediaRoute} from './production-media-runtime.mjs';
import {APP,ORIGIN,BRANCH,EPOCH,AUTH_BASE} from './config.mjs';
const env={FLY_APP_NAME:APP,SST_ENVIRONMENT:'producao',NEON_BRANCH_ID:BRANCH,SST_NATIVE_ENABLED:'false',SST_SYNC_EPOCH:EPOCH,SST_AUTH_BASE_URL:AUTH_BASE,SST_AUTH_JWKS_URL:AUTH_BASE+'/.well-known/jwks.json',SST_AUTH_ORIGIN:ORIGIN,SST_R2_PROD_ACCESS_KEY_ID:'1'.repeat(32),SST_R2_PROD_TOKEN:'synthetic-only-'+ 'x'.repeat(36)};
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',asset='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',record='audit-1';
const bytes=Buffer.from('%PDF-1.4 synthetic test only'),digest=createHash('sha256').update(bytes).digest('hex');
const key='companies/'+company+'/inspections/'+record+'/pdf/'+asset+'/'+digest,bucket='auditar-sst-prod-media';
function fake(){
 const objects=new Map();let calls=0;
 return {objects,get calls(){return calls;},async fetcher(url,opt){
  calls++;
  assert.ok(url.startsWith('https://ea1bb9956bb1415b95f33aee8927c8dc.r2.cloudflarestorage.com/auditar-sst-prod-media/'));
  assert.equal(opt.redirect,'error');assert.match(opt.headers.authorization,/SignedHeaders=.*x-amz-content-sha256.*Signature=[a-f0-9]{64}$/);
  if(opt.method==='PUT'){
   assert.equal(opt.headers['if-none-match'],'*');assert.equal(opt.headers['cache-control'],'private, no-store');
   if(objects.has(url))return new Response(null,{status:412});
   objects.set(url,{data:Buffer.from(opt.body),type:opt.headers['content-type']});return new Response(null,{status:200});
  }
  const x=objects.get(url);
  return x?new Response(x.data,{headers:{'content-type':x.type,'content-length':String(x.data.length)}}):new Response(null,{status:404});
 }};
}
test('exact production bucket, immutable R2 write, hash and private read',async()=>{
 const f=fake(),r=createProductionR2({env,fetcher:f.fetcher}),s=createR2BridgeStorage(r.binding,bucket);
 assert.equal(await r.probe(),'blocked');
 assert.deepEqual(await r.verifyConnection(),{ok:true,write:true,read:true,immutable:true});
 assert.equal(await r.probe(),'ready');
 await s.put({bucket,key,body:bytes,contentType:'application/pdf',ifNoneMatch:'*'});
 await assert.rejects(s.put({bucket,key,body:bytes,contentType:'application/pdf',ifNoneMatch:'*'}),e=>e.$metadata?.httpStatusCode===412);
 assert.deepEqual(await s.get({bucket,key,maxBytes:bytes.length,expectedContentType:'application/pdf'}),bytes);
 const n=f.calls;
 await assert.rejects(s.get({bucket:'auditar-sst-homologacao',key,maxBytes:bytes.length}));
 await assert.rejects(r.binding.get('../qa'));
 await assert.rejects(r.binding.get('diagnostics/connection-check-20261222.txt'));
 await assert.rejects(s.put({bucket,key,body:Buffer.from('corrupt'),contentType:'application/pdf',ifNoneMatch:'*'}));
 assert.equal(f.calls,n);
 for(const edit of [{FLY_APP_NAME:'auditar-sst-qa'},{SST_ENVIRONMENT:'homologacao'},{SST_R2_PROD_TOKEN:''},{NEON_BRANCH_ID:'br-other'}])assert.throws(()=>createProductionR2({env:{...env,...edit}}));
});
test('reject corrupt, too large and mismatched storage response',async()=>{
 const f=fake(),r=createProductionR2({env,fetcher:f.fetcher}),s=createR2BridgeStorage(r.binding,bucket);
 await s.put({bucket,key,body:bytes,contentType:'application/pdf',ifNoneMatch:'*'});
 const x=[...f.objects.values()][0];x.data[0]=0;
 await assert.rejects(s.get({bucket,key,maxBytes:bytes.length,expectedContentType:'application/pdf'}),/integrity/);
 x.data=Buffer.alloc(3145729);
 await assert.rejects(s.get({bucket,key,maxBytes:bytes.length,expectedContentType:'application/pdf'}),/size/);
});
test('original media route requires JWT and matching epoch, only acknowledges verified receipts',async()=>{
 let copied=0,written=0,broken=false;
 const meta={companyId:company,recordId:record,kind:'pdf',assetId:asset,sha256:digest,size:bytes.length,mime:'application/pdf'};
 const config={env:{...env,SST_MEDIA_PRIVATE_CANDIDATE:'true'},verify:async t=>t==='a.b.c'?'verified-user':null,transaction:async()=>{},binding:{},
 makePrimary:()=>({upload:async()=>{written++;return{status:201,data:{ok:true,asset:meta}}}}),
 makeBridges:()=>({internalMedia:async()=>{copied++;if(broken)throw Error('R2 down');return {...meta,shadowVerified:true};},recoverInternal:async()=>{if(broken)throw Error('R2 down');return{bytes,meta};}})};
 assert.throws(()=>createProductionMediaRoute({...config,env}));
 const h=createProductionMediaRoute(config),url=ORIGIN+'/api/v1/companies/'+company+'/media/pdf/'+record+'/'+asset+'?epoch='+EPOCH;
 const put=(u=url,token='a.b.c')=>new Request(u,{method:'PUT',headers:{authorization:'Bearer '+token,'Content-Type':'application/pdf','X-Content-SHA256':digest},body:bytes});
 assert.equal((await h(put(url,'x.y.z'))).status,401);assert.equal((await h(put(url.replace(EPOCH,'old-epoch')))).status,409);
 assert.equal(copied,0);assert.equal(written,0);
 assert.equal((await h(put())).status,201);assert.equal(copied,1);
 const res=await h(new Request(url,{headers:{authorization:'Bearer a.b.c'}}));assert.equal(res.status,200);assert.deepEqual(Buffer.from(await res.arrayBuffer()),bytes);assert.equal(res.headers.get('x-content-sha256'),digest);
 broken=true;
 assert.equal((await h(put())).status,503);assert.equal((await h(new Request(url,{headers:{authorization:'Bearer a.b.c'}}))).status,503);
});

test('chunked reads remain bounded and verify the exact bytes',async()=>{
 const f=fake();
 const r=createProductionR2({env,fetcher:async(url,opt)=>{
  const res=await f.fetcher(url,opt);
  if(opt.method==='GET'&&res.ok){assert.equal(opt.headers['accept-encoding'],'identity');
   return new Response(res.body,{status:200,headers:{'content-type':res.headers.get('content-type'),'transfer-encoding':'chunked'}});
  }
  return res;
 }});
 assert.deepEqual(await r.verifyConnection(),{ok:true,write:true,read:true,immutable:true});
 assert.equal(await r.probe(),'ready');
});

test('technical document images use their own key shape with the exact hash and extension',async()=>{
 const f=fake(),r=createProductionR2({env,fetcher:f.fetcher});
 const owner='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
 const png=Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),Buffer.alloc(200,7)]),h=createHash('sha256').update(png).digest('hex');
 const ok='companies/'+company+'/technical-documents/'+owner+'/'+h+'.png';
 const put=(key,body,type)=>r.binding.put(key,body,{onlyIf:new Headers({'If-None-Match':'*'}),httpMetadata:{contentType:type,cacheControl:'private, no-store'}});
 assert.deepEqual(await put(ok,png,'image/png'),{key:ok,size:png.length});
 assert.equal(await put(ok,png,'image/png'),null);
 const read=await r.binding.get(ok);assert.deepEqual(Buffer.from(await read.arrayBuffer()),png);
 for(const [key,type] of [[ok.replace('.png','.jpg'),'image/png'],[ok,'image/jpeg'],[ok.replace('.png',''),'image/png'],[ok.replace(h,'0'.repeat(64)),'image/png'],
  ['companies/'+company+'/technical-documents/not-an-owner/'+h+'.png','image/png'],[ok+'.png','image/png'],[ok.replace('.png','.pdf'),'application/pdf']])
  await assert.rejects(put(key,png,type),/invalid_media_write/,key);
});
