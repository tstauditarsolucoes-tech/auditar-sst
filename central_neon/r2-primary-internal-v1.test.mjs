import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createR2PrimaryInternalUpload,isPrimaryInternalQaCompany} from './r2-primary-internal-v1.mjs';
const env={SST_R2_PRIMARY_INTERNAL_QA:'true',FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',NEON_BRANCH_ID:'br-snowy-lab-besdjf1f',SST_SYNC_EPOCH:'sst-homologacao-fly-20261223'};
const scope={companyId:'edc46cd9-3b25-4b80-9a01-21218d7def89',recordId:'qa-test',kind:'pdf',assetId:'85000000-0000-4000-8000-000000001228'};
const bytes=Buffer.from('%PDF-1.4 synthetic only'),checksum=createHash('sha256').update(bytes).digest('hex');
const input={subject:'qa-staff',scope,mime:'application/pdf',bytes,checksum};
function harness(opts={}){
 const calls=[],objects=new Map();let reserved=false,verified=false,legacy=0;
 const asset={...scope,mime:input.mime,size:bytes.length,sha256:checksum};
 const key='companies/'+scope.companyId+'/inspections/'+scope.recordId+'/'+scope.kind+'/'+scope.assetId+'/'+checksum;
 const transaction=async(subject,run)=>run(async(sql,args)=>{
  assert.equal(subject,input.subject);assert.match(sql,/r2_primary_internal_v1/);
  assert.deepEqual(args.slice(0,7),[scope.companyId,scope.recordId,scope.kind,scope.assetId,input.mime,checksum,bytes.length]);
  assert.ok(args.every(a=>!Buffer.isBuffer(a)));const mode=args[7];calls.push(mode);
  if(opts.sqlError&&mode==='reserve')throw Object.assign(Error('SQL'),{code:opts.sqlError});
  const created=!reserved;
  if(mode==='reserve')reserved=true;
  if(mode==='record_verified'){assert.ok(objects.has(key));if(opts.verifyError)throw Object.assign(Error('SQL'),{code:opts.verifyError});verified=true;}
  const result={ok:true,legacy:opts.legacy===true,provider:'cloudflare-r2',...asset,objectKey:key,reserved,verified,created};
  if(opts.invalidReceipt&&mode==='reserve')result.recordId='other';
  if(opts.invalidFinal&&mode==='record_verified')result.verified=false;
  return {rows:[{result}]};
 });
 const storage={
  async put({bucket,key:k,body,contentType,ifNoneMatch}){
   calls.push('put');assert.equal(bucket,'auditar-sst-qa-media');assert.equal(k,key);assert.equal(contentType,input.mime);assert.equal(ifNoneMatch,'*');
   if(opts.putError)throw Error('offline');
   if(objects.has(key))throw Object.assign(Error('exists'),{$metadata:{httpStatusCode:412}});
   objects.set(k,Buffer.from(body));
  },
  async get({bucket,key:k,maxBytes,expectedContentType}){
   calls.push('get');assert.equal(bucket,'auditar-sst-qa-media');assert.equal(k,key);assert.equal(maxBytes,bytes.length);assert.equal(expectedContentType,input.mime);
   if(opts.getError)throw Error('offline');
   return opts.corrupt?Buffer.alloc(bytes.length):objects.get(k);
  }
 };
 const upload=createR2PrimaryInternalUpload({env,transaction,storage});
 return {upload:(i=input)=>upload(i,async v=>{legacy++;assert.deepEqual(v,input);return {status:200,data:{ok:true,asset}}}),calls,objects,legacy:()=>legacy,storage,transaction};
}
test('disabled by default, production or wrong branch refused',()=>{
 const {transaction,storage}=harness();
 for(const variant of [{SST_R2_PRIMARY_INTERNAL_QA:'false'},{FLY_APP_NAME:'auditar-sst-prod'},{SST_ENVIRONMENT:'producao'},{NEON_BRANCH_ID:'wrong'},{SST_SYNC_EPOCH:'wrong'}])
  assert.throws(()=>createR2PrimaryInternalUpload({env:{...env,...variant},transaction,storage}),/disabled/);
 assert.equal(isPrimaryInternalQaCompany(scope.companyId),true);assert.equal(isPrimaryInternalQaCompany('other'),false);
});
test('new upload sends metadata only and verifies bytes before acknowledging',async()=>{
 const h=harness();const res=await h.upload();assert.equal(res.status,201);
 assert.deepEqual(h.calls,['reserve','put','get','record_verified']);assert.equal(res.data.asset.sha256,checksum);
 assert.equal(h.legacy(),0);
});
test('immutable conditional retry verifies existing object and returns 200',async()=>{
 const h=harness();assert.equal((await h.upload()).status,201);assert.equal((await h.upload()).status,200);
 assert.equal(h.objects.size,1);assert.deepEqual(h.calls,['reserve','put','get','record_verified','reserve','put','get','record_verified']);
});
test('wrong company and Ronda are rejected before database/storage',async()=>{
 const h=harness();assert.equal((await h.upload({...input,scope:{...scope,companyId:'2da52ca8-53b8-4df2-8588-c3812aa12b05'}})).status,403);
 assert.equal((await h.upload({...input,scope:{...scope,recordId:'ronda-test'}})).status,400);assert.deepEqual(h.calls,[]);
});
test('checksum, file signature and oversized data rejected before reservation',async()=>{
 const h=harness();assert.equal((await h.upload({...input,checksum:'b'.repeat(64)})).status,400);
 const wrong=Buffer.from('bad magic');assert.equal((await h.upload({...input,bytes:wrong,checksum:createHash('sha256').update(wrong).digest('hex')})).status,400);
 assert.equal((await h.upload({...input,bytes:Buffer.alloc(3*1024*1024+1)})).status,413);assert.deepEqual(h.calls,[]);
});
test('database denies unauthorized, conflicts, quota and invalid scope with no object',async()=>{
 for(const [sqlError,status] of [['42501',403],['23505',409],['54000',413],['22023',400]]){
  const h=harness({sqlError});assert.equal((await h.upload()).status,status);assert.deepEqual(h.calls,['reserve']);assert.equal(h.legacy(),0);
 }
});
test('wrong reservation metadata fails closed',async()=>{
 const h=harness({invalidReceipt:true});assert.equal((await h.upload()).status,503);assert.deepEqual(h.calls,['reserve']);
});
test('existing identical legacy row follows old route only',async()=>{
 const h=harness({legacy:true});assert.equal((await h.upload()).status,200);assert.deepEqual(h.calls,['reserve']);assert.equal(h.legacy(),1);
});
test('corrupt readback, failed PUT or GET never confirms or falls back to Neon',async()=>{
 for(const opts of [{corrupt:true},{putError:true},{getError:true}]){
  const h=harness(opts);assert.equal((await h.upload()).status,503);assert.ok(!h.calls.includes('record_verified'));assert.equal(h.legacy(),0);
 }
});
test('failed final receipt or revoked permission never acknowledges',async()=>{
 for(const [opts,status] of [[{invalidFinal:true},503],[{verifyError:'42501'},403],[{verifyError:'23514'},503]]){
  const h=harness(opts);assert.equal((await h.upload()).status,status);assert.equal(h.legacy(),0);
 }
});
