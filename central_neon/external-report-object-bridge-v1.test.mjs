import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createExternalReportObjectBridge} from './external-report-object-bridge-v1.mjs';
const company='00000000-0000-4000-8000-000000000001',reportId='00000000-0000-4000-8000-000000000002',bytes=Buffer.from('%PDF-1.4\nsynthetic only\n%%EOF');
const sha256=createHash('sha256').update(bytes).digest('hex'),objectKey='companies/'+company+'/external-reports/'+reportId+'/'+sha256+'.pdf';
const m={ok:true,companyId:company,reportId,sha256,size:bytes.length,objectKey};
const args={subject:'synthetic',company,reportId,confirmedNewDataSource:true};
const mock=(options={})=>{
 let writes=0,records=0,stored;
 const transaction=async(subject,fn)=>fn(async(sql,p)=>{
  assert.equal(subject,args.subject);assert.equal(p[0],company);assert.equal(p[1],reportId);
  if(options.deny)throw Error('forbidden');
  if(sql.includes('reserve_external_report_object_v1')){assert.equal(p[2],sha256);assert.equal(p[3],bytes.length);if(options.quota)throw Error('quota');return {rows:[{result:{...m,reserved:true}}]};}
  if(p[2]==='record_verified'){records++;assert.equal(p[3],sha256);assert.equal(p[4],bytes.length);}
  return {rows:[{result:p[2]==='file'?{ok:true,id:reportId,sha256,base64:bytes.toString('base64')}:{...m,...options.manifest,verified:p[2]==='record_verified'}}]};
 });
 const storage={async put(o){writes++;assert.equal(o.bucket,'auditar-sst-homologacao');assert.equal(o.key,objectKey);assert.equal(o.ifNoneMatch,'*');stored=o.body;if(options.exists)throw {$metadata:{httpStatusCode:412}};},async get(){return options.bad?Buffer.from('wrong'):stored;}};
 return {transaction,storage,counts:()=>[writes,records]};
};
test('disabled and missing confirmation do not touch data',async()=>{const x=mock();await assert.rejects(createExternalReportObjectBridge(x)(args));await assert.rejects(createExternalReportObjectBridge({...x,enabled:true})({...args,confirmedNewDataSource:false}));assert.deepEqual(x.counts(),[0,0]);});
test('authorized exact PDF copy is verified before registering',async()=>{for(const exists of [false,true]){const x=mock({exists});const r=await createExternalReportObjectBridge({...x,enabled:true})(args);assert.equal(r.shadowVerified,true);assert.deepEqual(x.counts(),[1,1]);}});
test('deny unauthorized or foreign object key without writing',async()=>{for(const options of [{deny:true},{manifest:{objectKey:'companies/other/report.pdf'}}]){const x=mock(options);await assert.rejects(createExternalReportObjectBridge({...x,enabled:true})(args));assert.deepEqual(x.counts(),[0,0]);}});
test('mismatched content is never registered',async()=>{const x=mock({bad:true});await assert.rejects(createExternalReportObjectBridge({...x,enabled:true})(args));assert.deepEqual(x.counts(),[1,0]);});

test('quota failure never writes object',async()=>{const x=mock({quota:true});await assert.rejects(createExternalReportObjectBridge({...x,enabled:true})(args));assert.deepEqual(x.counts(),[0,0]);});
