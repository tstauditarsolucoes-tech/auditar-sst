import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createAdminPanelStage} from './admin-panel-runtime.mjs';
import {createClientPanelStage} from './client-panel-runtime.mjs';
import {createIdentityRoutes} from './identity-runtime.mjs';
import {APP,BRANCH,AUTH_BASE,ORIGIN,EPOCH} from './config.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaa1',finding='ffffffff-ffff-4fff-8fff-ffffffffff03',cid='dddddddd-dddd-4ddd-8ddd-dddddddddd01',asset='dddddddd-dddd-4ddd-8ddd-dddddddddd02',inspection='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee01';
const admin='fixture-admin',adminToken='admin.token.signature';
const subject='fixture-client',token='fixture.token.signature',staff='fixture-staff';
const jpg=Buffer.from([255,216,255,...Array(23).fill(42),255,217]),pdf=Buffer.from('%PDF-1.4 synthetic fixture only');
const hash=b=>createHash('sha256').update(b).digest('hex');
const kCorr='companies/'+company+'/findings/'+finding+'/corrections/'+cid+'/after/'+hash(jpg)+'.jpg';
const kExt='companies/'+company+'/findings/'+finding+'/external-photos/'+asset+'/'+hash(jpg)+'.jpg';
const kPdf='companies/'+company+'/inspections/fixture-record/pdf/'+asset+'/'+hash(pdf);
const evidence='/api/v1/companies/'+company+'/findings/'+finding+'/correction-evidence';
const photo='/api/v1/companies/'+company+'/findings/'+finding+'/external-photos/'+asset;
const report='/api/v1/companies/'+company+'/published-inspections/'+inspection+'/media/pdf/'+asset;
const payload={operationId:asset,description:'Ajuste de teste',after:jpg.toString('base64'),confirmed:true,reviewedForPrivacy:true};
const env={FLY_APP_NAME:APP,SST_ENVIRONMENT:'producao',NEON_BRANCH_ID:BRANCH,SST_SYNC_EPOCH:EPOCH,SST_CLIENT_MEDIA_STAGE:'true',SST_NATIVE_ENABLED:'false',SST_AUTH_BASE_URL:AUTH_BASE,SST_AUTH_JWKS_URL:AUTH_BASE+'/.well-known/jwks.json',SST_AUTH_ORIGIN:ORIGIN};
function example({enabled=true,archived=false}={}){
 let reserved=false,verified=false,submitted=false,failWrite=false,denyRead=false;const objects=new Map();const reads=[];
 const add=(key,b,type)=>objects.set(key,{key,size:b.length,httpMetadata:{contentType:type},arrayBuffer:async()=>Uint8Array.from(b).buffer});
 add(kExt,jpg,'image/jpeg');add(kPdf,pdf,'application/pdf');
 const binding={async put(key,b,o){if(failWrite)throw Error('R2 unavailable');assert.equal(o.onlyIf.get('if-none-match'),'*');if(objects.has(key))return null;add(key,b,o.httpMetadata.contentType);return{key,size:b.length};},async get(key){reads.push(key);return objects.get(key)??null;}};
 const auth={verify:async t=>t===token?subject:t===adminToken?admin:t==='staff.token.signature'?staff:null,login:async()=>null};
 const tx=async(s,fn)=>fn(async(sql,args)=>{
  const result=x=>({rows:[{result:x}]});
  if(sql.includes('panel_session_v1'))return result({ok:true,role:s===subject?'cliente':s===admin?'admin':'tecnico',globalAdmin:s===admin});
  if(sql.includes('device_session'))return result({ok:true,account:s,role:s===admin?'admin':'tecnico',globalLegacyAccess:s===admin,name:'Fixture'});
  if(sql.includes('client_panel_visible_v1'))return result(args[0]===company&&!archived);
  if(args?.[0]!==company)throw Object.assign(Error('forbidden'),{code:'42501'});
  if(sql.includes('finding_correction_evidence_v1')){
   if(args[2]==='submit'){submitted=true;return result({ok:true,companyId:company,findingId:finding,correctionId:cid,submissionStatus:'submitted'});}
   if(args[2]==='photo')return result({ok:true,companyId:company,findingId:finding,correctionId:cid,kind:'after',base64:jpg.toString('base64'),sha256:hash(jpg)});
   return result({ok:true,companyId:company,findingId:finding,items:[]});
  }
  if(sql.includes('r2_shadow_receipt_v1')){
   const [,family,rec,a,f,k,mode]=args;const common={ok:true,companyId:company,provider:'cloudflare-r2'};
   if(denyRead&&mode==='recover')throw Object.assign(Error('not found'),{code:'P0002'});
   if(family==='correction'){
    assert.equal(a,cid);assert.equal(f,finding);assert.equal(k,'after');if(!submitted)throw Error('no evidence');
    if(mode==='reserve')reserved=true;if(mode==='record_verified'){assert.ok(reserved);verified=true;}
    return result({...common,findingId:finding,correctionId:cid,kind:'after',mime:'image/jpeg',size:jpg.length,sha256:hash(jpg),objectKey:kCorr,reserved,verified});
   }
   if(family==='photo'){assert.equal(a,asset);assert.equal(f,finding);return result({...common,findingId:finding,assetId:asset,mime:'image/jpeg',size:jpg.length,sha256:hash(jpg),objectKey:kExt,reserved:true,verified:true});}
   if(family==='portal'){assert.equal(rec,inspection);assert.equal(a,asset);assert.equal(k,'pdf');return result({...common,inspectionId:inspection,recordId:'fixture-record',assetId:asset,kind:'pdf',mime:'application/pdf',size:pdf.length,sha256:hash(pdf),objectKey:kPdf,reserved:true,verified:true});}
  }
  throw Error('unexpected SQL '+sql);
 });
 const clientPanel=createClientPanelStage({verify:auth.verify,transaction:tx,mediaOptions:enabled?{env,binding}:null});
 const adminPanel=createAdminPanelStage({verify:auth.verify,transaction:tx,mediaOptions:enabled?{env,binding}:null});
 const handle=createIdentityRoutes({auth,transaction:tx,limitLogin:()=>true,syncEpoch:EPOCH,origin:ORIGIN,clientPanel,allowClientMedia:enabled,adminPanel});
 const request=(path,{method='GET',authToken=token,data}={})=>handle(new Request(ORIGIN+path,{method,headers:{...(authToken?{authorization:'Bearer '+authToken}:{}),...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})}));
 return{request,reads,objects,set failWrite(v){failWrite=v;},set denyRead(v){denyRead=v;}};
}
test('original evidence upload only succeeds after R2 verification; retries preserve the same correction',async()=>{
 const f=example();
 f.failWrite=true;assert.equal((await f.request(evidence,{method:'POST',data:payload})).status,503);
 f.failWrite=false;const saved=await f.request(evidence,{method:'POST',data:payload});assert.equal(saved.status,200);assert.equal((await saved.json()).correctionId,cid);
 assert.equal((await f.request(evidence,{method:'POST',data:payload})).status,200);
 const got=await f.request(evidence+'/'+cid+'/after');assert.equal(got.status,200);assert.equal(got.headers.get('content-type'),'application/octet-stream');assert.equal(got.headers.get('x-content-sha256'),hash(jpg));assert.deepEqual(Buffer.from(await got.arrayBuffer()),jpg);
});
test('shared external photo and typed published PDF require current auth and verified scoped storage',async()=>{
 const f=example();
 for(const [path,bytes,mime] of [[photo,jpg,'application/octet-stream'],[report,pdf,'application/pdf']]){
  const response=await f.request(path);assert.equal(response.status,200);assert.equal(response.headers.get('content-type'),mime);assert.deepEqual(Buffer.from(await response.arrayBuffer()),bytes);
  assert.equal((await f.request(path,{authToken:null})).status,401);
  assert.equal((await f.request(path,{authToken:'staff.token.signature'})).status,403);
  assert.equal((await f.request(path,{method:'PUT'})).status,405);
 }
 f.denyRead=true;assert.equal((await f.request(photo)).status,404);assert.equal((await f.request(report)).status,404);
 assert.equal((await example({enabled:false}).request(report)).status,503);
});

