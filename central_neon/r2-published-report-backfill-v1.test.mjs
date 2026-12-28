import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPublishedReportBackfill} from './r2-published-report-backfill-v1.mjs';
const company='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',reportId='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',subject='fixture-admin';
const env={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',NEON_BRANCH_ID:'br-snowy-lab-besdjf1f',SST_SYNC_EPOCH:'sst-homologacao-fly-20261223'};
const bytes=Buffer.from('%PDF-1.4\nfixture only\n%%EOF'),hash=createHash('sha256').update(bytes).digest('hex');
const key='companies/'+company+'/external-reports/'+reportId+'/'+hash+'.pdf';
const request={subject,company,reportId,confirmedPublishedReport:true};

function fixture({denied=false,sourceCorrupt=false,badReceipt=false,unverified=false,failRead=false,mismatchOnRecover=false,quota=false}={}){
 const calls=[];let reserved=false,verified=false,object=null,writes=0;
 const transaction=async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,subject);
  const result=v=>({rows:[{result:v}]});
  if(sql.includes('external_report_v1')){
   calls.push('source');assert.deepEqual(args,[company,reportId,'file',null]);
   return result({ok:true,id:reportId,sha256:hash,base64:sourceCorrupt?Buffer.from('%PDF-1.4 broken source').toString('base64'):bytes.toString('base64')});
  }
  const [c,f,r,a,fid,k,mode,h,n]=args;calls.push(mode);
  if(denied||c!==company||a!==reportId)throw Object.assign(Error('denied'),{code:'42501'});
  assert.deepEqual([f,r,fid,k],['published_report_backfill',null,null,null]);
  if(mode==='reserve'){if(quota)throw Object.assign(Error('quota'),{code:'54000'});assert.equal(h,hash);assert.equal(n,bytes.length);reserved=true;}
  if(mode==='record_verified'){assert.ok(reserved);assert.equal(h,hash);assert.equal(n,bytes.length);verified=!unverified;}
  return result({ok:true,provider:'cloudflare-r2',companyId:c,reportId:a,mime:'application/pdf',sha256:hash,size:bytes.length,objectKey:badReceipt||(mismatchOnRecover&&mode==='recover')?key+'bad':key,reserved,verified});
 });
 const storage={
  async put(p){calls.push('put');assert.equal(p.bucket,'auditar-sst-qa-media');assert.equal(p.key,key);assert.equal(p.ifNoneMatch,'*');assert.equal(p.contentType,'application/pdf');assert.deepEqual(p.body,bytes);
   if(object)throw Object.assign(Error('exists'),{$metadata:{httpStatusCode:412}});
   object=Buffer.from(p.body);writes++;
  },
  async get(p){calls.push('get');assert.deepEqual(p,{bucket:'auditar-sst-qa-media',key,maxBytes:bytes.length,expectedContentType:'application/pdf'});
   if(failRead)throw Error('R2 offline');
   return Buffer.from(object);
  }
 };
 const run=createPublishedReportBackfill({env,transaction,storage});
 return {run,calls,transaction,storage,get writes(){return writes},get verified(){return verified},set failRead(v){failRead=v},corrupt(){object[object.length-1]^=1}};
}
test('only the exact existing QA target can construct the maintenance bridge',()=>{
 const f=fixture();
 for(const field of Object.keys(env))assert.throws(()=>createPublishedReportBackfill({env:{...env,[field]:'incorrect'},transaction:f.transaction,storage:f.storage}),/disabled/);
});
test('requires explicit confirmation, valid subject and exact scope before any query',async()=>{
 const f=fixture();
 for(const input of [{...request,confirmedPublishedReport:false},{...request,subject:''},{...request,company:'bad'},{...request,reportId:'bad'}])await assert.rejects(f.run(input),/scope/);
 assert.deepEqual(f.calls,[]);
});
test('reserve, immutable write, real readback checksum and verified receipt; replay does not duplicate objects',async()=>{
 const f=fixture();
 assert.deepEqual(await f.run(request),{ok:true,shadowVerified:true,size:bytes.length,sha256:hash});
 assert.deepEqual(f.calls,['metadata','source','reserve','put','get','record_verified','recover']);
 await f.run(request);assert.equal(f.writes,1);assert.equal(f.verified,true);
});
test('authorization, source corruption and invalid manifest deny before storage',async()=>{
 for(const opts of [{denied:true},{sourceCorrupt:true},{badReceipt:true},{quota:true}]){
  const f=fixture(opts);await assert.rejects(f.run(request));assert.equal(f.writes,0);assert.equal(f.verified,false);
 }
});
test('a failed read never acknowledges; retry repairs a reserved upload without duplication',async()=>{
 const f=fixture({failRead:true});await assert.rejects(f.run(request),/offline/);assert.equal(f.verified,false);
 f.failRead=false;await f.run(request);assert.equal(f.writes,1);assert.equal(f.verified,true);
});
test('a corrupt immutable existing object is rejected rather than overwritten',async()=>{
 const f=fixture();await f.run(request);f.corrupt();
 await assert.rejects(f.run(request),/integrity/);assert.equal(f.writes,1);
});
test('invalid verification or post-read authorization/metadata change fails closed',async()=>{
 for(const opts of [{unverified:true},{mismatchOnRecover:true}]){
  const f=fixture(opts);await assert.rejects(f.run(request));assert.equal(f.writes,1);
 }
});
