import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {randomBytes} from 'node:crypto';
import {mkdtempSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {createAttendanceStore} from './attendance_store.mjs';

const scope={companyId:'A',mandateId:'M',meetingId:'R',minuteId:'D'};
const context=()=>({
  meeting:{id:'R',companyId:'A',mandateId:'M',mode:'online',conferenceRecord:'conferenceRecords/abc',
    roster:[{memberId:'one',companyId:'A',mandateId:'M',displayName:'Nome de teste privado'}]},
  minute:{id:'D',companyId:'A',mandateId:'M',meetingId:'R',status:'Em revisão',content:'RASCUNHO EDUCATIVO — conteúdo privado'},
  snapshot:{companyId:'A',mandateId:'M',meetingId:'R',source:'google_meet',status:'ended',
    conferenceRecord:'conferenceRecords/abc',checkedAt:'2026-11-30T12:00:00Z',
    rows:[{memberId:'one',observed:true,status:'observed_online',currentlyConnected:false,
      firstEntry:'2026-11-30T10:00:00Z',lastExit:'2026-11-30T11:00:00Z',durationSeconds:3000}],unmatched:[]}
});
const authorize=(actor,s)=>actor==='staff'&&s.companyId==='A'&&s.mandateId==='M'?
  {id:'TST',authorized:true,companyId:'A',mandateId:'M'}:null;
const input=p=>({expectedVersion:p.contextVersion,expectedRevision:p.revision,
  decisions:[{memberId:'one',status:'present_online'}]});
function fixture(){
  const db=new DatabaseSync(':memory:');
  return {db,store:createAttendanceStore({db,key:randomBytes(32),authorize})};
}
test('persistent encrypted storage across restart and duplicate save',async()=>{
  const dir=mkdtempSync(join(tmpdir(),'cipa-'));const file=join(dir,'test.sqlite'),key=randomBytes(32);
  let db=new DatabaseSync(file);
  try{
    let store=createAttendanceStore({db,key,authorize});
    assert.equal(store.stageTrusted(scope,context()),1);
    assert.equal(store.stageTrusted(scope,context()),1);
    const p=await store.preview('staff',scope);
    const a=await store.save('staff',scope,input(p));
    assert.equal(a.duplicate,false);assert.equal(a.official,false);
    assert.equal((await store.save('staff',scope,input(p))).duplicate,true);
    const raw=JSON.stringify(db.prepare('SELECT * FROM cipa_attendance_context_v1').all())+
      JSON.stringify(db.prepare('SELECT * FROM cipa_attendance_review_v1').all());
    assert.doesNotMatch(raw,/Nome de teste privado|conteúdo privado/);
    db.close();db=new DatabaseSync(file);
    store=createAttendanceStore({db,key,authorize});
    assert.equal(store.currentReviews('staff',scope).length,1);
    assert.match(store.currentReviews('staff',scope)[0].annexText,/Nome de teste privado/);
    const wrong=createAttendanceStore({db,key:randomBytes(32),authorize});
    assert.throws(()=>wrong.currentReviews('staff',scope));
  }finally{db.close();rmSync(dir,{recursive:true,force:true});}
});
test('reject wrong company, member account and mismatched trusted context',async()=>{
  const {db,store}=fixture();try{
    store.stageTrusted(scope,context());
    await assert.rejects(store.preview('member',scope),/ACCESS_DENIED/);
    await assert.rejects(store.preview('staff',{...scope,companyId:'B'}),/ACCESS_DENIED/);
    assert.throws(()=>store.stageTrusted({...scope,mandateId:'X'},context()),/CONTEXT_SCOPE_MISMATCH/);
    assert.throws(()=>store.currentReviews('member',scope),/ACCESS_DENIED/);
  }finally{db.close();}
});
test('changed source blocks stale save; prior annex not shown as current',async()=>{
  const {db,store}=fixture();try{
    store.stageTrusted(scope,context());
    const p=await store.preview('staff',scope);
    await store.save('staff',scope,input(p));
    const c=context();c.minute.content+=' atualizado';
    assert.equal(store.stageTrusted(scope,c),2);
    await assert.rejects(store.save('staff',scope,input(p)),/STALE_CONTEXT/);
    assert.equal(store.currentReviews('staff',scope).length,0);
    assert.equal(db.prepare('SELECT count(*) AS n FROM cipa_attendance_review_v1').get().n,1);
  }finally{db.close();}
});
test('recheck authorization before writing',async()=>{
  const db=new DatabaseSync(':memory:');let allow=true;
  try{
    const store=createAttendanceStore({db,key:randomBytes(32),authorize:(a,s)=>allow?authorize(a,s):null});
    store.stageTrusted(scope,context());
    const p=await store.preview('staff',scope);
    const writing=store.save('staff',scope,input(p));allow=false;
    await assert.rejects(writing,/ACCESS_DENIED/);
    assert.equal(db.prepare('SELECT count(*) AS n FROM cipa_attendance_review_v1').get().n,0);
  }finally{db.close();}
});
test('modification during review blocks commit',async()=>{
  const {db,store}=fixture();try{
    store.stageTrusted(scope,context());
    const p=await store.preview('staff',scope);
    const writing=store.save('staff',scope,input(p));
    const c=context();c.minute.content+=' atualizado';
    store.stageTrusted(scope,c);
    await assert.rejects(writing,/STALE_CONTEXT/);
  }finally{db.close();}
});
