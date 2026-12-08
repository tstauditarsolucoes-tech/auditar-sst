import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createExternalPhotoObjectBridge} from './external-photo-object-bridge-v1.mjs';
const company='00000000-0000-4000-8000-000000000001',findingId='00000000-0000-4000-8000-000000000002',assetId='00000000-0000-4000-8000-000000000003';
const bytes=Buffer.from('ffd8ff0000000000000000000000ffd9','hex'),sha256=createHash('sha256').update(bytes).digest('hex');
const objectKey='companies/'+company+'/findings/'+findingId+'/external-photos/'+assetId+'/'+sha256+'.jpg';
const m={ok:true,companyId:company,findingId,assetId,sha256,size:bytes.length,objectKey};
const args={subject:'synthetic',company,findingId,assetId,confirmedNewDataSource:true};
function mock(options={}){
 let writes=0,records=0,stored;
 const transaction=async(subject,fn)=>fn(async(sql,p)=>{
  assert.equal(subject,args.subject);assert.deepEqual(p.slice(0,3),[company,findingId,assetId]);
  if(options.deny)throw Error('forbidden');
  const mode=p[3];if(mode==='reserve'&&options.quota)throw Error('quota');
  if(mode==='record_verified')records++;
  if(mode==='get')return {rows:[{result:{ok:true,findingId,assetId,sha256,base64:bytes.toString('base64')}}]};
  return {rows:[{result:{...m,...options.manifest,reserved:mode!=='metadata',verified:mode==='record_verified'}}]};
 });
 const storage={async put(o){writes++;assert.equal(o.bucket,'auditar-sst-homologacao');assert.equal(o.key,objectKey);assert.equal(o.ifNoneMatch,'*');assert.equal(o.contentType,'image/jpeg');stored=o.body;if(options.exists)throw {$metadata:{httpStatusCode:412}};},async get(){return options.bad?Buffer.from('wrong'):stored;}};
 return {transaction,storage,counts:()=>[writes,records]};
}
test('disabled or unconfirmed photo copy is refused',async()=>{const x=mock();await assert.rejects(createExternalPhotoObjectBridge(x)(args));await assert.rejects(createExternalPhotoObjectBridge({...x,enabled:true})({...args,confirmedNewDataSource:false}));assert.deepEqual(x.counts(),[0,0]);});
test('verified JPEG copy with idempotent conditional put',async()=>{for(const exists of [false,true]){const x=mock({exists});const r=await createExternalPhotoObjectBridge({...x,enabled:true})(args);assert.equal(r.shadowVerified,true);assert.deepEqual(x.counts(),[1,1]);}});
test('cross-scope, quota and denied photo cannot write',async()=>{for(const options of [{deny:true},{quota:true},{manifest:{objectKey:'foreign.jpg'}}]){const x=mock(options);await assert.rejects(createExternalPhotoObjectBridge({...x,enabled:true})(args));assert.deepEqual(x.counts(),[0,0]);}});
test('corrupt object is never marked verified',async()=>{const x=mock({bad:true});await assert.rejects(createExternalPhotoObjectBridge({...x,enabled:true})(args));assert.deepEqual(x.counts(),[1,0]);});
