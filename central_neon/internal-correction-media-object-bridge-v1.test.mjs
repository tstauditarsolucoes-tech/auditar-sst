import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createInternalMediaObjectBridge} from './internal-correction-media-object-bridge-v1.mjs';
const company='00000000-0000-4000-8000-000000000001',assetId='00000000-0000-4000-8000-000000000002',findingId='00000000-0000-4000-8000-000000000003',correctionId='00000000-0000-4000-8000-000000000004';
const jpeg=Buffer.concat([Buffer.from('ffd8ff','hex'),Buffer.alloc(100),Buffer.from('ffd9','hex')]);
const pdf=Buffer.from('%PDF-1.4\nsynthetic test only\n%%EOF');
function fixture(kind,options={}){
 const correction=['before','after'].includes(kind),bytes=kind==='pdf'?pdf:jpeg,mime=kind==='pdf'?'application/pdf':'image/jpeg',sha256=createHash('sha256').update(bytes).digest('hex');
 const scope=correction?{companyId:company,findingId,correctionId,kind}:{companyId:company,recordId:'inspection-qa',kind,assetId};
 const key=correction?'companies/'+company+'/findings/'+findingId+'/corrections/'+correctionId+'/'+kind+'/'+sha256+'.jpg':'companies/'+company+'/inspections/inspection-qa/'+kind+'/'+assetId+'/'+sha256;
 const m={...scope,ok:true,sha256,mime,size:bytes.length,objectKey:key};
 const args={subject:'qa',company,kind,confirmedNewDataSource:true,...(correction?{findingId,correctionId}:{recordId:'inspection-qa',assetId})};
 let puts=0,verified=0,stored;
 const transaction=async(subject,fn)=>fn(async(sql,p)=>{
  assert.equal(subject,'qa');assert.equal(p[0],company);
  if(options.denied)throw Error('forbidden');
  if(sql.includes('private_media_get_v1'))return {rows:[{result:{meta:m,base64:bytes.toString('base64').replace(/.{76}/g,'$&\n')}}]};
  if(sql.includes('finding_correction_evidence_v1'))return {rows:[{result:{...m,base64:bytes.toString('base64')}}]};
  const mode=p[4];if(mode==='reserve'&&options.quota)throw Error('quota');
  if(mode==='record_verified')verified++;
  return {rows:[{result:{...m,...options.manifest,reserved:mode!=='metadata',verified:mode==='record_verified'}}]};
 });
 const storage={async put(o){puts++;assert.equal(o.bucket,'auditar-sst-homologacao');assert.equal(o.key,key);assert.equal(o.ifNoneMatch,'*');assert.equal(o.contentType,mime);stored=o.body;},async get(){return options.bad?Buffer.from('wrong'):stored;}};
 return {transaction,storage,args,counts:()=>[puts,verified]};
}
test('all supported kinds preserve exact scope and verify bytes',async()=>{for(const kind of ['photo','pdf','before','after']){const x=fixture(kind);const r=await createInternalMediaObjectBridge({...x,enabled:true})(x.args);assert.equal(r.shadowVerified,true);assert.deepEqual(x.counts(),[1,1]);}});
test('disabled, unconfirmed and signature are refused',async()=>{const x=fixture('photo');await assert.rejects(createInternalMediaObjectBridge(x)(x.args));await assert.rejects(createInternalMediaObjectBridge({...x,enabled:true})({...x.args,confirmedNewDataSource:false}));await assert.rejects(createInternalMediaObjectBridge({...x,enabled:true})({...x.args,kind:'signature'}));assert.deepEqual(x.counts(),[0,0]);});
test('cross-scope, denied and quota failure never upload',async()=>{for(const o of [{denied:true},{quota:true},{manifest:{objectKey:'foreign'}}]){const x=fixture('after',o);await assert.rejects(createInternalMediaObjectBridge({...x,enabled:true})(x.args));assert.deepEqual(x.counts(),[0,0]);}});
test('wrong stored hash never registers verification',async()=>{const x=fixture('before',{bad:true});await assert.rejects(createInternalMediaObjectBridge({...x,enabled:true})(x.args));assert.deepEqual(x.counts(),[1,0]);});
