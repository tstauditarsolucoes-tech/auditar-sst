import test from 'node:test';
import assert from 'node:assert/strict';
import {authorizedRun,createHandler} from './index.mjs';
const claims={repository:'tstauditarsolucoes-tech/auditar-sst',repository_id:'1351711948',repository_owner_id:'322907676',environment:'auditar-email',ref:'refs/heads/main',workflow_ref:'tstauditarsolucoes-tech/auditar-sst/.github/workflows/panel-mail-delivery.yml@refs/heads/main',runner_environment:'github-hosted',event_name:'schedule',run_id:'123',run_attempt:'1'};
test('strict scope binds repository, owner, environment, branch, workflow, runner and event',()=>{
 assert.deepEqual(authorizedRun(claims),{key:'123:1',manual:false});
 assert.deepEqual(authorizedRun({...claims,event_name:'push'}),{key:'123:1',manual:true});
 for(const k of Object.keys(claims))assert.equal(authorizedRun({...claims,[k]:'invalid'}),null,k);
});
const req=(body,auth=true)=>new Request('https://example.test/v1/worker',{method:'POST',headers:{'Content-Type':'application/json',...(auth?{Authorization:'Bearer a.b.c'}:{})},body:JSON.stringify(body)});
test('no token and invalid signed token are refused without query',async()=>{
 const h=createHandler({verify:async()=>{throw Error('invalid');},query:async()=>{throw Error('unexpected');}});
 assert.equal((await h(req({op:'claim'},false))).status,401);
 assert.equal((await h(req({op:'claim'}))).status,401);
});
test('manual run can verify health, never claim or finish',async()=>{
 let calls=0;const h=createHandler({verify:async()=>({...claims,event_name:'workflow_dispatch'}),query:async(r,op,p)=>{calls++;assert.equal(r,'123:1');assert.equal(op,'health');assert.deepEqual(p,{stage:'ready'});return {ok:true};}});
 assert.equal((await h(req({op:'claim'}))).status,403);
 assert.equal((await h(req({op:'finish',id:'00000000-0000-4000-8000-000000000001',accepted:true}))).status,403);
 assert.equal((await h(req({op:'health',stage:'ready'}))).status,200);assert.equal(calls,1);
});
test('scheduled request permits only fixed operations and validated parameters',async()=>{
 const calls=[];const h=createHandler({verify:async()=>claims,query:async(...a)=>{calls.push(a);return {ok:true};}});
 assert.equal((await h(req({op:'claim',sql:'SELECT *'}))).status,400);
 assert.equal((await h(req({op:'finish',id:'not-uuid',accepted:true}))).status,403);
 assert.equal((await h(req({op:'claim'}))).status,200);assert.deepEqual(calls,[['123:1','claim',{}]]);
});
