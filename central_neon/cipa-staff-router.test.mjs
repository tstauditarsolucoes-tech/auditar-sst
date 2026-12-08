import test from 'node:test';
import assert from 'node:assert/strict';
import {createCipaStaffRouter} from './cipa-staff-router.mjs';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',p='/api/v1/companies/'+c+'/cipa/overview';
test('CIPA overview restricted to active technical scope; no ballots',async()=>{
 let denied=false;
 const h=createCipaStaffRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa';},transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa');assert.equal(args[0],c);assert.match(sql,/cipa_staff_overview_v1/);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,elections:[{id:c,status:'open',candidates:2}],mandateLinks:[],secret:'not returned'}}]};
 })});
 const req=(m='GET',t='qa.qa.qa')=>new Request('https://qa.example'+p,{method:m,headers:{authorization:'Bearer '+t}});
 const r=await h(req());assert.equal(r.status,200);const d=await r.json();assert.equal(d.elections[0].status,'open');assert.equal(d.secret,undefined);
 assert.equal((await h(req('POST'))).status,405);
 denied=true;assert.equal((await h(req())).status,403);
 assert.equal((await h(req('GET','bad.bad.bad'))).status,401);
});
