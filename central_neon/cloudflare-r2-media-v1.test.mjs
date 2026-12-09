import {test} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createR2BridgeStorage,createCloudflareMediaBridges} from './cloudflare-r2-media-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',report='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const body=Buffer.from('%PDF-1.4 synthetic QA only'),sha256=createHash('sha256').update(body).digest('hex');
const key='companies/'+company+'/external-reports/'+report+'/'+sha256+'.pdf',bucket='auditar-sst-homologacao';
function fake(){
 const objects=new Map();let writes=0;
 return {objects,get writes(){return writes;},async put(k,b,o){
  writes++;assert.equal(o.onlyIf.get('if-none-match'),'*');
  if(objects.has(k))return null;
  objects.set(k,{key:k,size:b.length,httpMetadata:o.httpMetadata,bytes:Buffer.from(b)});
  return {key:k,size:b.length};
 },async get(k){const obj=objects.get(k);return obj?{...obj,arrayBuffer:async()=>Uint8Array.from(obj.bytes).buffer}:null;}};
}
test('immutable private write and verified read',async()=>{
 const binding=fake(),storage=createR2BridgeStorage(binding),req={bucket,key,body,contentType:'application/pdf',ifNoneMatch:'*'};
 await storage.put(req);
 await assert.rejects(storage.put(req),e=>e.$metadata?.httpStatusCode===412);
 assert.deepEqual(await storage.get({bucket,key,maxBytes:body.length}),body);
 assert.equal(binding.objects.get(key).httpMetadata.cacheControl,'private, no-store');
});
test('reject wrong scope, content, overwrite and corrupt read',async()=>{
 const binding=fake(),storage=createR2BridgeStorage(binding),req={bucket,key,body,contentType:'application/pdf',ifNoneMatch:'*'};
 for(const bad of [{bucket:'other'},{key:'../private'},{body:Buffer.from('wrong')},{contentType:'text/html'},{ifNoneMatch:undefined}])await assert.rejects(storage.put({...req,...bad}));
 assert.equal(binding.writes,0);
 await storage.put(req);
 await assert.rejects(storage.get({bucket,key,maxBytes:body.length+1}));
 binding.objects.get(key).bytes[0]=0;
 await assert.rejects(storage.get({bucket,key,maxBytes:body.length}),/integrity/);
});
test('QA flag and original report bridge',async()=>{
 const binding=fake();let calls=0;
 const manifest={ok:true,companyId:company,reportId:report,sha256,size:body.length,objectKey:key};
 const transaction=async(subject,run)=>{
  assert.equal(subject,'qa-admin');calls++;
  return run(async(sql,args)=>{
   assert.equal(args[0],company);if(!sql.includes('r2_shadow_receipt_v1'))assert.equal(args[1],report);
   let result;
   if(sql.includes('r2_shadow_receipt_v1')){
    assert.deepEqual(args.slice(0,6),[company,'report',null,report,null,null]);
    result={...manifest,provider:'cloudflare-r2',reserved:args[6]!=='metadata',verified:args[6]==='record_verified'};
   }
   else if(sql.includes('external_report_v1'))result={ok:true,id:report,sha256,base64:body.toString('base64')};
   else throw Error('unexpected query');
   return {rows:[{result}]};
  });
 };
 assert.throws(()=>createCloudflareMediaBridges({env:{SST_ENVIRONMENT:'production',SST_R2_SHADOW_ENABLED:'true',SST_MEDIA:binding},transaction}));
 assert.throws(()=>createCloudflareMediaBridges({env:{SST_ENVIRONMENT:'homologacao',SST_MEDIA:binding},transaction}));
 assert.throws(()=>createCloudflareMediaBridges({env:{SST_ENVIRONMENT:'homologacao',SST_R2_SHADOW_ENABLED:'true',SST_MEDIA:binding},transaction}));
 const bridges=createCloudflareMediaBridges({env:{SST_ENVIRONMENT:'homologacao',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_MEDIA:binding},transaction});
 const input={subject:'qa-admin',company,reportId:report,confirmedNewDataSource:true};
 await assert.rejects(bridges.externalReport({...input,confirmedNewDataSource:false}));
 assert.equal(calls,0);assert.equal(binding.writes,0);
 assert.equal((await bridges.externalReport(input)).shadowVerified,true);
 assert.deepEqual(await createR2BridgeStorage(binding).get({bucket,key,maxBytes:body.length}),body);
});
