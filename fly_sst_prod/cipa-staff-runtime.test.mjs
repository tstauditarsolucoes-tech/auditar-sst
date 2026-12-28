import test from 'node:test';
import assert from 'node:assert/strict';
import {createFlyCipaStaff,cipaStaffConfiguration,CIPA_STAFF_PREFIX} from './cipa-staff-runtime.mjs';

const origin='https://auditar-sst-qa.fly.dev';
const c='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',m='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',member='cccccccc-cccc-4ccc-8ccc-cccccccccccc',meeting='dddddddd-dddd-4ddd-8ddd-dddddddddddd';
const env={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_CIPA_STAFF_QA:'true'};
const req=(tail,{method='GET',data,token='qa.qa.qa',company=c,headers={}}={})=>new Request(origin+CIPA_STAFF_PREFIX+company+'/'+tail,
 {method,headers:{authorization:'Bearer '+token,...(data?{'content-type':'application/json'}:{}),...headers},...(data?{body:JSON.stringify(data)}:{})});
function setup({allowWrite=false,denied=false}={}){
 const calls=[];
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{
  calls.push({subject,sql,args});
  assert.equal(subject,'qa-staff');assert.equal(args[0],c);
  if(sql.includes('cipa_staff_overview_v1')){if(denied)throw Object.assign(Error('forbidden'),{code:'42501'});return {rows:[{result:{ok:true,elections:[],mandateLinks:[]}}]};}
  return {rows:[{result:{ok:true,items:[],item:{id:member,revision:1},companyId:c,mandateId:m}}]};
 });
 const verify=async token=>{if(token!=='qa.qa.qa')throw Error('bad');return 'qa-staff';};
 return {h:createFlyCipaStaff({verify,transaction,origin,allowWrite}),calls};
}

test('CIPA staff stage is a QA-only switch, write only when asked',()=>{
 assert.equal(cipaStaffConfiguration({FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao'},'auditar-sst-qa'),null);
 assert.deepEqual(cipaStaffConfiguration(env,'auditar-sst-qa'),{allowWrite:false});
 assert.deepEqual(cipaStaffConfiguration({...env,SST_CIPA_STAFF_WRITE_QA:'true'},'auditar-sst-qa'),{allowWrite:true});
 for(const [e,app] of [[env,'auditar-sst-prod'],[{...env,FLY_APP_NAME:'auditar-sst-prod'},'auditar-sst-qa'],[{...env,SST_ENVIRONMENT:'producao'},'auditar-sst-qa'],
  [{...env,SST_CIPA_STAFF_QA:'1'},'auditar-sst-qa'],[{...env,SST_CIPA_STAFF_WRITE_QA:'yes'},'auditar-sst-qa'],[{FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_CIPA_STAFF_WRITE_QA:'true'},'auditar-sst-qa']])
  assert.throws(()=>cipaStaffConfiguration(e,app),/cipa_staff_not_configured/);
});

test('reads are revalidated in the same transaction for any company the technician can open',async()=>{
 const a=setup();
 assert.equal(await a.h(new Request(origin+'/api/v1/cipa/member/dashboard')),null);
 for(const tail of ['overview','mandates','mandates/'+m+'/member-profiles','mandates/'+m+'/meetings','mandates/'+m+'/work-actions','mandates/'+m+'/inspection-schedules','meetings/'+meeting+'/attendance','meetings/'+meeting+'/minutes']){
  const r=await a.h(req(tail));
  assert.equal(r.status,200,tail);assert.equal(r.headers.get('cache-control'),'private, no-store');
 }
 // Seven reads plus the overview read itself, each after its own scope check.
 assert.equal(a.calls.filter(x=>x.sql.includes('cipa_staff_overview_v1')).length,9);
 assert.equal(a.calls.filter(x=>!x.sql.includes('cipa_staff_overview_v1')).length,7);
 const b=setup({denied:true});
 assert.equal((await b.h(req('mandates/'+m+'/member-profiles'))).status,403);
 assert.equal(b.calls.filter(x=>!x.sql.includes('cipa_staff_overview_v1')).length,0);
});

test('closed requests never reach the database',async()=>{
 const a=setup();
 assert.equal((await a.h(req('overview',{token:'bad.bad.bad'}))).status,401);
 assert.equal((await a.h(new Request(origin+CIPA_STAFF_PREFIX+c+'/overview'))).status,401);
 assert.equal((await a.h(req('overview',{company:'not-a-company'}))).status,404);
 assert.equal((await a.h(req('unknown'))).status,404);
 assert.equal((await a.h(req('overview',{method:'POST',data:{}}))).status,405);
 assert.equal((await a.h(new Request(origin+CIPA_STAFF_PREFIX+c+'/overview?x=1',{headers:{authorization:'Bearer qa.qa.qa'}}))).status,403);
 assert.equal((await a.h(req('overview',{headers:{origin:'https://evil.example'}}))).status,403);
 assert.equal((await a.h(new Request('https://other.example'+CIPA_STAFF_PREFIX+c+'/overview',{headers:{authorization:'Bearer qa.qa.qa'}}))).status,403);
 // Writes stay off until the write switch; member accounts and photo validation stay off.
 assert.equal((await a.h(req('mandates/'+m+'/member-profiles/'+member,{method:'PUT',data:{baseVersion:0}}))).status,503);
 const w=setup({allowWrite:true});
 assert.equal((await w.h(req('mandates/'+m+'/member-access/'+member+'/activate',{method:'POST',data:{confirmed:true}}))).status,503);
 assert.equal((await w.h(req('observations/'+member+'/recommendation/validate',{method:'POST',data:{status:'Validado'}}))).status,503);
 assert.equal((await w.h(req('mandates/'+m+'/member-profiles/'+member,{method:'PUT',data:{baseVersion:0},headers:{'content-length':'40000'}}))).status,413);
 assert.equal(a.calls.length+w.calls.length,0);
});

test('with the write switch, member profiles are saved through the original router',async()=>{
 const w=setup({allowWrite:true});
 const r=await w.h(req('mandates/'+m+'/member-profiles/'+member,{method:'PUT',data:{baseVersion:0,workerId:'w-1',representation:'Empregados',jobTitle:'Operador',confirmed:true}}));
 assert.equal(r.status,200);
 assert.ok(w.calls[0].sql.includes('cipa_staff_overview_v1'));
 assert.ok(w.calls.slice(1).some(x=>x.sql.includes('cipa_member_profiles_v1')&&x.args.includes('save')));
 // The original router still rejects a malformed profile.
 assert.equal((await w.h(req('mandates/'+m+'/member-profiles/'+member,{method:'PUT',data:{baseVersion:0}}))).status,400);
});
