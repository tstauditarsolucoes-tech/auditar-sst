import {createHash} from 'node:crypto';
import {createCipaMinutesPdf} from './cipa-minutes-pdf.mjs';
import {dimensionCipa} from './cipa-dimensioning.mjs';
// Technical CIPA overview only. Never read voter credentials or individual votes.
const path=/^\/api\/v1\/companies\/([^/]+)\/cipa\/overview$/;
const dimension=/^\/api\/v1\/companies\/([^/]+)\/cipa\/dimensioning$/;
const meetings=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates\/([^/]+)\/meetings(?:\/([^/]+))?$/;
const validator=/^\/api\/v1\/companies\/([^/]+)\/cipa\/meetings\/([^/]+)\/attendance-validator(\/confirm-held)?$/;
const minutes=/^\/api\/v1\/companies\/([^/]+)\/cipa\/meetings\/([^/]+)\/minutes(\/validate)?$/;
const publication=/^\/api\/v1\/companies\/([^/]+)\/cipa\/meetings\/([^/]+)\/minutes-publication(?:\/(share|pdf|receipt|ack|signature|sign|signatures))?$/;
const attendance=/^\/api\/v1\/companies\/([^/]+)\/cipa\/meetings\/([^/]+)\/attendance(?:\/([^/]+))?$/;
const work=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates\/([^/]+)\/work-actions(?:\/([^/]+)\/(create|progress|review))?$/;
const inspections=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates\/([^/]+)\/inspection-schedules(?:\/([^/]+)\/(create|cancel|submit))?$/;
const recommendations=/^\/api\/v1\/companies\/([^/]+)\/cipa\/observations\/([^/]+)\/recommendation(?:\/(submit|review|ack))?$/;
const correctionPhotos=/^\/api\/v1\/companies\/([^/]+)\/cipa\/observations\/([^/]+)\/corrections\/([^/]+)\/photos(?:\/(before|after))?$/;
const profilePhotos=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates\/([^/]+)\/members\/([^/]+)\/profile-photo(?:\/(remove))?$/;
const memberProfiles=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates\/([^/]+)\/member-profiles(?:\/([^/]+))?$/;
const mandates=/^\/api\/v1\/companies\/([^/]+)\/cipa\/mandates(?:\/([^/]+))?$/;
async function readMandate(req,maxBytes=32000){
 if(req.headers.get('content-type')?.split(';')[0].trim()!=='application/json'||!req.body||
  (req.headers.has('content-encoding')&&req.headers.get('content-encoding')!=='identity'))return null;
 const reader=req.body.getReader(),chunks=[];let n=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;n+=value.byteLength;if(n>maxBytes){await reader.cancel();return null;}chunks.push(Buffer.from(value));}
 return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,n)));
 }catch{return null;}finally{reader.releaseLock();}
}
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const headers={'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff'};
const json=(status,data)=>Response.json(data,{status,headers});
const fail=(status,error)=>json(status,{ok:false,error});
export function createCipaStaffRouter({verify,transaction}){
 return async req=>{
  const url=new URL(req.url),mandate=mandates.exec(url.pathname),sizing=dimension.exec(url.pathname),meeting=meetings.exec(url.pathname),presence=attendance.exec(url.pathname),delegation=validator.exec(url.pathname),ata=minutes.exec(url.pathname),action=work.exec(url.pathname),schedule=inspections.exec(url.pathname),recommendation=recommendations.exec(url.pathname),memberProfile=memberProfiles.exec(url.pathname),published=publication.exec(url.pathname),photos=correctionPhotos.exec(url.pathname),profilePhoto=profilePhotos.exec(url.pathname),m=path.exec(url.pathname)??mandate??sizing??meeting??presence??delegation??ata??action??schedule??recommendation??memberProfile??published??photos??profilePhoto;if(!m)return null;
  if(!uuid.test(m[1]))return fail(400,'invalid_company');
  if(mandate?.[2]&&!uuid.test(mandate[2]))return fail(400,'invalid_mandate');
  if(meeting&&(!uuid.test(meeting[2])||(meeting[3]&&!uuid.test(meeting[3]))))return fail(400,'invalid_meeting');
  if(presence&&(!uuid.test(presence[2])||(presence[3]&&!uuid.test(presence[3]))))return fail(400,'invalid_attendance');
  if(delegation&&!uuid.test(delegation[2]))return fail(400,'invalid_meeting');
  if(ata&&!uuid.test(ata[2]))return fail(400,'invalid_meeting');
  if(action&&(!uuid.test(action[2])||(action[3]&&!uuid.test(action[3]))))return fail(400,'invalid_action');
  if(schedule&&(!uuid.test(schedule[2])||(schedule[3]&&!uuid.test(schedule[3]))))return fail(400,'invalid_schedule');
  if(recommendation&&!uuid.test(recommendation[2]))return fail(400,'invalid_observation');
  if(memberProfile&&(!uuid.test(memberProfile[2])||(memberProfile[3]&&!uuid.test(memberProfile[3]))))return fail(400,'invalid_member_profile');
  if(published&&!uuid.test(published[2]))return fail(400,'invalid_meeting');
  if(photos&&(!uuid.test(photos[2])||!uuid.test(photos[3])))return fail(400,'invalid_photo_scope');
  if(profilePhoto&&(!uuid.test(profilePhoto[2])||!uuid.test(profilePhoto[3])))return fail(400,'invalid_profile_photo');
  if(profilePhoto?(profilePhoto[4]?req.method!=='POST':!['GET','PUT'].includes(req.method)):photos?(photos[4]?req.method!=='GET':!['GET','PUT'].includes(req.method)):published?req.method!==(published[3]==='share'?'PUT':['ack','sign'].includes(published[3])?'POST':'GET'):memberProfile?req.method!==(memberProfile[3]?'PUT':'GET'):recommendation?req.method!==(recommendation[3]?'POST':'GET'):schedule?req.method!==(schedule[3]?'PUT':'GET'):action?req.method!==(action[3]?'PUT':'GET'):ata?(ata[3]?req.method!=='POST':!['GET','PUT'].includes(req.method)):delegation?(delegation[3]?req.method!=='POST':!['GET','PUT'].includes(req.method)):req.method!==(sizing?'POST':mandate?.[2]||meeting?.[3]||presence?.[3]?'PUT':'GET'))return fail(405,'method_not_allowed');
  const token=/^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(req.headers.get('authorization')??'')?.[1];
  if(!token||token.length>8192)return fail(401,'authentication_required');
  let subject;try{subject=await verify(token);}catch{return fail(401,'authentication_required');}
  if(typeof subject!=='string'||!subject.trim()||subject.length>512)return fail(401,'authentication_required');
  try{
   if(profilePhoto){
    const mode=profilePhoto[4]?'remove':req.method==='PUT'?'save':'read';
    const data=mode==='read'?null:await readMandate(req,350000);
    if(mode!=='read'&&(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!(mode==='save'?['baseVersion','base64','confirmed']:['baseVersion','confirmed']).includes(k))||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||data.confirmed!==true||(mode==='save'&&(typeof data.base64!=='string'||data.base64.length<24||data.base64.length>349528||!/^[A-Za-z0-9+/]+={0,2}$/.test(data.base64)))))return fail(400,'invalid_profile_photo');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_profile_photo_v1($1::uuid,$2::uuid,$3::uuid,$4,$5::jsonb) AS result',[m[1],profilePhoto[2],profilePhoto[3],mode,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    if(result?.ok!==true||result.memberId!==profilePhoto[3])return fail(503,'central_unavailable');
    if(mode==='read'&&result.hasPhoto===true){
     if(typeof result.base64!=='string'||result.base64.length>349528)return fail(503,'invalid_stored_photo');
     const bytes=Buffer.from(result.base64,'base64');
     if(bytes.length<16||bytes.length>262144||bytes.toString('base64')!==result.base64||createHash('sha256').update(bytes).digest('hex')!==result.sha256)return fail(503,'invalid_stored_photo');
    }
    return json(200,result);
   }
   if(photos){
    const mode=req.method==='PUT'?'save':photos[4]?'get':'list';
    const data=mode==='save'?await readMandate(req,2800000):mode==='get'?{phase:photos[4]}:null;
    if(mode==='save'){
     const valid=x=>x&&typeof x==='object'&&!Array.isArray(x)&&Object.keys(x).length===2&&['image/png','image/jpeg'].includes(x.mime)&&typeof x.base64==='string'&&x.base64.length>=24&&x.base64.length<=1398104&&/^[A-Za-z0-9+/]+={0,2}$/.test(x.base64);
     if(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!['before','after','confirmedPrivacyReview'].includes(k))||data.confirmedPrivacyReview!==true||!valid(data.before)||!valid(data.after))return fail(400,'invalid_photo_pair');
    }
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_correction_photos_v1($1::uuid,$2::uuid,$3::uuid,$4,$5::jsonb) AS result',[m[1],photos[2],photos[3],mode,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    if(result?.ok!==true||result.reportId!==photos[3])return fail(503,'central_unavailable');
    if(mode==='get'){
     if(result.phase!==photos[4]||!['image/jpeg','image/png'].includes(result.mime)||typeof result.base64!=='string'||result.base64.length>1398104)return fail(503,'invalid_stored_photo');
     const bytes=Buffer.from(result.base64,'base64');
     if(bytes.length<16||bytes.length>1048576||bytes.toString('base64')!==result.base64||createHash('sha256').update(bytes).digest('hex')!==result.sha256)return fail(503,'invalid_stored_photo');
     return new Response(bytes,{status:200,headers:{...headers,'Content-Type':result.mime,'Content-Length':String(bytes.length),'X-Content-SHA256':result.sha256,'Content-Security-Policy':"default-src 'none'; sandbox"}});
    }
    return json(200,result);
   }
   if(published){
    if(['signature','sign','signatures'].includes(published[3])){
     const mode=published[3]==='sign'?'sign':published[3]==='signatures'?'summary':'read',data=mode==='sign'?await readMandate(req):null;
     if(mode==='sign'&&(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!['revision','documentFingerprint','declarationVersion','confirmed'].includes(k))||!Number.isSafeInteger(data.revision)||data.revision<1||data.confirmed!==true||data.declarationVersion!=='cipa-minutes-agreement-v1'||typeof data.documentFingerprint!=='string'||!/^[a-f0-9]{64}$/.test(data.documentFingerprint)))return fail(400,'invalid_signature');
     const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_minutes_signature_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[m[1],published[2],mode,data===null?null:JSON.stringify(data)])).rows[0]?.result);
     return result?.ok===true?json(200,result):fail(503,'central_unavailable');
    }
    if(['receipt','ack'].includes(published[3])){
     const mode=published[3]==='ack'?'ack':'read',data=mode==='ack'?await readMandate(req):null;
     if(mode==='ack'&&(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!['revision','documentFingerprint','confirmed'].includes(k))||!Number.isSafeInteger(data.revision)||data.revision<1||data.confirmed!==true||typeof data.documentFingerprint!=='string'||!/^[a-f0-9]{64}$/.test(data.documentFingerprint)))return fail(400,'invalid_receipt');
     const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_minutes_receipt_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[m[1],published[2],mode,data===null?null:JSON.stringify(data)])).rows[0]?.result);
     return result?.ok===true?json(200,result):fail(503,'central_unavailable');
    }
    const mode=published[3]==='share'?'share':'read',data=mode==='share'?await readMandate(req):null;
    if(mode==='share'&&(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!['baseVersion','shared','confirmedPrivacyReview'].includes(k))||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||typeof data.shared!=='boolean'||(data.shared&&data.confirmedPrivacyReview!==true)))return fail(400,'invalid_publication');
    const result=await transaction(subject,async q=>(await (published[3]==='pdf'
     ?q('SELECT auditar_sst.cipa_minutes_export_v1($1::uuid,$2::uuid) AS result',[m[1],published[2]])
     :q('SELECT auditar_sst.cipa_minutes_publication_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[m[1],published[2],mode,data===null?null:JSON.stringify(data)]))).rows[0]?.result);
    if(result?.ok!==true)return fail(503,'central_unavailable');
    if(published[3]==='pdf'){
     if(result.companyId!==m[1]||result.meetingId!==published[2])return fail(503,'central_unavailable');
     let bytes;try{bytes=createCipaMinutesPdf(result);}catch(e){if(e?.message==='unsupported_minutes_character')return fail(422,'unsupported_minutes_character');throw e;}
     return new Response(bytes,{status:200,headers:{...headers,'Content-Type':'application/pdf','Content-Disposition':'attachment; filename="ata-cipa-'+published[2]+'.pdf"','Content-Length':String(bytes.length)}});
    }
    return json(200,result);
   }
   if(memberProfile){
    const mode=memberProfile[3]?'save':'list',data=mode==='save'?await readMandate(req):null;
    if(mode==='save'&&(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!['baseVersion','workerId','representation','jobTitle','confirmed'].includes(k))||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||data.confirmed!==true||typeof data.workerId!=='string'||typeof data.representation!=='string'||(data.jobTitle!=null&&typeof data.jobTitle!=='string')))return fail(400,'invalid_member_profile');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_member_profiles_v1($1::uuid,$2::uuid,$3,$4::uuid,$5::jsonb) AS result',[m[1],memberProfile[2],mode,memberProfile[3]??null,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(recommendation){
    const mode=recommendation[3]??'read',data=mode==='read'?null:await readMandate(req);
    const allowed={submit:['reviewId','beforeNote','afterNote'],review:['status','feedback','expectedReviewId','expectedEvidenceId'],ack:['reviewId']};
    if(mode!=='read'&&(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!allowed[mode].includes(k))))return fail(400,'invalid_recommendation');
    if(mode==='submit'&&(typeof data.reviewId!=='string'||!uuid.test(data.reviewId)||typeof data.beforeNote!=='string'||typeof data.afterNote!=='string'))return fail(400,'invalid_recommendation');
    if(mode==='ack'&&(typeof data.reviewId!=='string'||!uuid.test(data.reviewId)))return fail(400,'invalid_recommendation');
    if(mode==='review'&&(typeof data.status!=='string'||typeof data.feedback!=='string'||['expectedReviewId','expectedEvidenceId'].some(k=>data[k]!=null&&(typeof data[k]!=='string'||!uuid.test(data[k])))))return fail(400,'invalid_recommendation');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_recommendation_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[m[1],recommendation[2],mode,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(schedule){
    const mode=schedule[4]??'list',data=mode==='list'?null:await readMandate(req);
    const fields={create:['memberId','sector','dueOn','note'],cancel:[],submit:['location','detail']};
    if(mode!=='list'&&(!data||typeof data!=='object'||Array.isArray(data)||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||
       Object.keys(data).some(k=>k!=='baseVersion'&&!fields[mode].includes(k))||
       fields[mode].some(k=>typeof data[k]!=='string')))return fail(400,'invalid_schedule');
    if(mode==='create'&&!uuid.test(data.memberId))return fail(400,'invalid_schedule');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_inspection_schedules_v1($1::uuid,$2::uuid,$3,$4::uuid,$5::jsonb) AS result',[m[1],schedule[2],mode,schedule[3]??null,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(action){
    const mode=action[4]??'list',data=mode==='list'?null:await readMandate(req);
    const fields={create:['meetingId','minutesRevision','title','description','responsible','dueOn','priority'],progress:['status','evidenceNote'],review:['decision','reviewNote']};
    if(mode!=='list'&&(!data||typeof data!=='object'||Array.isArray(data)||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||
       Object.keys(data).some(k=>k!=='baseVersion'&&!fields[mode].includes(k))||
       fields[mode].some(k=>k==='minutesRevision'?!Number.isSafeInteger(data[k]):typeof data[k]!=='string')))return fail(400,'invalid_action');
    if(mode==='create'&&!uuid.test(data.meetingId))return fail(400,'invalid_action');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_work_actions_v1($1::uuid,$2::uuid,$3,$4::uuid,$5::jsonb) AS result',[m[1],action[2],mode,action[3]??null,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(ata){
    const mode=ata[3]?'validate':req.method==='PUT'?'save':'read';
    const data=mode==='read'?null:await readMandate(req);
    if(mode!=='read'&&(!data||typeof data!=='object'||Array.isArray(data)||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0))return fail(400,'invalid_minutes');
    if(mode==='save'&&(Object.keys(data).some(k=>!['baseVersion','content'].includes(k))||typeof data.content!=='string'))return fail(400,'invalid_minutes');
    if(mode==='validate'&&(Object.keys(data).some(k=>!['baseVersion','attendanceFingerprint','confirmed'].includes(k))||data.confirmed!==true||typeof data.attendanceFingerprint!=='string'||!/^[a-f0-9]{64}$/.test(data.attendanceFingerprint)))return fail(400,'confirmation_required');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_minutes_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[m[1],ata[2],mode,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(delegation){
    const mode=delegation[3]?'confirm_held':req.method==='PUT'?'assign':'read';
    const data=mode==='read'?null:await readMandate(req);
    if(mode==='assign'&&(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!['memberId','baseVersion'].includes(k))||typeof data.memberId!=='string'||!uuid.test(data.memberId)||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0))return fail(400,'invalid_assignment');
    if(mode==='confirm_held'&&(!data||data.confirmed!==true||Object.keys(data).length!==1))return fail(400,'confirmation_required');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_attendance_validator_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[m[1],delegation[2],mode,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(presence){
    const data=presence[3]?await readMandate(req):null;
    if(presence[3]&&(!data||typeof data!=='object'||Array.isArray(data)||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||
      Object.keys(data).some(k=>!['baseVersion','status','participation','note'].includes(k))||
      typeof data.status!=='string'||typeof data.participation!=='string'||(data.note!=null&&typeof data.note!=='string')))return fail(400,'invalid_attendance');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_attendance_v1($1::uuid,$2::uuid,$3,$4::uuid,$5::jsonb) AS result',[m[1],presence[2],presence[3]?'save':'list',presence[3]??null,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(meeting){
    const data=meeting[3]?await readMandate(req):null;
    if(meeting[3]&&(!data||typeof data!=='object'||Array.isArray(data)||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||
     Object.keys(data).some(k=>!['baseVersion','title','startsAt','endsAt','kind','format','location','meetUrl','agenda','status'].includes(k))||
     ['title','startsAt','endsAt','kind','format','status'].some(k=>typeof data[k]!=='string')||
     ['location','meetUrl','agenda'].some(k=>data[k]!=null&&typeof data[k]!=='string')))return fail(400,'invalid_meeting');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_meetings_v1($1::uuid,$2::uuid,$3,$4::uuid,$5::jsonb) AS result',[m[1],meeting[2],meeting[3]?'save':'list',meeting[3]??null,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   if(sizing){
    const data=await readMandate(req);
    if(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).some(k=>!['risk','employees','context','sesmt','mei'].includes(k)))return fail(400,'invalid_dimension');
    let result;try{result=dimensionCipa(data);}catch{return fail(400,'invalid_dimension');}
    const allowed=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_staff_overview_v1($1::uuid) AS result',[m[1]])).rows[0]?.result);
    if(allowed?.ok!==true)return fail(403,'forbidden');
    return json(200,result);
   }
   if(mandate){
    const data=mandate[2]?await readMandate(req):null;
    if(mandate[2]&&(!data||typeof data!=='object'||Array.isArray(data)||!Number.isSafeInteger(data.baseVersion)||data.baseVersion<0||
      Object.keys(data).some(k=>!['baseVersion','establishmentKey','title','startsOn','endsOn','status','electionId','notes'].includes(k))||
      ['establishmentKey','title','startsOn','endsOn','status'].some(k=>typeof data[k]!=='string')||
      (data.notes!=null&&typeof data.notes!=='string')||(data.electionId!=null&&data.electionId!==''&&!uuid.test(data.electionId))))return fail(400,'invalid_mandate');
    const result=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_mandates_v1($1::uuid,$2,$3::uuid,$4::jsonb) AS result',[m[1],mandate[2]?'save':'list',mandate[2]??null,data===null?null:JSON.stringify(data)])).rows[0]?.result);
    return result?.ok===true?json(200,result):fail(503,'central_unavailable');
   }
   const r=await transaction(subject,async q=>(await q('SELECT auditar_sst.cipa_staff_overview_v1($1::uuid) AS result',[m[1]])).rows[0]?.result);
   if(r?.ok!==true||!Array.isArray(r.elections)||!Array.isArray(r.mandateLinks)||r.elections.length>100||r.mandateLinks.length>100)return fail(503,'central_unavailable');
   return json(200,{ok:true,elections:r.elections,mandateLinks:r.mandateLinks,limit:100,source:'existing_neon_records'});
  }catch(e){return fail(e?.code==='42501'?403:e?.code==='P0002'?404:['23505','23514'].includes(e?.code)?409:['22023','22007','22008','22P02'].includes(e?.code)?400:503,e?.code==='42501'?'forbidden':e?.code==='P0002'?'not_found':['23505','23514'].includes(e?.code)?(profilePhoto?'profile_photo_conflict':photos?'photo_conflict':published?'publication_conflict':memberProfile?'profile_conflict':recommendation?'recommendation_conflict':schedule?'schedule_conflict':action?'action_conflict':ata?'minutes_conflict':delegation?'assignment_conflict':presence?'attendance_conflict':meeting?'meeting_conflict':'mandate_conflict'):['22023','22007','22008','22P02'].includes(e?.code)?(profilePhoto?'invalid_profile_photo':photos?'invalid_photo_pair':published?'invalid_publication':memberProfile?'invalid_member_profile':recommendation?'invalid_recommendation':schedule?'invalid_schedule':action?'invalid_action':ata?'invalid_minutes':delegation?'invalid_assignment':presence?'invalid_attendance':meeting?'invalid_meeting':'invalid_mandate'):'central_unavailable');}
 };
}
