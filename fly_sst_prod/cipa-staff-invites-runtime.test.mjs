import test from 'node:test';
import assert from 'node:assert/strict';
import {createFlyCipaStaff,cipaStaffConfiguration,cipaStaffRouteMethod,CIPA_STAFF_PREFIX,CIPA_STAFF_MAX_BODY} from './cipa-staff-runtime.mjs';

const origin='https://auditar-sst-qa.fly.dev';
const c='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',m='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',invite='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';
const env={FLY_APP_NAME:'auditar-sst-qa',SST_ENVIRONMENT:'homologacao',SST_CIPA_STAFF_QA:'true',SST_CIPA_STAFF_WRITE_QA:'true',SST_CIPA_MEMBER_INVITE_QA:'true'};
const req=(tail,{method='GET',data,raw,token='qa.qa.qa',headers={}}={})=>new Request(origin+CIPA_STAFF_PREFIX+c+'/'+tail,
 {method,headers:{authorization:'Bearer '+token,...(data||raw?{'content-type':'application/json'}:{}),...headers},...(data?{body:JSON.stringify(data)}:raw?{body:raw}:{})});
const body={email:'maria@empresa.com',workerId:'w-1',role:'Titular',representation:'Empregados',jobTitle:'Operadora'};
function setup({allowWrite=true,allowInvites=true,denied=false,error=null,syncError=null,syncResult=null}={}){
 const calls=[];
 const transaction=async(subject,fn)=>fn(async(sql,args)=>{
  calls.push({subject,sql,args});
  if(/^(SAVEPOINT|RELEASE SAVEPOINT|ROLLBACK TO SAVEPOINT) cipa_member_link_sync$/.test(sql))return {rows:[]};
  assert.equal(subject,'qa-staff');assert.equal(args[0],c);
  if(sql.includes('cipa_member_invite_v1')&&args[1]==='sync'){if(syncError)throw Object.assign(Error('x'),{code:syncError});return {rows:[{result:syncResult??{ok:true,mandateId:m,status:'active'}}]};}
  if(sql.includes('cipa_staff_overview_v1')){if(denied)throw Object.assign(Error('forbidden'),{code:'42501'});return {rows:[{result:{ok:true,elections:[],mandateLinks:[]}}]};}
  if(sql.includes('cipa_member_invite_v1')){
   if(error)throw Object.assign(Error('x'),{code:error});
   const mode=args[1];
   return {rows:[{result:mode==='list'?{ok:true,companyId:c,mandateId:m,invites:[]}:mode==='save'?{ok:true,id:invite,status:'pending',expiresAt:'2027-01-11T00:00:00Z'}:{ok:true,id:invite,status:'cancelled'}}]};
  }
  if(sql.includes('cipa_mandates_v1'))return {rows:[{result:{ok:true,item:{id:m,revision:1}}}]};
  throw Error('unexpected statement '+sql);
 });
 const verify=async token=>{if(token!=='qa.qa.qa')throw Error('bad');return 'qa-staff';};
 return {h:createFlyCipaStaff({verify,transaction,origin,allowWrite,allowInvites}),calls};
}

test('invitations are a QA switch on top of the CIPA staff stage',()=>{
 assert.deepEqual(cipaStaffConfiguration(env,'auditar-sst-qa'),{allowWrite:true,allowInvites:true});
 const {SST_CIPA_MEMBER_INVITE_QA,...staff}=env;
 assert.deepEqual(cipaStaffConfiguration(staff,'auditar-sst-qa'),{allowWrite:true});
 for(const e of [{...env,SST_CIPA_MEMBER_INVITE_QA:'1'},{...env,SST_CIPA_STAFF_QA:undefined},{...env,SST_CIPA_STAFF_WRITE_QA:undefined}])
  assert.throws(()=>cipaStaffConfiguration(e,'auditar-sst-qa'),/cipa_staff_not_configured/);
 assert.equal(cipaStaffRouteMethod(CIPA_STAFF_PREFIX+c+'/mandates/'+m+'/member-invites','POST'),'POST');
 assert.equal(cipaStaffRouteMethod(CIPA_STAFF_PREFIX+c+'/mandates/'+m+'/member-invites','GET'),'GET');
 assert.equal(cipaStaffRouteMethod(CIPA_STAFF_PREFIX+c+'/member-invites/'+invite+'/cancel','POST'),'POST');
 assert.equal(cipaStaffRouteMethod(CIPA_STAFF_PREFIX+c+'/mandates/'+m,'PUT'),'PUT');
 assert.equal(cipaStaffRouteMethod(CIPA_STAFF_PREFIX+c+'/member-invites','POST'),null);
});

