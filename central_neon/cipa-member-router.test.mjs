import test from 'node:test';
import assert from 'node:assert/strict';
import {createCipaMemberRouter} from './cipa-member-router.mjs';
test('member login uses same rate limiter, separate membership and no device access',async()=>{
 let allowed=true,denied=false,logins=0;
 const h=createCipaMemberRouter({verify:async t=>{if(t!=='qa.qa.qa')throw Error();return 'qa-sub';},login:async()=>{logins++;return {token:'qa.qa.qa',subject:'qa-sub'};},limitLogin:async()=>allowed,transaction:async(s,fn)=>fn(async(sql,args)=>{
  assert.equal(s,'qa-sub');assert.match(sql,/cipa_member_portal_reminders_v1/);assert.deepEqual(args,[]);
  if(denied)throw Object.assign(Error(),{code:'42501'});
  return {rows:[{result:{ok:true,protocol:'cipa-member-v2',memberOnly:true,profile:{memberId:'qa-member'},meetings:[],reminders:[{id:'qa-reminder'}],remindersTotal:1,pushConfigured:false}}]};
 })});
 const login=()=>new Request('https://qa.example/api/v1/cipa/member/login',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email:'qa@example.com',password:'qa'})});
 const dash=()=>new Request('https://qa.example/api/v1/cipa/member/dashboard',{headers:{authorization:'Bearer qa.qa.qa'}});
 const r=await h(login());assert.equal(r.status,200);assert.equal((await r.json()).token,'qa.qa.qa');
 const d=await h(dash());assert.equal(d.status,200);const view=await d.json();assert.equal(view.remindersTotal,1);assert.equal(view.pushConfigured,false);
 allowed=false;assert.equal((await h(login())).status,429);assert.equal(logins,1);
 denied=true;assert.equal((await h(dash())).status,403);
 assert.equal(await h(new Request('https://qa.example/api/v1/device/session')),null);
});
