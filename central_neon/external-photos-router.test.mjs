import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createExternalPhotosRouter} from './external-photos-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',f='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',a='cccccccc-cccc-4ccc-cccc-cccccccccccc',path='/api/v1/companies/'+c+'/findings/'+f+'/external-photos';
const jpeg=Buffer.from('ffd8ffe000104a46494600010100000100010000ffd9','hex'),hash=createHash('sha256').update(jpeg).digest('hex');
test('scoped photo upload, sharing, private downloads and denial',async()=>{
 let denied=false,corrupt=false;const modes=[];
 const h=createExternalPhotosRouter({verify:async()=> 'qa',transaction:async(s,fn)=>fn(async(sql,args)=>{
  if(denied)throw Object.assign(Error(),{code:'42501'});
  if(sql.includes('external_report_findings'))return {rows:[{result:{ok:true,reportId:f,items:[]}}]};
  modes.push(args[3]);assert.deepEqual(args.slice(0,2),[c,f]);
  return {rows:[{result:{ok:true,findingId:f,assetId:args[2],...(args[3]==='get'?{base64:jpeg.toString('base64'),sha256:corrupt?'0'.repeat(64):hash}:{items:[]})}}]};
 })});
 const req=(p,method='GET',data,auth=true)=>new Request('https://qa.example'+p,{method,headers:{...(auth?{authorization:'Bearer qa.qa.qa'}:{}),...(data?{'content-type':'application/json'}:{})},...(data?{body:JSON.stringify(data)}:{})});
 assert.equal((await h(req(path,'GET',null,false))).status,401);
 assert.equal((await h(req('/api/v1/companies/'+c+'/external-reports/'+f+'/findings'))).status,200);
 assert.equal((await h(req(path+'/'+a,'PUT',{base64:jpeg.toString('base64'),sourcePage:1,confirmedSource:true,reviewedForPrivacy:true}))).status,200);
 assert.equal((await h(req(path+'/'+a+'/share','POST',{confirmed:true,reviewedForPrivacy:true}))).status,200);
 const r=await h(req(path+'/'+a));assert.equal(r.status,200);assert.match(r.headers.get('content-disposition'),/^attachment/);assert.deepEqual(Buffer.from(await r.arrayBuffer()),jpeg);
 assert.equal((await h(req(path+'/'+a+'/share','DELETE'))).status,200);
 assert.deepEqual(modes,['upload','share','get','unshare']);
 corrupt=true;assert.equal((await h(req(path+'/'+a))).status,503);
 denied=true;assert.equal((await h(req(path+'/'+a,'PUT',{base64:'QA'}))).status,403);
});
