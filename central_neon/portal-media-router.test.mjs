import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createPortalMediaRouter} from './portal-media-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',i='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',asset='cccccccc-cccc-4ccc-accc-cccccccccccc',base='/api/v1/companies/'+c+'/published-inspections/'+i+'/media',path=base+'/pdf/'+asset;
test('explicit share, private verified download, revoke and denied access',async()=>{
 let shared=false,staff=true,corrupt=false;
 const bytes=Buffer.from('%PDF-1.4\nQA');
 const handle=createPortalMediaRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},transaction:async(s,fn)=>fn(async(sql,args)=>{
  const [company,inspection,mode,kind,id]=args;assert.equal(company,c);assert.equal(inspection,i);
  if(['share','unshare'].includes(mode)&&!staff)throw Object.assign(Error(),{code:'42501'});
  let result;
  if(mode==='share'||mode==='unshare'){shared=mode==='share';result={ok:true,shared};}
  else if(mode==='list')result={ok:true,items:shared?[{assetId:asset}]:[]};
  else {if(!shared)throw Object.assign(Error(),{code:'P0002'});result={ok:true,kind,assetId:id,mime:'application/pdf',size:bytes.length,sha256:corrupt?'wrong':createHash('sha256').update(bytes).digest('hex'),base64:bytes.toString('base64')};}
  return {rows:[{result}]};
 })});
 const req=(p,method='GET',token='qa.qa.qa')=>new Request('https://qa.example'+p,{method,headers:{authorization:'Bearer '+token}});
 assert.equal(await handle(req(base+'/signature/'+asset)),null);
 assert.equal((await handle(req(path))).status,404);
 assert.equal((await handle(req(path,'PUT'))).status,200);
 staff=false;assert.equal((await handle(req(path,'DELETE'))).status,403);
 const r=await handle(req(path));assert.equal(r.status,200);assert.equal(r.headers.get('cache-control'),'private, no-store');assert.deepEqual(Buffer.from(await r.arrayBuffer()),bytes);
 corrupt=true;assert.equal((await handle(req(path))).status,503);
 staff=true;assert.equal((await handle(req(path,'DELETE'))).status,200);
 assert.equal((await handle(req(path))).status,404);
 assert.equal((await handle(req(path,'GET','bad.bad.bad'))).status,401);
});