test('archived client panel blocks direct PDF, photo and evidence routes before storage access',async()=>{
 const f=example({archived:true});
 for(const path of [photo,report,evidence+'/'+cid+'/after'])assert.equal((await f.request(path)).status,403);
 assert.equal((await f.request(evidence,{method:'POST',data:payload})).status,403);
 assert.equal(f.reads.length,0);
});

test('ADM correction photograph uses verified R2 private copy, not customer access rules or public URLs',async()=>{
 const f=example();assert.equal((await f.request(evidence,{method:'POST',data:payload})).status,200);
 const path=evidence.replace('/api/v1/','/api/v1/panels/admin/')+'/'+cid+'/after';
 const got=await f.request(path,{authToken:adminToken});assert.equal(got.status,200);assert.deepEqual(Buffer.from(await got.arrayBuffer()),jpg);assert.equal(got.headers.get('x-content-sha256'),hash(jpg));
 const reads=f.reads.length;
 for(const t of [token,'staff.token.signature',null])assert.equal((await f.request(path,{authToken:t})).status,t?403:401);
 assert.equal(f.reads.length,reads);
 f.denyRead=true;assert.equal((await f.request(path,{authToken:adminToken})).status,404);
 assert.equal((await example({enabled:false}).request(path,{authToken:adminToken})).status,503);
});
