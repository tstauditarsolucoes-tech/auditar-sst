// Server-only review of a trusted Meet attendance snapshot.
// Host must load and authorize from its own storage on every call.
// Never pass a browser-provided roster, snapshot, minute or staff identity.
import {createHash} from 'node:crypto';
const validId=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{1,150}$/.test(x);
const clean=(v,n)=>{
  if(typeof v!=='string'||v.length>n||/[\r\n\u0000-\u001f\u007f]/.test(v))throw Error('INVALID_TEXT');
  return v.trim();
};
const stamp=x=>{
  if(typeof x!=='string'||!Number.isFinite(Date.parse(x)))throw Error('INVALID_TIME');
  return new Date(x).toISOString();
};
function digest(v){return createHash('sha256').update(JSON.stringify(v)).digest('hex');}
function snapshotData(context,meetingId,minuteId){
  const {meeting:m,minute:d,snapshot:s,staff}=context??{};
  if(!staff||staff.authorized!==true||!validId(staff.id)||
    !m||m.id!==meetingId||!validId(m.companyId)||!validId(m.mandateId)||
    staff.companyId!==m.companyId||staff.mandateId!==m.mandateId||
    !d||d.id!==minuteId||d.meetingId!==meetingId||
    d.companyId!==m.companyId||d.mandateId!==m.mandateId||
    !['Recebida','Em revisão','Devolvida','Pronta para formalização'].includes(d.status))
    throw Error('ACCESS_DENIED');
  if(!['online','hybrid'].includes(m.mode)||!s||s.source!=='google_meet'||
    s.meetingId!==meetingId||s.companyId!==m.companyId||s.mandateId!==m.mandateId||
    typeof m.conferenceRecord!=='string'||!/^conferenceRecords\/[A-Za-z0-9_-]+$/.test(m.conferenceRecord)||
    s.conferenceRecord!==m.conferenceRecord)
    throw Error('ATTENDANCE_SCOPE_MISMATCH');
  if(s.status!=='ended')throw Error('MEETING_NOT_ENDED');
  if(!Array.isArray(m.roster)||!Array.isArray(s.rows)||!Array.isArray(s.unmatched)||
    m.roster.length<1||m.roster.length>200||s.rows.length!==m.roster.length||s.unmatched.length>500)
    throw Error('INVALID_ROSTER');
  const checkedAt=stamp(s.checkedAt);
  const roster=new Map();
  for(const r of m.roster){
    if(!validId(r.memberId)||r.companyId!==m.companyId||r.mandateId!==m.mandateId||roster.has(r.memberId))
      throw Error('INVALID_ROSTER');
    const displayName=clean(r.displayName,150);
    if(!displayName)throw Error('INVALID_ROSTER');
    roster.set(r.memberId,displayName);
  }
  const seen=new Set();
  const rows=s.rows.map(r=>{
    if(!roster.has(r.memberId)||seen.has(r.memberId)||typeof r.observed!=='boolean'||
      r.currentlyConnected!==false||r.status!==(r.observed?'observed_online':'not_observed_online')||
      !Number.isInteger(r.durationSeconds)||r.durationSeconds<0||r.durationSeconds>86400||
      (!r.observed&&(r.durationSeconds!==0||r.firstEntry!=null||r.lastExit!=null)))
      throw Error('INVALID_ATTENDANCE_ROW');
    seen.add(r.memberId);
    const firstEntry=r.observed?stamp(r.firstEntry):null;
    const lastExit=r.observed?stamp(r.lastExit):null;
    if(r.observed&&(Date.parse(firstEntry)>Date.parse(lastExit)||Date.parse(lastExit)>Date.parse(checkedAt)||
        r.durationSeconds*1000>Date.parse(lastExit)-Date.parse(firstEntry)))
      throw Error('INVALID_ATTENDANCE_ROW');
    return {memberId:r.memberId,displayName:roster.get(r.memberId),observed:r.observed,
      firstEntry,lastExit,durationSeconds:r.durationSeconds};
  }).sort((a,b)=>a.memberId.localeCompare(b.memberId));
  // Unmatched names are intentionally omitted from the minute; no inference from names.
  const refs=new Set();
  const unidentified=s.unmatched.map(r=>{
    if(typeof r.participantRef!=='string'||!r.participantRef.startsWith(m.conferenceRecord+'/participants/')||
        refs.has(r.participantRef)||typeof r.observed!=='boolean')
      throw Error('INVALID_UNMATCHED_ROW');
    refs.add(r.participantRef);
    return {participantRef:r.participantRef,observed:r.observed};
  }).sort((a,b)=>a.participantRef.localeCompare(b.participantRef));
  if(typeof d.content!=='string'||!d.content.startsWith('RASCUNHO EDUCATIVO')||d.content.length>5000)
    throw Error('INVALID_MINUTE');
  return {meetingId,minuteId,companyId:m.companyId,mandateId:m.mandateId,
    conferenceRecord:m.conferenceRecord,mode:m.mode,checkedAt,rows,unidentified,
    minuteHash:digest({content:d.content,status:d.status,reviewedAt:d.reviewedAt??null})};
}
async function load(args){
  if(!validId(args.meetingId)||!validId(args.minuteId)||typeof args.loadAuthorizedContext!=='function')
    throw Error('INVALID_INPUT');
  const context=await args.loadAuthorizedContext(args.actor,args.meetingId,args.minuteId);
  const data=snapshotData(context,args.meetingId,args.minuteId);
  return {context,data,revision:digest(data)};
}
export async function attendanceReviewPreview(args){
  const {data,revision}=await load(args);
  return {meetingId:data.meetingId,minuteId:data.minuteId,companyId:data.companyId,
    mandateId:data.mandateId,revision,checkedAt:data.checkedAt,rows:data.rows,
    unidentifiedCount:data.unidentified.length,requiresReview:true};
}
export async function buildAttendanceMinuteDraft(args){
  const {context,data,revision}=await load(args);
  if(args.expectedRevision!==revision)throw Error('STALE_REVIEW');
  if(!Array.isArray(args.decisions)||args.decisions.length!==data.rows.length)
    throw Error('REVIEW_ALL_MEMBERS');
  const decisions=new Map();
  for(const x of args.decisions){
    if(!validId(x.memberId)||decisions.has(x.memberId)||
      !['present_online','present_in_person','absent','justified','unverified'].includes(x.status))
      throw Error('INVALID_DECISION');
    const note=clean(x.note??'',400);
    decisions.set(x.memberId,{status:x.status,note});
  }
  const reviewed=data.rows.map(r=>{
    const x=decisions.get(r.memberId);
    if(!x)throw Error('REVIEW_ALL_MEMBERS');
    if(x.status==='present_online'&&!r.observed)throw Error('NO_VERIFIED_ONLINE_EVIDENCE');
    if(x.status==='present_in_person'&&data.mode!=='hybrid')throw Error('NOT_HYBRID');
    // Any human decision other than a verified online attendance requires a reason.
    if(x.status!=='present_online'&&x.note.length<8)throw Error('REASON_REQUIRED');
    return {...r,...x};
  });
  const unmatchedNote=clean(args.unidentifiedReviewNote??'',600);
  if(data.unidentified.length&&unmatchedNote.length<8)throw Error('REVIEW_UNIDENTIFIED');
  const labels={present_online:'Presença online conferida',present_in_person:'Presença presencial informada pelo responsável',
    absent:'Ausência conferida pelo responsável',justified:'Ausência justificada informada pelo responsável',
    unverified:'Presença não confirmada'};
  const lines=['ANEXO À MINUTA — CONFERÊNCIA DE PRESENÇA (RASCUNHO)',
    'Fonte: Google Meet e revisão do responsável. Não constitui assinatura ou ata oficial.',
    'Consulta: '+data.checkedAt,
    ...reviewed.map(r=>r.displayName+' — '+labels[r.status]+
      (r.observed?' | tempo online observado: '+Math.floor(r.durationSeconds/60)+' min '+(r.durationSeconds%60)+' s':'')+
      (r.note?' | observação: '+r.note:'')),
    'Participantes sem vínculo Google confirmado: '+data.unidentified.length,
    ...(unmatchedNote?['Revisão dos não identificados: '+unmatchedNote]:[]),
    'A formalização e as assinaturas permanecem sob responsabilidade da comissão.'];
  return {meetingId:data.meetingId,minuteId:data.minuteId,companyId:data.companyId,mandateId:data.mandateId,
    reviewedBy:context.staff.id,sourceRevision:revision,requiresSignature:true,official:false,
    pendingVerification:reviewed.some(r=>r.status==='unverified'),
    reviewed,unidentifiedCount:data.unidentified.length,annexText:lines.join('\n')};
}