test('the technician lists, invites and cancels after the staff check, with the mandate from the path',async()=>{
 const a=setup();
 let r=await a.h(req('mandates/'+m+'/member-invites'));
 assert.equal(r.status,200);assert.deepEqual((await r.json()).invites,[]);
 r=await a.h(req('mandates/'+m+'/member-invites',{method:'POST',data:body}));
 assert.equal(r.status,200);assert.equal((await r.json()).status,'pending');
 r=await a.h(req('member-invites/'+invite+'/cancel',{method:'POST',data:{}}));
 assert.equal(r.status,200);assert.equal((await r.json()).status,'cancelled');
 const sql=a.calls.filter(x=>x.sql.includes('cipa_member_invite_v1'));
 assert.deepEqual(sql.map(x=>x.args[1]),['list','save','cancel']);
 assert.deepEqual(JSON.parse(sql[0].args[2]),{mandateId:m});
 assert.deepEqual(JSON.parse(sql[1].args[2]),{mandateId:m,...body});
 assert.deepEqual(JSON.parse(sql[2].args[2]),{id:invite});
 // Every SQL call follows its own staff check in the same transaction.
 assert.equal(a.calls.filter(x=>x.sql.includes('cipa_staff_overview_v1')).length,3);
 assert.ok(a.calls.every((x,i)=>!x.sql.includes('cipa_member_invite_v1')||a.calls[i-1].sql.includes('cipa_staff_overview_v1')));
});

test('invitation bodies are closed and errors keep their meaning',async()=>{
 const a=setup();
 for(const data of [{...body,extra:1},{...body,email:1},{...body,workerId:''},{...body,email:'x'.repeat(255)},{...body,jobTitle:'x'.repeat(161)},{email:'a@b.co'}])
  assert.equal((await a.h(req('mandates/'+m+'/member-invites',{method:'POST',data}))).status,400,JSON.stringify(data).slice(0,40));
 assert.equal((await a.h(req('mandates/'+m+'/member-invites',{method:'POST',raw:'{"email":'}))).status,400);
 assert.equal((await a.h(req('member-invites/'+invite+'/cancel',{method:'POST',data:{id:invite}}))).status,400);
 assert.equal((await a.h(req('mandates/'+m+'/member-invites',{method:'POST',raw:JSON.stringify({...body,jobTitle:'x'.repeat(5000)})}))).status,413);
 assert.equal(a.calls.length,0);
 for(const [code,status,error] of [['23505',409,'invitation_conflict'],['22023',400,'invalid_invitation'],['42501',403,'forbidden'],['XX000',503,'central_unavailable']]){
  const r=await setup({error:code}).h(req('mandates/'+m+'/member-invites',{method:'POST',data:body}));
  assert.equal(r.status,status);assert.equal((await r.json()).error,error);
 }
 const d=setup({denied:true});
 assert.equal((await d.h(req('mandates/'+m+'/member-invites'))).status,403);
 assert.equal(d.calls.filter(x=>x.sql.includes('cipa_member_invite_v1')).length,0);
});

test('invitations and mandate writes stay off without their switches',async()=>{
 let a=setup({allowInvites:false});
 assert.equal((await a.h(req('mandates/'+m+'/member-invites'))).status,503);
 assert.equal((await a.h(req('mandates/'+m+'/member-invites',{method:'POST',data:body}))).status,503);
 a=setup({allowWrite:false});
 assert.equal((await a.h(req('mandates/'+m+'/member-invites'))).status,200);
 assert.equal((await a.h(req('mandates/'+m+'/member-invites',{method:'POST',data:body}))).status,503);
 assert.equal((await a.h(req('member-invites/'+invite+'/cancel',{method:'POST',data:{}}))).status,503);
 assert.equal((await a.h(req('mandates/'+m,{method:'PUT',data:{baseVersion:0}}))).status,503);
 assert.equal((await a.h(req('mandates/'+m+'/member-invites',{method:'PUT',data:body}))).status,405);
 assert.equal((await a.h(req('member-invites/'+invite+'/cancel'))).status,405);
});

