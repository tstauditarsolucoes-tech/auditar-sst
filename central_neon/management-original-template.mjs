// Migration QA only: preserve the original Apps Script management HTML.
 // Not wired to a public route. The future authorized data provider must supply
 // the full original contract; no synthetic counts or direct client input.
import {createHash} from 'node:crypto';
export const ORIGINAL_SHA256='eea11218611a134bf26df9b80ddb9b9e8ddd53e3692b670bdd222e9396d798cf';
const marker='<?!= payloadJson ?>';
const object=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
const own=(x,k)=>Object.hasOwn(x,k);
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const summaries={
 summary:['ncPending','ncInProgress','ncAwaiting','ncOverdue','overdue'],
 workforceSummary:['activeWorkers'],
 trainingSummary:['current','total'],
 extinguisherSummary:['current','dueSoon','expired','irregular','maintenance','missingLocations','total'],
 safetyObservationSummary:['acts','conditions','criticalOrOverdue','open','resolved','total'],
 improvementSummary:['inProgress','planned','realized','suggested','total','withBeforeAfter'],
 agendaSummary:['completed','next7Days','overdue','today']
};
const rows=['agenda','companySectors','extinguishers','improvements','missingRequiredTrainings','monthlyTrend','openNonConformities','pendingActions','recentActivities','recentInspections','safetyObservations','sectors','trainingRecords'];
const count=x=>Number.isSafeInteger(x)&&x>=0;
const percentage=x=>x===null||(typeof x==='number'&&Number.isFinite(x)&&x>=0&&x<=100);
const privateKeys=/^(?:accessToken|syncKey|authToken|sessionToken|token|password|apiKey|cpf|nextExamDate|medicalStatus|medicalExams|medicalAlerts|medicalRegular|medicalDueSoon|medicalExpired|medicalNoDate|medicalAlertsEnabled|workforceDetails|credentials|notifications)$/i;
function containsPrivate(value,depth=0){
 if(depth>20)return true;
 if(Array.isArray(value))return value.some(x=>containsPrivate(x,depth+1));
 if(!object(value))return false;
 return Object.entries(value).some(([k,v])=>privateKeys.test(k)||containsPrivate(v,depth+1));
}
export function inspectManagementPayload(companyId,payload){
 const missing=[],invalid=[];
 if(!UUID.test(companyId)||!object(payload))return {ok:false,missing,invalid:['scope']};
 const requireObject=(key,fields,source=payload)=>{
  if(!own(source,key)){missing.push(key);return null;}
  const v=source[key];if(!object(v)){invalid.push(key);return null;}
  for(const k of fields)if(!own(v,k))missing.push(key+'.'+k);
  return v;
 };
 const c=requireObject('company',['id','name','city','uf']);
 if(c&&(c.id!==companyId||typeof c.name!=='string'||!c.name.trim()||typeof c.city!=='string'||typeof c.uf!=='string'))invalid.push('company');
 for(const [key,fields] of Object.entries(summaries)){
  const v=requireObject(key,fields);
  if(v)for(const field of fields)if(own(v,field)&&!count(v[field]))invalid.push(key+'.'+field);
 }
 if(object(payload.summary)&&(!own(payload.summary,'conformity')||!percentage(payload.summary.conformity)))invalid.push('summary.conformity');
 const period=requireObject('periodComparison',['currentSummary','previousSummary','currentMetrics','previousMetrics']);
 if(period){
  for(const key of ['currentSummary','previousSummary']){
   const v=period[key];if(!object(v)||!own(v,'conformity')||!percentage(v.conformity)||!count(v.inspections))invalid.push('periodComparison.'+key);
  }
  for(const key of ['currentMetrics','previousMetrics']){
   const v=period[key];if(!object(v)||!['expiredTrainings','openNc','overdueActions'].every(k=>count(v[k])))invalid.push('periodComparison.'+key);
  }
 }
 const score=requireObject('sstScore',['value','previousValue','isCurrentMonth']);
 if(score&&(!percentage(score.value)||!percentage(score.previousValue)||typeof score.isCurrentMonth!=='boolean'))invalid.push('sstScore');
 for(const key of rows){
  if(!own(payload,key))missing.push(key);
  else if(!Array.isArray(payload[key])||payload[key].some(x=>!object(x)))invalid.push(key);
 }
 if(!own(payload,'updatedAt'))missing.push('updatedAt');
 else if(typeof payload.updatedAt!=='string'||!Number.isFinite(Date.parse(payload.updatedAt)))invalid.push('updatedAt');
 if(containsPrivate(payload)||object(payload.company)&&['email','phone','contactEmail','contactPhone'].some(k=>own(payload.company,k)))invalid.push('restricted_fields');
 return {ok:missing.length===0&&invalid.length===0,missing,invalid};
}
export function verifyOriginalTemplate(bytes){
 if(!Buffer.isBuffer(bytes)||createHash('sha256').update(bytes).digest('hex')!==ORIGINAL_SHA256)throw Error('original_template_mismatch');
 const html=bytes.toString('utf8');
 if(html.split(marker).length!==2||!html.includes('const DATA = '+marker+';'))throw Error('original_template_marker');
 return html;
}
export function serializeManagementData(payload){
 // Same core escaping as the original safeJsonForHtml_, plus JS line separators.
 return JSON.stringify(payload).replace(/[<>&\u2028\u2029]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0'));
}
// Produces a QA-only rendering, not a response or authorization mechanism.
// Do not serve it: original medical placeholders need a separate privacy review.
export function renderOriginalManagementQa(bytes,companyId,payload){
 const html=verifyOriginalTemplate(bytes);
 const result=inspectManagementPayload(companyId,payload);
 if(!result.ok)throw Error('management_payload_incomplete');
 const serialized=serializeManagementData(payload);
 if(Buffer.byteLength(serialized,'utf8')>2*1024*1024)throw Error('management_payload_too_large');
 return html.replace(marker,()=>serialized);
}

// The old Apps Script saves a full snapshot produced by the app, then applies
// publicPanelPayload_ and clientPortalSharePayload_. Preserve that boundary.
// This projection is only for QA of a newly generated, authorized snapshot;
// it never publishes, authenticates, migrates history or calculates indicators.
export function projectManagementShareSnapshot(source){
 if(!object(source))throw Error('invalid_management_snapshot');
 const data=structuredClone(source);
 for(const key of ['accessToken','syncKey','authToken','sessionToken','notifications','medicalExams','medicalAlerts','workforceDetails','apiKey','credentials'])delete data[key];
 if(object(data.workforceSummary))for(const key of ['medicalRegular','medicalDueSoon','medicalExpired','medicalNoDate'])delete data.workforceSummary[key];
 if(object(data.company))for(const key of ['email','phone','contactEmail','contactPhone','medicalAlertsEnabled'])delete data.company[key];
 // No implicit coercion, count recomputation, or fallback to empty arrays.
 return data;
}
