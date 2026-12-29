import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
test('original signed media route selects QA primary storage only for the opted-in synthetic company',()=>{
 const script=String.raw`
 import assert from 'node:assert/strict';
 import {createHash} from 'node:crypto';
 import {createProductionMediaRoute} from './fly_sst_prod/production-media-runtime.mjs';
 import {deploymentTarget} from './fly_sst_prod/config.mjs';
 const t=deploymentTarget('auditar-sst-qa'), env={FLY_APP_NAME:t.app,SST_ENVIRONMENT:t.environment,NEON_BRANCH_ID:t.branch,SST_NATIVE_ENABLED:'false',
 SST_SYNC_EPOCH:t.epoch,SST_AUTH_BASE_URL:t.authBase,SST_AUTH_JWKS_URL:t.authBase+'/.well-known/jwks.json',SST_AUTH_ORIGIN:t.origin,SST_MEDIA_STAGE:'true',SST_R2_PRIMARY_INTERNAL_QA:'true'};
 const companyId='edc46cd9-3b25-4b80-9a01-21218d7def89',other='2da52ca8-53b8-4df2-8588-c3812aa12b05';
 const recordId='qa-test',assetId='85000000-0000-4000-8000-000000001228',kind='pdf',mime='application/pdf',bytes=Buffer.from('%PDF-1.4 QA');
 const sha256=createHash('sha256').update(bytes).digest('hex'),map=new Map();
 let calls=[],legacy=0,verified=false;
 const transaction=async(subject,fn)=>fn(async(sql,p)=>{
  assert.equal(subject,'qa-subject');assert.match(sql,/r2_primary_internal_v1/);assert.equal(p[0],companyId);
  calls.push(p[7]);const objectKey='companies/'+companyId+'/inspections/'+recordId+'/pdf/'+assetId+'/'+sha256;
  if(p[7]==='record_verified'){assert.ok(map.has(objectKey));verified=true;}
  return {rows:[{result:{ok:true,legacy:false,companyId,recordId,assetId,kind,mime,size:bytes.length,sha256,objectKey,provider:'cloudflare-r2',reserved:true,verified,created:p[7]==='reserve'}}]};
 });
 const binding={
  async put(key,body,opts){assert.equal(opts.onlyIf.get('if-none-match'),'*');calls.push('put');map.set(key,Buffer.from(body));return {key,size:body.length};},
  async get(key){calls.push('get');const body=map.get(key);return {key,size:body.length,httpMetadata:{contentType:mime},arrayBuffer:async()=>body};}
 };
 const makePrimary=({scope})=>({upload:async()=>{legacy++;return {status:201,data:{ok:true,asset:{...scope,sha256,size:bytes.length}}};}});
 const makeBridges=()=>({internalMedia:async s=>({companyId:s.company,recordId:s.recordId,kind:s.kind,assetId:s.assetId,sha256,size:bytes.length,shadowVerified:true})});
 const options={verify:async token=>token==='a.b.c'?'qa-subject':null,transaction,binding,makePrimary,makeBridges};
 const request=(id,auth=true)=>new Request('https://auditar-sst-qa.fly.dev/api/v1/companies/'+id+'/media/pdf/'+recordId+'/'+assetId+'?epoch='+t.epoch,
 {method:'PUT',headers:{...(auth?{Authorization:'Bearer a.b.c'}:{}),'Content-Type':mime,'X-Content-SHA256':sha256},body:bytes});
 const handle=createProductionMediaRoute({env,...options});
 assert.equal((await handle(request(companyId,false))).status,401);assert.deepEqual(calls,[]);
 const res=await handle(request(companyId));assert.equal(res.status,201);assert.equal((await res.json()).asset.sha256,sha256);
 assert.deepEqual(calls,['reserve','put','get','record_verified']);assert.equal(legacy,0);
 calls=[];assert.equal((await handle(request(other))).status,201);assert.deepEqual(calls,[]);assert.equal(legacy,1);
 const off=createProductionMediaRoute({env:{...env,SST_R2_PRIMARY_INTERNAL_QA:'false'},...options});
 assert.equal((await off(request(companyId))).status,201);assert.deepEqual(calls,[]);assert.equal(legacy,2);
 `;
 assert.doesNotThrow(()=>execFileSync(process.execPath,['--input-type=module','-e',script],{cwd:new URL('..',import.meta.url),env:{...process.env,FLY_APP_NAME:'auditar-sst-qa'},stdio:'pipe'}));
});
test('companies mode: the database list chooses the primary path, in homologation and production alike',()=>{
 const script=String.raw`
 import assert from 'node:assert/strict';
 import {createHash} from 'node:crypto';
 import {createProductionMediaRoute} from './fly_sst_prod/production-media-runtime.mjs';
 import {deploymentTarget,APP} from './fly_sst_prod/config.mjs';
 const t=deploymentTarget(APP), env={FLY_APP_NAME:t.app,SST_ENVIRONMENT:t.environment,NEON_BRANCH_ID:t.branch,SST_NATIVE_ENABLED:'false',
 SST_SYNC_EPOCH:t.epoch,SST_AUTH_BASE_URL:t.authBase,SST_AUTH_JWKS_URL:t.authBase+'/.well-known/jwks.json',SST_AUTH_ORIGIN:t.origin,SST_MEDIA_STAGE:'true',SST_R2_PRIMARY_COMPANIES:'true'};
 const listed='2da52ca8-53b8-4df2-8588-c3812aa12b05',other='3eb63db9-64c9-4ef3-9699-d4923bb23c16',broken='4fc74eca-75da-4f04-a7aa-e5a34cc34d27';
 const recordId='insp-1',assetId='85000000-0000-4000-8000-000000001229',kind='pdf',mime='application/pdf',bytes=Buffer.from('%PDF-1.4 list');
 const sha256=createHash('sha256').update(bytes).digest('hex'),map=new Map();
 let calls=[],legacy=0,verified=false;
 const transaction=async(subject,fn)=>fn(async(sql,p)=>{
  assert.equal(subject,'staff-subject');
  if(/r2_primary_enabled_v1/.test(sql)){calls.push('enabled:'+p[0]);if(p[0]===broken)throw Error('offline');return {rows:[{enabled:p[0]===listed}]};}
  assert.match(sql,/r2_primary_internal_v1/);assert.equal(p[0],listed);
  calls.push(p[7]);const objectKey='companies/'+listed+'/inspections/'+recordId+'/pdf/'+assetId+'/'+sha256;
  if(p[7]==='record_verified'){assert.ok(map.has(objectKey));verified=true;}
  return {rows:[{result:{ok:true,legacy:false,companyId:listed,recordId,assetId,kind,mime,size:bytes.length,sha256,objectKey,provider:'cloudflare-r2',reserved:true,verified,created:p[7]==='reserve'}}]};
 });
 const binding={
  async put(key,body,opts){assert.equal(opts.onlyIf.get('if-none-match'),'*');calls.push('put');map.set(key,Buffer.from(body));return {key,size:body.length};},
  async get(key){calls.push('get');const body=map.get(key);return {key,size:body.length,httpMetadata:{contentType:mime},arrayBuffer:async()=>body};}
 };
 const makePrimary=({scope})=>({upload:async()=>{legacy++;return {status:201,data:{ok:true,asset:{...scope,sha256,size:bytes.length}}};}});
 const makeBridges=()=>({internalMedia:async s=>({companyId:s.company,recordId:s.recordId,kind:s.kind,assetId:s.assetId,sha256,size:bytes.length,shadowVerified:true})});
 const options={verify:async token=>token==='a.b.c'?'staff-subject':null,transaction,binding,makePrimary,makeBridges};
 const request=id=>new Request(t.origin+'/api/v1/companies/'+id+'/media/pdf/'+recordId+'/'+assetId+'?epoch='+t.epoch,
 {method:'PUT',headers:{Authorization:'Bearer a.b.c','Content-Type':mime,'X-Content-SHA256':sha256},body:bytes});
 const handle=createProductionMediaRoute({env,...options});
 const res=await handle(request(listed));assert.equal(res.status,201);
 assert.deepEqual(calls,['enabled:'+listed,'reserve','put','get','record_verified']);assert.equal(legacy,0);
 calls=[];assert.equal((await handle(request(other))).status,201);assert.deepEqual(calls,['enabled:'+other]);assert.equal(legacy,1);
 calls=[];assert.equal((await handle(request(broken))).status,201);assert.deepEqual(calls,['enabled:'+broken]);assert.equal(legacy,2);
 assert.throws(()=>createProductionMediaRoute({env:{...env,SST_R2_PRIMARY_INTERNAL_QA:'true'},...options}),/ambiguous/);
 `;
 for(const app of ['auditar-sst-qa','auditar-sst-prod'])
  assert.doesNotThrow(()=>execFileSync(process.execPath,['--input-type=module','-e',script],{cwd:new URL('..',import.meta.url),env:{...process.env,FLY_APP_NAME:app},stdio:'pipe'}),app);
});
