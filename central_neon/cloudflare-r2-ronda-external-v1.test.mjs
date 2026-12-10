import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createCloudflareMediaBridges} from './cloudflare-r2-media-v1.mjs';
import {createR2PrivateMediaRoute,matchesR2QaMediaPath} from './cloudflare-r2-private-route-v1.mjs';
import {createR2ExternalReadRoute,matchesR2ExternalPath} from './cloudflare-r2-external-read-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',assetId='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',findingId='cccccccc-cccc-4ccc-8ccc-cccccccccccc',recordId='ronda-dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const png=Buffer.from([137,80,78,71,13,10,26,10,1,2,3]),pdf=Buffer.from('%PDF-1.4 synthetic report only'),jpg=Buffer.from([255,216,255,...Array(13).fill(0),255,217]);
const sha=b=>createHash('sha256').update(b).digest('hex');
const env={SST_ENVIRONMENT:'homologacao',SST_R2_MEDIA_HTTP_QA:'true',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_QA_COMPANY_ID:company,SST_R2_RONDA_QA:'true',SST_R2_EXTERNAL_QA:'true'};
const ronda={companyId:company,recordId,assetId,kind:'photo',mime:'image/png',size:png.length,sha256:sha(png),objectKey:'companies/'+company+'/ronda/'+recordId+'/photo/'+assetId+'/'+sha(png)};
const report={companyId:company,reportId:assetId,size:pdf.length,sha256:sha(pdf),objectKey:'companies/'+company+'/external-reports/'+assetId+'/'+sha(pdf)+'.pdf'};
const photo={companyId:company,findingId,assetId,size:jpg.length,sha256:sha(jpg),objectKey:'companies/'+company+'/findings/'+findingId+'/external-photos/'+assetId+'/'+sha(jpg)+'.jpg'};
const correction={companyId:company,findingId,correctionId:assetId,kind:'before',mime:'image/jpeg',size:jpg.length,sha256:sha(jpg),objectKey:'companies/'+company+'/findings/'+findingId+'/corrections/'+assetId+'/before/'+sha(jpg)+'.jpg'};
function fixture(){
 const objects=new Map(),verified=new Set(),reserved=new Set();let allowed=true,reads=0,afterRead=false;
 const binding={async put(k,b,o){if(objects.has(k))return null;objects.set(k,{key:k,size:b.length,bytes:Buffer.from(b),httpMetadata:o.httpMetadata});return {key:k,size:b.length};},async get(k){reads++;const o=objects.get(k);if(afterRead)allowed=false;return o?{...o,arrayBuffer:async()=>Uint8Array.from(o.bytes).buffer}:null;}};
 const transaction=async(subject,run)=>{assert.equal(subject,'staff');return run(async(sql,args)=>{
  if(!allowed)throw Error('forbidden');
  if(sql.includes('r2_shadow_receipt_v1')){
   assert.equal(args[0],company);const m={ronda,report,photo,correction}[args[1]],mode=args[6];assert.ok(m);
   if(mode==='reserve')reserved.add(m.objectKey);
   if(mode==='record_verified'){assert.ok(reserved.has(m.objectKey));verified.add(m.objectKey);}
   return {rows:[{result:{...m,ok:true,provider:'cloudflare-r2',reserved:reserved.has(m.objectKey),verified:verified.has(m.objectKey)}}]};
  }
  assert.ok(sql.includes('ronda_photo_get_v1'));
  return {rows:[{result:{meta:ronda,base64:png.toString('base64')}}]};
 });};
 const bridges=createCloudflareMediaBridges({env:{...env,SST_MEDIA:binding},transaction});
 return {bridges,objects,verified,reserved,reads:()=>reads,deny:()=>{allowed=false;},revokeAfterRead:()=>{afterRead=true;},seed(m,bytes,mime){objects.set(m.objectKey,{key:m.objectKey,size:bytes.length,bytes:Buffer.from(bytes),httpMetadata:{contentType:mime}});verified.add(m.objectKey);reserved.add(m.objectKey);}};
}
const args={subject:'staff',company,recordId,assetId,kind:'photo'};
test('Ronda R2 namespace, manifest, immutable retry and verified recovery',async()=>{
 const f=fixture();await assert.rejects(f.bridges.recoverRonda(args),/receipt/);assert.equal(f.reads(),0);
 for(let i=0;i<2;i++)assert.equal((await f.bridges.rondaPhoto({...args,confirmedNewDataSource:true})).shadowVerified,true);
 assert.equal(f.objects.size,1);assert.deepEqual((await f.bridges.recoverRonda(args)).bytes,png);
 f.revokeAfterRead();await assert.rejects(f.bridges.recoverRonda(args),/forbidden/);
});
test('external and correction recovery require exact verified receipt, bytes and permission',async()=>{
 const f=fixture();
 const cases=[['recoverExternalReport',{subject:'staff',company,reportId:assetId},report,pdf,'application/pdf'],['recoverExternalPhoto',{subject:'staff',company,findingId,assetId},photo,jpg,'image/jpeg'],['recoverCorrection',{subject:'staff',company,findingId,correctionId:assetId,kind:'before'},correction,jpg,'image/jpeg']];
 for(const [name,input,meta,b,mime] of cases){
  await assert.rejects(f.bridges[name](input),/receipt/);f.seed(meta,b,mime);
  assert.deepEqual((await f.bridges[name](input)).bytes,b);
  f.objects.get(meta.objectKey).bytes[0]=0;await assert.rejects(f.bridges[name](input),/integrity/);
 }
 f.deny();const reads=f.reads();await assert.rejects(f.bridges.recoverExternalReport(cases[0][1]),/forbidden/);assert.equal(f.reads(),reads);
});
test('Ronda HTTP uses original scope, no ACK before R2, and falls back only through primary',async()=>{
 const path='/api/v1/companies/'+company+'/media/photo/'+recordId+'/'+assetId,epoch='qa-epoch-1234567890';
 assert.equal(matchesR2QaMediaPath(path,{...env,SST_R2_RONDA_QA:'false'}),false);
 assert.equal(matchesR2QaMediaPath(path.replace('/photo/','/pdf/'),env),false);
 const f=fixture();let fail=true,writes=0;
 const route=createR2PrivateMediaRoute({env,verify:async()=> 'staff',transaction:()=>{},syncEpoch:epoch,makePrimary:()=>{throw Error('wrong primary');},makeRondaPrimary:()=>({async upload(){writes++;return {status:writes===1?201:200,data:{asset:ronda}};},async download(){return {status:200,bytes:png};}}),makeBridges:()=>fail?{rondaPhoto:async()=>{throw Error('R2 down');}}:f.bridges});
 const req=method=>new Request('https://qa.example'+path+'?epoch='+epoch,{method,headers:{authorization:'Bearer a.b.c','content-type':'image/png','x-content-sha256':ronda.sha256},...(method==='PUT'?{body:png}:{})});
 assert.equal((await route(req('PUT'))).status,503);fail=false;assert.equal((await route(req('PUT'))).status,200);assert.deepEqual(Buffer.from(await (await route(req('GET'))).arrayBuffer()),png);
});
test('external reads preserve original binary headers, and fallback on R2 denial',async()=>{
 const path='/api/v1/companies/'+company+'/external-reports/'+assetId+'/file',f=fixture();
 assert.equal(matchesR2ExternalPath(path,{...env,SST_R2_EXTERNAL_QA:'false'}),false);
 const route=createR2ExternalReadRoute({env,verify:async()=> 'staff',transaction:()=>{},makeBridges:()=>f.bridges});
 const req=()=>new Request('https://qa.example'+path,{headers:{authorization:'Bearer a.b.c'}});
 assert.equal(await route(req()),undefined);f.seed(report,pdf,'application/pdf');
 const res=await route(req());assert.equal(res.status,200);assert.equal(res.headers.get('content-type'),'application/octet-stream');assert.deepEqual(Buffer.from(await res.arrayBuffer()),pdf);
 f.deny();assert.equal(await route(req()),undefined);
});
