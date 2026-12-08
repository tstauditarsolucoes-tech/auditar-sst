import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createCorrectionEvidenceRouter} from './correction-evidence-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',f='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',id='cccccccc-cccc-4ccc-cccc-cccccccccccc',other='dddddddd-dddd-4ddd-dddd-dddddddddddd';
const path='/api/v1/companies/'+c+'/findings/'+f+'/correction-evidence';
const photo=Buffer.from('ffd8ffe000104a46494600010100000100010000ffd9','hex'),after=photo.toString('base64'),hash=createHash('sha256').update(photo).digest('hex');
const submission={operationId:id,description:'Proteção instalada',after,confirmed:true,reviewedForPrivacy:true};
function req(s='',method='GET',data,auth=true){return new Request('https://qa.example'+path+s,{method,headers:{...(auth?{authorization:'Bearer qa.qa.qa'}:{}),...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});}
test('submission, listing, private photo, scoped SQL and safe response',async()=>{
 const calls=[];let corrupt=false;
 const h=createCorrectionEvidenceRouter({verify:async()=> 'qa',transaction:async(s,fn)=>{assert.equal(s,'qa');return fn(async(sql,args)=>{
  assert.match(sql,/finding_correction_evidence_v1/);assert.deepEqual(args.slice(0,2),[c,f]);const mode=args[2];calls.push(mode);
  const r={ok:true,companyId:c,findingId:f};
  if(mode==='submit'){assert.deepEqual(JSON.parse(args[3]),submission);Object.assign(r,{correctionId:id,submissionStatus:'submitted'});}
  if(mode==='list')Object.assign(r,{items:[{id,photos:[{kind:'after'}]}]});
  if(mode==='photo'){assert.deepEqual(JSON.parse(args[3]),{correctionId:id,kind:'after'});Object.assign(r,{correctionId:id,kind:'after',base64:after,sha256:corrupt?'0'.repeat(64):hash});}
  return {rows:[{result:r}]};
 });}});
 assert.equal((await h(req('','POST',submission))).status,200);
 assert.equal((await h(req())).status,200);
 const r=await h(req('/'+id+'/after'));assert.equal(r.status,200);assert.equal(r.headers.get('cache-control'),'private, no-store');assert.deepEqual(Buffer.from(await r.arrayBuffer()),photo);
 corrupt=true;assert.equal((await h(req('/'+id+'/after'))).status,503);
 assert.deepEqual(calls,['submit','list','photo','photo']);
});
test('reject invalid input, authorization and invalid scope',async()=>{
 let calls=0;
 const h=createCorrectionEvidenceRouter({verify:async()=> 'qa',transaction:async()=>{calls++;throw Object.assign(Error(),{code:'42501'});}});
 assert.equal((await h(req('','GET',undefined,false))).status,401);
 assert.equal((await h(req('','POST',{...submission,confirmed:false}))).status,400);
 assert.equal((await h(req('','POST',{...submission,before:after}))).status,400);
 assert.equal((await h(req('','POST',{...submission,after:'not-photo'}))).status,400);
 assert.equal((await h(req('','POST',{...submission,companyId:other}))).status,400);
 assert.equal((await h(req('?companyId='+other))).status,400);
 assert.equal((await h(req('/'+id+'/after','POST',submission))).status,405);
 assert.equal(calls,0);
 assert.equal((await h(req('','POST',submission))).status,403);
 assert.equal(calls,1);
});
test('refuse cross-company response and map conflict',async()=>{
 const h=createCorrectionEvidenceRouter({verify:async()=> 'qa',transaction:async()=>({ok:true,companyId:other,findingId:f,items:[]})});
 assert.equal((await h(req())).status,503);
 const conflict=createCorrectionEvidenceRouter({verify:async()=> 'qa',transaction:async()=>{throw Object.assign(Error(),{code:'23514'});}});
 assert.equal((await conflict(req('','POST',submission))).status,409);
});

test('technical review checks role, company and finding before writing',async()=>{
 let role='tecnico',scope=f,denied=false,reviewCalls=0,hashes=[];
 const h=createCorrectionEvidenceRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  if(sql.includes('panel_session_v1'))return {rows:[{result:{ok:true,role}}]};
  if(sql.includes('finding_correction_evidence_v1')){
   assert.deepEqual(args,[c,f,'list',null]);
   return {rows:[{result:{ok:true,companyId:c,findingId:scope,items:[{id}]}}]};
  }
  assert.match(sql,/review_correction/);reviewCalls++;
  assert.deepEqual(args.slice(0,2),[c,id]);assert.equal(args[4],other);assert.match(args[5],/^[a-f0-9]{64}$/);hashes.push(args[5]);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{correction_id:id,finding_status:args[2]==='approved'?'resolved':'open'}}]};
 })});
 const suffix='/'+id+'/review',payload={operationId:other,decision:'approved',reason:'Conferido',confirmed:true};
 assert.equal((await h(req(suffix,'POST',payload,false))).status,401);
 assert.equal((await h(req(suffix,'POST',{...payload,confirmed:false}))).status,400);
 assert.equal((await h(req(suffix,'POST',{...payload,decision:'rejected',reason:' '}))).status,400);
 role='cliente';assert.equal((await h(req(suffix,'POST',payload))).status,403);
 role='tecnico';scope=other;assert.equal((await h(req(suffix,'POST',payload))).status,404);
 assert.equal(reviewCalls,0);scope=f;
 let r=await h(req(suffix,'POST',payload));assert.equal(r.status,200);assert.equal((await r.json()).findingStatus,'resolved');
 r=await h(req(suffix,'POST',payload));assert.equal(r.status,200);assert.equal(hashes[0],hashes[1]);
 r=await h(req(suffix,'POST',{...payload,decision:'rejected',reason:'Proteção incompleta'}));assert.equal((await r.json()).findingStatus,'open');assert.notEqual(hashes[1],hashes[2]);
 denied=true;assert.equal((await h(req(suffix,'POST',payload))).status,403);
});
