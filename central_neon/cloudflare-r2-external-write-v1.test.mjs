import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createR2ExternalWriteRoute,matchesR2ExternalPath} from './cloudflare-r2-external-read-v1.mjs';
import {createExternalReportsRouter} from './external-reports-router.mjs';
import {createExternalPhotosRouter} from './external-photos-router.mjs';
import {createCloudflareMediaBridges} from './cloudflare-r2-media-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',finding='cccccccc-cccc-4ccc-8ccc-cccccccccccc';
const pdf=Buffer.from('%PDF-1.4 synthetic external document'),jpg=Buffer.from([255,216,255,...Array(13).fill(0),255,217]);
const sha=b=>createHash('sha256').update(b).digest('hex');
const paths={report:'/api/v1/companies/'+company+'/external-reports/'+id,photo:'/api/v1/companies/'+company+'/findings/'+finding+'/external-photos/'+id};
const env={SST_ENVIRONMENT:'homologacao',SST_R2_MEDIA_HTTP_QA:'true',SST_R2_EXTERNAL_QA:'true',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_QA_COMPANY_ID:company};
function fixture(){
 const objects=new Map(),records=new Map(),receipts=new Map();let blocked=false,fail=false,published=false,copies=0,primaryCalls=0;
 const scope=f=>f==='report'?{companyId:company,reportId:id}:{companyId:company,findingId:finding,assetId:id};
 const meta=f=>{const b=records.get(f);assert.ok(b);return {ok:true,...scope(f),sha256:sha(b),size:b.length,objectKey:f==='report'?'companies/'+company+'/external-reports/'+id+'/'+sha(b)+'.pdf':'companies/'+company+'/findings/'+finding+'/external-photos/'+id+'/'+sha(b)+'.jpg'};};
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{
  if(blocked||subject!=='staff'){const e=Error('forbidden');e.code='42501';throw e;}
  assert.equal(args[0],company);
  if(sql.includes('r2_shadow_receipt_v1')){
   const f=args[1],mode=args[6],m=meta(f);
   if(f==='report'&&published&&mode!=='recover')throw Error('draft required');
   if(mode==='reserve')receipts.set(f,false);
   if(mode==='record_verified'){assert.ok(receipts.has(f));receipts.set(f,true);}
   return {rows:[{result:{...m,provider:'cloudflare-r2',reserved:receipts.has(f),verified:receipts.get(f)===true}}]};
  }
  const f=sql.includes('external_report_v1')?'report':'photo',mode=f==='report'?args[2]:args[3];
  if(mode==='upload'){
   primaryCalls++;
   const p=JSON.parse(args.at(-1));
   const b=Buffer.from(p.base64,'base64');
   const prev=records.get(f);
   if(prev&&!prev.equals(b)){const e=Error('conflict');e.code='23514';throw e;}
   records.set(f,b);
   return {rows:[{result:{ok:true,...(f==='report'?{id,status:published?'published':'draft'}:{findingId:finding,assetId:id}),sha256:sha(b)}}]};
  }
  if(mode==='file'||mode==='get'){const b=records.get(f);return {rows:[{result:{ok:true,...(f==='report'?{id}:{findingId:finding,assetId:id}),sha256:sha(b),base64:b.toString('base64')}}]};}
  throw Error('unexpected SQL');
 });
 const binding={async put(k,b,o){copies++;if(fail)throw Error('R2 offline');if(objects.has(k))return null;objects.set(k,{key:k,size:b.length,bytes:Buffer.from(b),httpMetadata:o.httpMetadata});return {key:k,size:b.length};},async get(k){if(fail)throw Error('R2 offline');const o=objects.get(k);return o?{...o,arrayBuffer:async()=>Uint8Array.from(o.bytes).buffer}:null;}};
 const verify=async t=>t==='a.b.c'?'staff':null;
 const reportRouter=createExternalReportsRouter({verify,transaction}),photoRouter=createExternalPhotosRouter({verify,transaction});
 const route=createR2ExternalWriteRoute({env:{...env,SST_MEDIA:binding},verify,transaction,reportRouter,photoRouter});
 const req=(f,{token='Bearer a.b.c',path=paths[f],bytes=f==='report'?pdf:jpg}={})=>new Request('https://qa.example'+path,{method:'PUT',headers:{authorization:token,'content-type':'application/json'},body:JSON.stringify(f==='report'?{filename:'qa.pdf',base64:bytes.toString('base64')}:{base64:bytes.toString('base64'),sourcePage:1,confirmedSource:true,reviewedForPrivacy:true})});
 return {route,req,objects,records,receipts,meta,deny:()=>{blocked=true;},fail:()=>{fail=true;},restore:()=>{fail=false;},publish:()=>{published=true;},stats:()=>({copies,primaryCalls})};
}
test('external uploads use existing staff route and keep original response after verified R2 copy',async()=>{
 const f=fixture();
 for(const family of ['report','photo']){
  f.fail();const failed=await f.route(f.req(family));assert.equal(failed.status,503);assert.equal((await failed.json()).error,'media_replication_pending');assert.ok(f.records.has(family));
  f.restore();const ok=await f.route(f.req(family));assert.equal(ok.status,200);assert.equal((await ok.json()).sha256,f.meta(family).sha256);assert.equal(f.receipts.get(family),true);
  assert.equal((await f.route(f.req(family))).status,200);
 }
 assert.equal(f.objects.size,2);
});
test('no R2 write on invalid token, denied staff, conflicting bytes or out-of-scope routes',async()=>{
 const f=fixture();
 assert.equal((await f.route(f.req('report',{token:'invalid'}))).status,401);assert.equal(f.stats().copies,0);
 assert.equal(await f.route(f.req('report',{path:paths.report.replace(company,id)})),undefined);
 assert.equal(await f.route(f.req('photo',{path:paths.photo+'/share'})),undefined);
 assert.equal(matchesR2ExternalPath(paths.report,env,'GET'),false);
 assert.equal(matchesR2ExternalPath(paths.report,env,'PUT'),true);
 assert.equal(matchesR2ExternalPath(paths.photo,env,'POST'),false);
 assert.equal((await f.route(f.req('report'))).status,200);
 const prev=f.stats().copies;
 assert.equal((await f.route(f.req('report',{bytes:Buffer.from('%PDF-1.4 other bytes synthetic')}))).status,409);assert.equal(f.stats().copies,prev);
 f.deny();assert.equal((await f.route(f.req('photo'))).status,403);assert.equal(f.stats().copies,prev);
});
test('published report retry uses previously verified R2 and never backfills unverified historical draft',async()=>{
 const f=fixture();await f.route(f.req('report'));f.publish();const prev=f.stats().copies;
 assert.equal((await f.route(f.req('report'))).status,200);assert.equal(f.stats().copies,prev);
 f.objects.clear();assert.equal((await f.route(f.req('report'))).status,503);assert.equal(f.stats().copies,prev);
});
