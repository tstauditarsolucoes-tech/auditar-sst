import test from 'node:test';
import assert from 'node:assert/strict';
import {createManagementSnapshotCheckRouter} from './management-snapshot-check-router.mjs';
import {createHash} from 'node:crypto';
import {serializeManagementData} from './management-original-template.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',other='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
function fixture(){
 const zeros=keys=>Object.fromEntries(keys.split(' ').map(k=>[k,0]));
 return {
 company:{id:company,name:'Empresa QA',city:'Teresina',uf:'PI'},
 summary:{...zeros('ncPending ncInProgress ncAwaiting ncOverdue overdue'),conformity:null},
 workforceSummary:zeros('activeWorkers'),trainingSummary:zeros('current total'),
 extinguisherSummary:zeros('current dueSoon expired irregular maintenance missingLocations total'),
 safetyObservationSummary:zeros('acts conditions criticalOrOverdue open resolved total'),
 improvementSummary:zeros('inProgress planned realized suggested total withBeforeAfter'),
 agendaSummary:zeros('completed next7Days overdue today'),
 periodComparison:{currentSummary:{conformity:null,inspections:0},previousSummary:{conformity:null,inspections:0},currentMetrics:zeros('expiredTrainings openNc overdueActions'),previousMetrics:zeros('expiredTrainings openNc overdueActions')},
 sstScore:{value:null,previousValue:null,isCurrentMonth:true},updatedAt:'2026-12-08T00:00:00Z',
 ...Object.fromEntries('agenda companySectors extinguishers improvements missingRequiredTrainings monthlyTrend openNonConformities pendingActions recentActivities recentInspections safetyObservations sectors trainingRecords trainingAlerts'.split(' ').map(k=>[k,[]]))
 };
}
const profile={ok:true,account:'qa',role:'tecnico',companies:[{id:company,role:'technician'}]};
function router({enabled=true,p=profile}={}){
 return createManagementSnapshotCheckRouter({enabled,verify:async()=> 'qa',transaction:async(subject,fn)=>{
  assert.equal(subject,'qa');
  return fn(async(sql,args)=>{assert.equal(sql,'SELECT auditar_sst.device_session() AS result');assert.deepEqual(args,[]);return {rows:[{result:p}]};});
 }});
}
function req({id=company,snapshot=fixture(),confirmed=true,privacy=true,auth=true}={}){
 return new Request('https://qa.example/api/v1/companies/'+id+'/management-snapshot/check',{method:'POST',headers:{'Content-Type':'application/json',...(auth?{Authorization:'Bearer a.b.c'}:{})},body:JSON.stringify({snapshot,confirmed,reviewedForPrivacy:privacy})});
}
test('disabled by default and staff membership required',async()=>{
 assert.equal((await router({enabled:false})(req())).status,503);
 assert.equal((await router()(req({auth:false}))).status,401);
 assert.equal((await router()(req({id:other}))).status,403);
 assert.equal((await router({p:{...profile,role:'cliente'}})(req())).status,403);
 assert.equal((await router({p:{...profile,companies:[]}})(req())).status,403);
});
test('requires explicit confirmation and rejects wrong scope or incomplete/private fields',async()=>{
 assert.equal((await router()(req({confirmed:false}))).status,400);
 assert.equal((await router()(req({privacy:false}))).status,400);
 const p=fixture();p.company.id=other;
 assert.equal((await router()(req({snapshot:p}))).status,422);
 p.company.id=company;p.medicalExams=[];
 assert.equal((await router()(req({snapshot:p}))).status,422);
 delete p.medicalExams;delete p.trainingAlerts;
 assert.equal((await router()(req({snapshot:p}))).status,422);
});
test('validated response returns digest only, never stores or publishes',async()=>{
 const p=fixture();const res=await router()(req({snapshot:p}));
 assert.equal(res.status,200);assert.equal(res.headers.get('cache-control'),'private, no-store');
 const data=await res.json();
 assert.deepEqual(data,{ok:true,companyId:company,sha256:createHash('sha256').update(serializeManagementData(p)).digest('hex'),size:Buffer.byteLength(serializeManagementData(p)),validation:'minimum_contract_only',stored:false,published:false});
});

test('draft routes default closed, require membership, and return only metadata',async()=>{
 const snapshot=fixture();
 let revision=0,stored=null;
 const make=({draftEnabled=true,p=profile}={})=>createManagementSnapshotCheckRouter({
  draftEnabled,verify:async()=> 'qa',transaction:async(subject,fn)=>fn(async(sql,args)=>{
   if(sql.includes('device_session'))return {rows:[{result:p}]};
   assert.ok(sql.includes('management_snapshot_draft_v1'));assert.equal(args[0],company);
   const [,mode,base,raw]=args;
   if(mode==='save'){
    const hash=createHash('sha256').update(raw).digest('hex');
    if(stored!==raw&&base!==revision)return {rows:[{result:{ok:false,code:'DRAFT_CONFLICT',companyId:company,revision,published:false}}]};
    if(stored!==raw){revision++;stored=raw;}
    return {rows:[{result:{ok:true,companyId:company,revision,sha256:hash,published:false}}]};
   }
   assert.equal(mode,'metadata');
   return {rows:[{result:{ok:true,companyId:company,revision,sha256:stored===null?null:createHash('sha256').update(stored).digest('hex'),published:false}}]};
  })
 });
 const request=(method,base=0,payload=snapshot)=>new Request('https://qa.example/api/v1/companies/'+company+'/management-snapshot/draft',{method,headers:{Authorization:'Bearer a.b.c','Content-Type':'application/json'},...(method==='PUT'?{body:JSON.stringify({baseRevision:base,snapshot:payload,confirmed:true,reviewedForPrivacy:true})}:{})});
 assert.equal((await make({draftEnabled:false})(request('GET'))).status,503);
 assert.equal((await make({p:{...profile,companies:[]}})(request('PUT'))).status,403);
 assert.equal((await (await make()(request('GET'))).json()).revision,0);
 const first=await make()(request('PUT'));assert.equal(first.status,200);
 const saved=await first.json();assert.equal(saved.stored,true);assert.equal(saved.published,false);assert.equal(saved.revision,1);
 assert.equal((await (await make()(request('PUT'))).json()).revision,1);
 const changed=structuredClone(snapshot);changed.summary.ncPending=1;
 assert.equal((await make()(request('PUT',0,changed))).status,409);
 assert.equal((await (await make()(request('PUT',1,changed))).json()).revision,2);
 const metadata=await (await make()(request('GET'))).json();
 assert.equal(metadata.revision,2);assert.equal(metadata.snapshot,undefined);
 const invalid=structuredClone(snapshot);invalid.workforceDetails=[];
 assert.equal((await make()(request('PUT',2,invalid))).status,422);
 assert.equal(revision,2);
});