test('the technician saves a mandate through the original router and SQL',async()=>{
 const a=setup();
 const data={baseVersion:0,establishmentKey:'matriz',title:'CIPA 2027',startsOn:'2027-01-01',endsOn:'2027-12-31',status:'active',notes:''};
 const r=await a.h(req('mandates/'+m,{method:'PUT',data}));
 assert.equal(r.status,200);assert.equal((await r.json()).item.id,m);
 const save=a.calls.find(x=>x.sql.includes('cipa_mandates_v1'));
 assert.deepEqual(save.args.slice(1,3),['save',m]);assert.deepEqual(JSON.parse(save.args[3]),data);
 assert.ok(a.calls[a.calls.indexOf(save)-1].sql.includes('cipa_staff_overview_v1'));
 assert.ok(CIPA_STAFF_MAX_BODY>=32000);
});

test('the technician ends a member access: closed empty body, mandate and member from the path, after the staff check',async()=>{
 const member='dddddddd-dddd-4ddd-8ddd-dddddddddddd',path='mandates/'+m+'/members/'+member+'/revoke';
 assert.equal(cipaStaffRouteMethod(CIPA_STAFF_PREFIX+c+'/'+path,'POST'),'POST');
 assert.equal(cipaStaffRouteMethod(CIPA_STAFF_PREFIX+c+'/'+path,'GET'),'POST');
 const a=setup();
 const r=await a.h(req(path,{method:'POST',data:{}}));
 assert.equal(r.status,200);
 const calls=a.calls.filter(x=>x.sql.includes('cipa_member_invite_v1'));
 assert.equal(calls.length,1);assert.equal(calls[0].args[1],'revoke');assert.deepEqual(JSON.parse(calls[0].args[2]),{mandateId:m,id:member});
 assert.ok(a.calls[0].sql.includes('cipa_staff_overview_v1'));
 for(const data of [{id:member},{mandateId:m},[]])assert.equal((await a.h(req(path,{method:'POST',data}))).status,400);
 assert.equal((await a.h(req(path,{method:'POST',raw:'{'}))).status,400);
 assert.equal((await a.h(req(path))).status,405);
 assert.equal((await a.h(req('mandates/'+m+'/members/not-a-uuid/revoke',{method:'POST',data:{}}))).status,404);
 assert.equal((await setup({error:'23505'}).h(req(path,{method:'POST',data:{}}))).status,409);
 assert.equal((await setup({error:'42501'}).h(req(path,{method:'POST',data:{}}))).status,403);
 assert.equal((await setup({denied:true}).h(req(path,{method:'POST',data:{}}))).status,403);
 assert.equal((await setup({allowInvites:false}).h(req(path,{method:'POST',data:{}}))).status,503);
 assert.equal((await setup({allowInvites:true,allowWrite:false}).h(req(path,{method:'POST',data:{}}))).status,503);
});

test('a saved mandate always brings the member links along in the same transaction, or nothing is saved',async()=>{
 const data={baseVersion:1,establishmentKey:'matriz',title:'CIPA 2027',startsOn:'2027-01-01',endsOn:'2027-06-30',status:'ended',notes:''};
 const order=a=>a.calls.map(x=>x.sql.includes('cipa_staff_overview_v1')?'scope':x.sql.includes('cipa_mandates_v1')?'save':x.sql.includes('cipa_member_invite_v1')?'sync:'+x.args[1]:x.sql);
 let a=setup();
 assert.equal((await a.h(req('mandates/'+m,{method:'PUT',data}))).status,200);
 assert.deepEqual(order(a),['scope','save','sync:sync']);
 assert.deepEqual(JSON.parse(a.calls[2].args[2]),{mandateId:m});
 // Review CICLO-04: no "older central" fallback. A failed sync fails the save.
 for(const code of ['22023','42501','XX000']){
  a=setup({syncError:code});
  assert.notEqual((await a.h(req('mandates/'+m,{method:'PUT',data}))).status,200,code);
 }
 for(const syncResult of [{ok:false},{ok:true,mandateId:'cccccccc-cccc-4ccc-8ccc-cccccccccccc',status:'ended'},null]){
  a=setup({syncResult:syncResult??{}});
  assert.notEqual((await a.h(req('mandates/'+m,{method:'PUT',data}))).status,200,JSON.stringify(syncResult));
 }
 // The links follow the mandate even with invitations switched off.
 a=setup({allowInvites:false});
 assert.equal((await a.h(req('mandates/'+m,{method:'PUT',data}))).status,200);
 assert.deepEqual(order(a),['scope','save','sync:sync']);
});
