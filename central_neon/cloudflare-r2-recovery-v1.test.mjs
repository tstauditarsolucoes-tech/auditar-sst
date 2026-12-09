import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import probe from './cloudflare-r2-live-probe-v1.mjs';
import {createCloudflareMediaBridges,createR2BridgeStorage} from './cloudflare-r2-media-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',assetId='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',recordId='inspection-new';
const kind='signature',mime='image/png',body=Buffer.from([137,80,78,71,13,10,26,10,1,2,3]),sha256=createHash('sha256').update(body).digest('hex');
const key='companies/'+company+'/inspections/'+recordId+'/'+kind+'/'+assetId+'/'+sha256,bucket='auditar-sst-homologacao';
const scope={company,recordId,assetId,kind},input={...scope,subject:'verified-staff'};
function fake(){
 const objects=new Map();let reads=0;
 return {objects,get reads(){return reads;},async put(k,b,o){
  if(objects.has(k))return null;
  objects.set(k,{key:k,size:b.length,httpMetadata:o.httpMetadata,bytes:Buffer.from(b)});
  return {key:k,size:b.length};
 },async get(k){reads++;const o=objects.get(k);return o?{...o,arrayBuffer:async()=>Uint8Array.from(o.bytes).buffer}:null;}};
}
function fixture(){
 const binding=fake();let verified=false,denied=false,revokedAfterRead=false,checks=0;
 const meta={ok:true,companyId:company,recordId,assetId,kind,mime,size:body.length,sha256,objectKey:key,provider:'cloudflare-r2'};
 const transaction=async(subject,run)=>{
  assert.equal(subject,'verified-staff');
  return run(async(sql,args)=>{
   if(denied)throw Error('forbidden');
   let result;
   if(sql.includes('r2_shadow_receipt_v1')){
    assert.deepEqual(args.slice(0,6),[company,'internal',recordId,assetId,null,kind]);
    if(args[6]==='metadata'){checks++;if(revokedAfterRead&&checks>1)throw Error('revoked');}
    if(args[6]==='record_verified')verified=true;
    result={...meta,reserved:verified||args[6]==='reserve',verified};
   }else if(sql.includes('private_media_get_v1'))result={meta,base64:body.toString('base64')};
   else throw Error('unexpected query');
   return {rows:[{result}]};
  });
 };
 return {binding,bridges:createCloudflareMediaBridges({env:{SST_ENVIRONMENT:'homologacao',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_MEDIA:binding},transaction}),deny(){denied=true;},revoke(){checks=0;revokedAfterRead=true;}};
}
test('signature shadow copy and scoped recovery; no overwrite',async()=>{
 const f=fixture();
 await assert.rejects(f.bridges.recoverInternal(input),/receipt/);
 assert.equal(f.binding.reads,0);
 assert.equal((await f.bridges.internalMedia({...input,confirmedNewDataSource:true})).shadowVerified,true);
 assert.equal((await f.bridges.internalMedia({...input,confirmedNewDataSource:true})).shadowVerified,true);
 assert.equal(f.binding.objects.size,1);
 assert.deepEqual((await f.bridges.recoverInternal(input)).bytes,body);
 f.deny();const reads=f.binding.reads;
 await assert.rejects(f.bridges.recoverInternal(input),/forbidden/);
 assert.equal(f.binding.reads,reads);
});
test('revocation after read prevents returning signature bytes',async()=>{
 const f=fixture();await f.bridges.internalMedia({...input,confirmedNewDataSource:true});f.revoke();
 await assert.rejects(f.bridges.recoverInternal(input),/revoked/);
});
test('recover rejects missing, corrupted or wrong-MIME signature',async()=>{
 const f=fixture();await f.bridges.internalMedia({...input,confirmedNewDataSource:true});
 const o=f.binding.objects.get(key);
 o.httpMetadata.contentType='image/jpeg';
 await assert.rejects(f.bridges.recoverInternal(input),/metadata/);
 o.httpMetadata.contentType=mime;o.bytes[0]=0;
 await assert.rejects(f.bridges.recoverInternal(input),/integrity/);
 f.binding.objects.delete(key);
 await assert.rejects(f.bridges.recoverInternal(input),/metadata/);
});
test('signature key rejects WebP; expiration fails closed',async()=>{
 const storage=createR2BridgeStorage(fake());
 await assert.rejects(storage.put({bucket,key,body,contentType:'image/webp',ifNoneMatch:'*'}));
 for(const expires of [undefined,'invalid','Infinity','0']){
  const r=await probe.fetch(new Request('https://qa.invalid/api/qa/r2-binding'),{SST_QA_ENABLED:'true',SST_QA_EXPIRES:expires});
  assert.equal(r.status,410);
 }
});
