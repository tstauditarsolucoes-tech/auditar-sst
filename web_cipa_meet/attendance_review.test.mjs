import test from 'node:test';
import assert from 'node:assert/strict';
import {attendanceReviewPreview,buildAttendanceMinuteDraft} from './attendance_review.mjs';
const date='2026-11-30T12:00:00.000Z';
function fixture(){
  const companyId='A',mandateId='M',meetingId='R',minuteId='D';
  return {staff:{id:'TST',authorized:true,companyId,mandateId},
    meeting:{id:meetingId,companyId,mandateId,mode:'hybrid',conferenceRecord:'conferenceRecords/abc',
      roster:[{memberId:'one',companyId,mandateId,displayName:'Membro um'},
        {memberId:'two',companyId,mandateId,displayName:'Membro dois'}]},
    minute:{id:minuteId,companyId,mandateId,meetingId,status:'Em revisão',
      content:'RASCUNHO EDUCATIVO — conteúdo de teste'},
    snapshot:{companyId,mandateId,meetingId,status:'ended',source:'google_meet',
      conferenceRecord:'conferenceRecords/abc',checkedAt:date,rows:[
        {memberId:'one',observed:true,status:'observed_online',currentlyConnected:false,
          firstEntry:'2026-11-30T10:00:00Z',lastExit:'2026-11-30T11:00:00Z',durationSeconds:3000},
        {memberId:'two',observed:false,status:'not_observed_online',currentlyConnected:false,
          firstEntry:null,lastExit:null,durationSeconds:0}],
      unmatched:[{participantRef:'conferenceRecords/abc/participants/anon',observed:true,
        displayName:'Nome privado de convidado'}]}};
}
const args=c=>({actor:{id:'TST'},meetingId:'R',minuteId:'D',loadAuthorizedContext:async()=>c});
const decisions=[{memberId:'one',status:'present_online'},
  {memberId:'two',status:'present_in_person',note:'Confirmado pelo secretário.'}];
async function review(c=fixture(),extra={}){
  const a=args(c),p=await attendanceReviewPreview(a);
  return buildAttendanceMinuteDraft({...a,expectedRevision:p.revision,decisions,
    unidentifiedReviewNote:'Convidado não vinculado; identidade não presumida.',...extra});
}
test('produces a review annex, not a signed minute or an unidentified name',async()=>{
  const r=await review();
  assert.equal(r.official,false);
  assert.equal(r.requiresSignature,true);
  assert.match(r.annexText,/50 min 0 s/);
  assert.match(r.annexText,/presencial informada/);
  assert.doesNotMatch(r.annexText,/Nome privado/);
  assert.equal(r.unidentifiedCount,1);
});
test('denies wrong tenant, mandate, minute, staff and conference',async()=>{
  for(const modify of [c=>c.staff.companyId='B',c=>c.staff.authorized=false,
    c=>c.minute.mandateId='B',c=>c.minute.meetingId='S',
    c=>c.snapshot.conferenceRecord='conferenceRecords/other']){
    const c=fixture();modify(c);await assert.rejects(attendanceReviewPreview(args(c)));
  }
});
test('ongoing session cannot be attached to a minute',async()=>{
  const c=fixture();c.snapshot.status='active';
  await assert.rejects(attendanceReviewPreview(args(c)),/MEETING_NOT_ENDED/);
});
test('unverified online identity cannot be marked as verified attendance',async()=>{
  await assert.rejects(review(fixture(),{decisions:[decisions[0],{memberId:'two',status:'present_online'}]}),/NO_VERIFIED_ONLINE_EVIDENCE/);
});
test('absence must be explicit and justified; no absence inferred',async()=>{
  await assert.rejects(review(fixture(),{decisions:[decisions[0],{memberId:'two',status:'absent'}]}),/REASON_REQUIRED/);
  const r=await review(fixture(),{decisions:[decisions[0],{memberId:'two',status:'unverified',note:'Ainda falta conferir.'}]});
  assert.equal(r.pendingVerification,true);
});
test('requires complete review and note on unidentified participants',async()=>{
  await assert.rejects(review(fixture(),{decisions:[decisions[0]]}),/REVIEW_ALL_MEMBERS/);
  await assert.rejects(review(fixture(),{unidentifiedReviewNote:''}),/REVIEW_UNIDENTIFIED/);
});
test('stale snapshot or minute revision is rejected',async()=>{
  const c=fixture(),a=args(c),p=await attendanceReviewPreview(a);
  c.minute.content+=' alterado';
  await assert.rejects(buildAttendanceMinuteDraft({...a,expectedRevision:p.revision,decisions}),/STALE_REVIEW/);
});
test('malformed or duplicate roster and impossible duration are rejected',async()=>{
  const a=fixture();a.snapshot.rows[0].durationSeconds=3601;
  await assert.rejects(attendanceReviewPreview(args(a)),/INVALID_ATTENDANCE_ROW/);
  const b=fixture();b.snapshot.rows[1]=b.snapshot.rows[0];
  await assert.rejects(attendanceReviewPreview(args(b)),/INVALID_ATTENDANCE_ROW/);
});
