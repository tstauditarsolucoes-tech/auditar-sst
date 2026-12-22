import test from 'node:test';
import assert from 'node:assert/strict';
import {planLegacySync as guarded} from './legacy-device-sync-qa.mjs';
const generation='synthetic-empty-v1';
function plan(request,user,snapshot){
 const verifiedInstallation={actorId:user?.id,deviceId:request.deviceId,generation,cleanStartVerified:true};
 return guarded(request,user?{...user,verifiedInstallation}:user,{...snapshot,generation});
}
const actor={id:'t1',companyIds:new Set(['a','b']),writeCompanyIds:new Set(['a','b'])};
const edit=(id,companyId)=>({table:'inspections',id,companyId,deleted:false,payload:{company_id:companyId,title:id},localVersion:1,baseServerVersion:0});
const push=(...changes)=>({deviceId:'phone',platform:'android',action:'device_sync_push',syncProtocol:2,changes});
const pull=(sinceVersion,limit=1)=>({deviceId:'pc',action:'device_sync_pull',sinceVersion,limit});
const first=plan(push(edit('1','a'),edit('2','b')) ,actor,{version:40,rows:[]});
const snapshot={version:42,rows:first.writes};
test('global watermark survives restart, company-local versions can coincide',()=>{
 const stored=JSON.parse(JSON.stringify(snapshot));
 stored.rows.forEach(x=>x.nativeVersion=1);
 const a=plan(pull(40),actor,stored).response;
 assert.deepEqual([a.nextVersion,a.hasMore,a.changes[0].companyId],[41,true,'a']);
 const b=plan(pull(a.nextVersion),actor,stored).response;
 assert.deepEqual([b.nextVersion,b.hasMore,b.changes[0].companyId],[42,false,'b']);
 assert.ok(!('nativeVersion' in b.changes[0]));
});
test('hidden records advance cursor without exposure, forged client identity ignored',()=>{
 const r=plan({...pull(40,10),__authUser:actor},{...actor,companyIds:new Set(['a'])},snapshot).response;
 assert.deepEqual(r.changes.map(x=>x.id),['1']);assert.equal(r.nextVersion,42);
 assert.throws(()=>plan(pull(0),null,snapshot),/clean_installation_required/);
});
test('Windows edits and Android offline replay preserve the newer version',()=>{
 const x={...edit('1','a'),baseServerVersion:41,localVersion:2};
 const pc=plan({...push(x),platform:'windows',deviceId:'pc'},actor,snapshot);
 const state={version:43,rows:[snapshot.rows[1],...pc.writes]};
 const retry=plan(push(x),actor,state);
 assert.equal(retry.writes.length,0);assert.equal(retry.response.conflicts[0].serverVersion,43);
 assert.equal(retry.response.conflicts[0].sourceDevice,'pc');
 assert.equal(plan(push(edit('1','a')),actor,state).response.conflicts[0].bootstrap,true);
});
test('tombstones keep scope and do not return deleted payload',()=>{
 const r=plan(push({table:'inspections',id:'1',deleted:true,localVersion:2,baseServerVersion:41}),actor,snapshot);
 assert.equal(r.writes[0].companyId,'a');assert.equal(r.writes[0].payload,null);
});
test('fail closed on unauthorized batch, cursor rollback or lost mapping',()=>{
 assert.throws(()=>plan(push(edit('3','a'),edit('4','c')),actor,snapshot),/forbidden/);
 assert.throws(()=>plan(push(edit('1','b')),actor,snapshot),/scope_mismatch/);
 assert.throws(()=>plan(pull(43),actor,snapshot),/watermark/);
 assert.throws(()=>plan(pull(0),actor,{version:42,rows:[...snapshot.rows,snapshot.rows[0]]}),/ambiguous/);
 assert.throws(()=>plan(push({...edit('3','b'),baseServerVersion:10}),actor,snapshot),/missing_baseline/);
 assert.throws(()=>plan({...push(),syncProtocol:1},actor,snapshot),/unsupported/);
});
test('blank server rejects old queues even with zero cursor and forged enrollment',()=>{
 const empty={generation,version:0,rows:[]};
 const verifiedInstallation={actorId:actor.id,deviceId:'phone',generation,cleanStartVerified:true};
 const old={...push(edit('old','a')),sinceVersion:0,verifiedInstallation};
 assert.throws(()=>guarded(old,actor,empty),/clean_installation_required/);
 for(const mismatch of [{generation:'older'},{deviceId:'old'},{actorId:'another'},{cleanStartVerified:false}]){
  assert.throws(()=>guarded(old,{...actor,verifiedInstallation:{...verifiedInstallation,...mismatch}},empty),/clean_installation_required/);
 }
 assert.deepEqual(empty.rows,[]);
});
test('verified empty installation starts at zero, first new record gets version one',()=>{
 const empty={generation,version:0,rows:[]};
 const user={...actor,verifiedInstallation:{actorId:actor.id,deviceId:'phone',generation,cleanStartVerified:true}};
 const start=guarded({...pull(0),deviceId:'phone'},user,empty);
 assert.deepEqual(start.response,{ok:true,version:0,nextVersion:0,hasMore:false,changes:[]});
 assert.equal(guarded(push(edit('new','a')),user,empty).response.version,1);
});
