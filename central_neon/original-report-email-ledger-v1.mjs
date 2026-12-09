// Bind the report-email service to committed Postgres transactions.
// No public route or mail provider is enabled here.
const query='SELECT auditar_sst.original_report_email_log_operate_v1($1::uuid,$2,$3::jsonb) AS result';
export function createOriginalReportEmailLedger({transaction,subject}){
 if(typeof transaction!=='function'||typeof subject!=='string'||!subject.trim())throw new TypeError('authenticated transaction required');
 const run=async(companyId,op,p)=>transaction(subject,async q=>{
  const r=(await q(query,[companyId,op,JSON.stringify(p)])).rows[0]?.result;
  if(!r||typeof r!=='object')throw Error('email ledger unavailable');
  return r;
 });
 return {
  reserve:async ({companyId,requestId,fingerprint,inspectionId,to,cc,fileName})=>{
   const result=await run(companyId,'reserve',{requestId,fingerprint,inspectionId,to,cc,fileName});
   if(typeof result.created!=='boolean'||!/^[a-f0-9]{64}$/.test(result.fingerprint??'')||!['SENDING','SENT','UNKNOWN'].includes(result.status))throw Error('invalid email reservation');
   return result;
  },
  finish:async ({companyId,requestId,fingerprint},status)=>{
   if(!['SENT','UNKNOWN'].includes(status))throw Error('invalid email status');
   const r=await run(companyId,'finish',{requestId,fingerprint,status});
   if(r.ok!==true)throw Error('email ledger update failed');
  }
 };
}
