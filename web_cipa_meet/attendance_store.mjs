// Server-only encrypted SQLite repository for CIPA attendance review.
// A local homologation store, NOT the live Apps Script Central.
// The host MUST supply trusted context and synchronous authorization, and
// invalidate/refresh it whenever the Central changes. Never expose stageTrusted
// as a public HTTP route. No Google credentials are stored here.
import {createCipheriv,createDecipheriv,randomBytes,createHash} from 'node:crypto';
import {attendanceReviewPreview,buildAttendanceMinuteDraft} from './attendance_review.mjs';

const id=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{1,150}$/.test(x);
function scopeOf(x){
  const s={companyId:x?.companyId,mandateId:x?.mandateId,meetingId:x?.meetingId,minuteId:x?.minuteId};
  if(!Object.values(s).every(id))throw Error('INVALID_SCOPE');
  return s;
}
const scopeKey=s=>JSON.stringify(Object.values(s));
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
export function createAttendanceStore({db,key,authorize,now=()=>new Date().toISOString()}){
  if(!Buffer.isBuffer(key)||key.length!==32||typeof authorize!=='function')
    throw Error('STORE_CONFIGURATION_REQUIRED');
  const secret=Buffer.from(key);
  db.exec('PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;');
  db.exec(
    'CREATE TABLE IF NOT EXISTS cipa_attendance_context_v1 ('+
    'scope TEXT PRIMARY KEY, version INTEGER NOT NULL, fingerprint TEXT NOT NULL, sealed TEXT NOT NULL);'+
    'CREATE TABLE IF NOT EXISTS cipa_attendance_review_v1 ('+
    'scope TEXT NOT NULL, version INTEGER NOT NULL, review_id TEXT NOT NULL, sealed TEXT NOT NULL,'+
    'PRIMARY KEY(scope,review_id), FOREIGN KEY(scope) REFERENCES cipa_attendance_context_v1(scope));'
  );
  const contextRow=db.prepare('SELECT version,fingerprint,sealed FROM cipa_attendance_context_v1 WHERE scope=?');
  const insertContext=db.prepare('INSERT INTO cipa_attendance_context_v1(scope,version,fingerprint,sealed) VALUES(?,?,?,?) ON CONFLICT(scope) DO UPDATE SET version=excluded.version,fingerprint=excluded.fingerprint,sealed=excluded.sealed');
  const insertReview=db.prepare('INSERT OR IGNORE INTO cipa_attendance_review_v1(scope,version,review_id,sealed) VALUES(?,?,?,?)');
  const list=db.prepare('SELECT review_id,sealed FROM cipa_attendance_review_v1 WHERE scope=? AND version=? ORDER BY rowid DESC LIMIT 50');
  function seal(value,aad){
    const iv=randomBytes(12),c=createCipheriv('aes-256-gcm',secret,iv);
    c.setAAD(Buffer.from(aad));
    const body=Buffer.concat([c.update(JSON.stringify(value),'utf8'),c.final()]);
    return Buffer.concat([iv,c.getAuthTag(),body]).toString('base64');
  }
  function open(value,aad){
    const bytes=Buffer.from(value,'base64');
    const d=createDecipheriv('aes-256-gcm',secret,bytes.subarray(0,12));
    d.setAAD(Buffer.from(aad));d.setAuthTag(bytes.subarray(12,28));
    return JSON.parse(Buffer.concat([d.update(bytes.subarray(28)),d.final()]).toString('utf8'));
  }
  const contextAad=(k,v)=>JSON.stringify(['context',k,v]);
  const reviewAad=(k,v,r)=>JSON.stringify(['review',k,v,r]);
  function transaction(fn){
    db.exec('BEGIN IMMEDIATE');
    try{const result=fn();db.exec('COMMIT');return result;}
    catch(e){db.exec('ROLLBACK');throw e;}
  }
  function staffFor(actor,s){
    const staff=authorize(actor,{...s});
    if(!staff||staff.authorized!==true||!id(staff.id)||
       staff.companyId!==s.companyId||staff.mandateId!==s.mandateId)
      throw Error('ACCESS_DENIED');
    return {id:staff.id,authorized:true,companyId:s.companyId,mandateId:s.mandateId};
  }
  function load(actor,s){
    const staff=staffFor(actor,s),k=scopeKey(s),row=contextRow.get(k);
    if(!row)throw Error('CONTEXT_NOT_AVAILABLE');
    const context=open(row.sealed,contextAad(k,row.version));
    return {context:{...context,staff},version:row.version,k};
  }
  function stageTrusted(scope,{meeting,minute,snapshot}){
    const s=scopeOf(scope),k=scopeKey(s);
    for(const record of [meeting,minute,snapshot]){
      if(!record||record.companyId!==s.companyId||record.mandateId!==s.mandateId)
        throw Error('CONTEXT_SCOPE_MISMATCH');
    }
    if(meeting.id!==s.meetingId||minute.id!==s.minuteId||
      minute.meetingId!==s.meetingId||snapshot.meetingId!==s.meetingId)
      throw Error('CONTEXT_SCOPE_MISMATCH');
    // Clone trusted values. Never store arbitrary extra fields (e.g. tokens).
    const ctx={
      meeting:{id:meeting.id,companyId:s.companyId,mandateId:s.mandateId,mode:meeting.mode,
        conferenceRecord:meeting.conferenceRecord,roster:meeting.roster.map(r=>({
          memberId:r.memberId,companyId:r.companyId,mandateId:r.mandateId,displayName:r.displayName}))},
      minute:{id:minute.id,companyId:s.companyId,mandateId:s.mandateId,meetingId:s.meetingId,
        content:minute.content,status:minute.status,reviewedAt:minute.reviewedAt??null},
      snapshot:{meetingId:s.meetingId,companyId:s.companyId,mandateId:s.mandateId,
        source:snapshot.source,status:snapshot.status,conferenceRecord:snapshot.conferenceRecord,
        checkedAt:snapshot.checkedAt,rows:snapshot.rows.map(r=>({
          memberId:r.memberId,observed:r.observed,status:r.status,currentlyConnected:r.currentlyConnected,
          firstEntry:r.firstEntry,lastExit:r.lastExit,durationSeconds:r.durationSeconds})),
        unmatched:snapshot.unmatched.map(r=>({participantRef:r.participantRef,observed:r.observed}))}
    };
    const fingerprint=hash(ctx);
    return transaction(()=>{
      const previous=contextRow.get(k);
      if(previous?.fingerprint===fingerprint)return previous.version;
      const v=(previous?.version??0)+1;
      insertContext.run(k,v,fingerprint,seal(ctx,contextAad(k,v)));
      return v;
    });
  }
  async function preview(actor,scope){
    const s=scopeOf(scope),loaded=load(actor,s);
    const result=await attendanceReviewPreview({actor,meetingId:s.meetingId,minuteId:s.minuteId,
      loadAuthorizedContext:async()=>loaded.context});
    return {...result,contextVersion:loaded.version};
  }
  async function save(actor,scope,{expectedVersion,expectedRevision,decisions,unidentifiedReviewNote}){
    const s=scopeOf(scope),loaded=load(actor,s);
    if(loaded.version!==expectedVersion)throw Error('STALE_CONTEXT');
    const result=await buildAttendanceMinuteDraft({actor,meetingId:s.meetingId,minuteId:s.minuteId,
      expectedRevision,decisions,unidentifiedReviewNote,loadAuthorizedContext:async()=>loaded.context});
    const reviewId=hash({version:loaded.version,result});
    return transaction(()=>{
      const staff=staffFor(actor,s);
      if(staff.id!==result.reviewedBy)throw Error('ACCESS_DENIED');
      if(contextRow.get(loaded.k)?.version!==expectedVersion)throw Error('STALE_CONTEXT');
      const record={...result,reviewId,savedAt:now(),contextVersion:expectedVersion};
      const write=insertReview.run(loaded.k,expectedVersion,reviewId,
        seal(record,reviewAad(loaded.k,expectedVersion,reviewId)));
      return {reviewId,duplicate:Number(write.changes)===0,official:false};
    });
  }
  function currentReviews(actor,scope){
    const s=scopeOf(scope),loaded=load(actor,s);
    return list.all(loaded.k,loaded.version).map(r=>
      open(r.sealed,reviewAad(loaded.k,loaded.version,r.review_id)));
  }
  return {stageTrusted,preview,save,currentReviews};
}
