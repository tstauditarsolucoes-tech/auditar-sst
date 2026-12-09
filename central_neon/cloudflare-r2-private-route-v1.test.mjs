import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createR2PrivateMediaRoute,matchesR2QaMediaPath} from './cloudflare-r2-private-route-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',assetId='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',recordId='inspection-new',kind='signature',mime='image/png';
const bytes=Buffer.from([137,80,78,71,13,10,26,10,1,2,3]),sha256=createHash('sha256').update(bytes).digest('hex'),meta={companyId:company,recordId,assetId,kind,mime,size:bytes.length,sha256};
const env={SST_ENVIRONMENT:'homologacao',SST_R2_MEDIA_HTTP_QA:'true',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_QA_COMPANY_ID:company};
const epoch='qa-epoch-1234567890',path='/api/v1/companies/'+company+'/media/'+kind+'/'+recordId+'/'+assetId;
const request=(method='GET',p=path,auth='Bearer a.b.c',e=epoch)=>new Request('https://qa.example'+p+'?epoch='+e,{method,headers:{authorization:auth,'content-type':mime,'x-content-sha256':sha256},...(method==='PUT'?{body:bytes}:{})});
function fixture(overrides={}){
 let stored=false,copies=0,downloads=0,recovery=0,blocked=false,r2fail=false;
 const makePrimary=({subject,scope})=>{
  assert.equal(subject,'verified');assert.deepEqual(scope,{companyId:company,recordId,kind,assetId});
  return {async upload(){if(blocked)return {status:403,data:{ok:false}};const status=stored?200:201;stored=true;return {status,data:{ok:true,asset:meta}};},
   async download(){downloads++;return blocked?{status:403,data:{ok:false}}:{status:200,bytes,headers:{'Content-Type':mime}};}};
 };
 const makeBridges=()=>({async internalMedia(args){copies++;assert.equal(args.subject,'verified');assert.equal(args.confirmedNewDataSource,true);if(r2fail)throw Error('unavailable');return {shadowVerified:true,...meta};},
  async recoverInternal(){recovery++;if(r2fail||blocked)throw Error('R2 unavailable');return {bytes,meta};}});
 const handle=createR2PrivateMediaRoute({env,verify:async token=>token==='a.b.c'?'verified':null,transaction:()=>{},syncEpoch:epoch,makePrimary,makeBridges,...overrides});
 return {handle,stats:()=>({stored,copies,downloads,recovery}),fail(){r2fail=true;},restore(){r2fail=false;},block(){blocked=true;}};
}
test('original binary path is explicitly QA scoped; disabled defaults unchanged',async()=>{
 for(const e of [{...env,SST_R2_MEDIA_HTTP_QA:'false'},{...env,SST_R2_SHADOW_ENABLED:'false'},{...env,SST_ENVIRONMENT:'production'},{...env,SST_R2_QA_COMPANY_ID:'other'}]){
  assert.equal(matchesR2QaMediaPath(path,e),false);
  assert.equal(await fixture({env:e}).handle(request()),undefined);
 }
 assert.equal(matchesR2QaMediaPath(path.replace(recordId,'ronda-1'),env),false);
 const f=fixture();assert.equal((await f.handle(request('PUT',path,'bad'))).status,401);
 assert.equal((await f.handle(request('PUT',path,'Bearer a.b.c','bad'))).status,409);
 assert.equal(f.stats().copies,0);
});
test('R2 failure leaves original intact but no ACK until idempotent verified retry',async()=>{
 const f=fixture();f.fail();assert.equal((await f.handle(request('PUT'))).status,503);assert.equal(f.stats().stored,true);
 f.restore();assert.equal((await f.handle(request('PUT'))).status,200);assert.equal(f.stats().copies,2);
 const res=await f.handle(request());assert.equal(res.status,200);assert.equal(res.headers.get('x-content-sha256'),sha256);assert.deepEqual(Buffer.from(await res.arrayBuffer()),bytes);
 assert.equal(f.stats().downloads,0);
});
test('authorized original fallback; revoked user receives no bytes and no new copies',async()=>{
 const f=fixture();f.fail();const res=await f.handle(request());assert.equal(res.status,200);assert.deepEqual(Buffer.from(await res.arrayBuffer()),bytes);
 f.block();assert.equal((await f.handle(request())).status,403);assert.equal((await f.handle(request('PUT'))).status,403);assert.equal(f.stats().copies,0);
});
