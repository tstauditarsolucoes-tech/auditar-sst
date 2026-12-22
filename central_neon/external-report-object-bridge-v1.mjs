// Explicit shadow copy of a new external-report draft; existing DB bytes remain authoritative.
import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const hash=/^[0-9a-f]{64}$/;
const qaBucket='auditar-sst-homologacao';
export function createExternalReportObjectBridge({transaction,storage,enabled=false,bucket=qaBucket}){
 return async ({subject,company,reportId,confirmedNewDataSource})=>{
  if(enabled!==true||confirmedNewDataSource!==true||typeof subject!=='string'||!subject.trim()||subject.length>512||!uuid.test(company)||!uuid.test(reportId))throw Error('object bridge disabled or invalid scope');
  const manifest=(mode,h=null,n=null)=>transaction(subject,async q=>(await q('SELECT auditar_sst.external_report_object_v1($1::uuid,$2::uuid,$3,$4,$5::integer) AS result',[company,reportId,mode,h,n])).rows[0]?.result);
  const m=await manifest('metadata');
  if(m?.ok!==true||m.companyId!==company||m.reportId!==reportId||!hash.test(m.sha256??'')||!Number.isSafeInteger(m.size)||m.size<16||m.size>2097152)throw Error('invalid manifest');
  const key='companies/'+company+'/external-reports/'+reportId+'/'+m.sha256+'.pdf';
  if(m.objectKey!==key)throw Error('invalid object key');
  const file=await transaction(subject,async q=>(await q('SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[company,reportId,'file',null])).rows[0]?.result);
  if(file?.ok!==true||file.id!==reportId||file.sha256!==m.sha256||typeof file.base64!=='string'||file.base64.length>2796204)throw Error('invalid report file');
  const bytes=Buffer.from(file.base64,'base64');
  if(bytes.length!==m.size||bytes.toString('base64')!==file.base64||bytes.subarray(0,5).toString()!=='%PDF-'||createHash('sha256').update(bytes).digest('hex')!==m.sha256)throw Error('report integrity error');
  // Recheck authorization and current draft before transfer. Only exact content is allowed.
  const check=await manifest('metadata');
  if(check?.ok!==true||check.objectKey!==key||check.sha256!==m.sha256||check.size!==m.size)throw Error('draft changed');
  const reservation=await transaction(subject,async q=>(await q('SELECT auditar_sst.reserve_external_report_object_v1($1::uuid,$2::uuid,$3,$4::integer) AS result',[company,reportId,m.sha256,m.size])).rows[0]?.result);
  if(reservation?.ok!==true||reservation.reserved!==true||reservation.companyId!==company||reservation.reportId!==reportId||reservation.sha256!==m.sha256||reservation.size!==m.size)throw Error('reservation failed');
  try{await storage.put({bucket,key,body:bytes,contentType:'application/pdf',ifNoneMatch:'*'});}catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
  const read=await storage.get({bucket,key,maxBytes:m.size,expectedContentType:'application/pdf'});
  if(!Buffer.isBuffer(read)||read.length!==m.size||createHash('sha256').update(read).digest('hex')!==m.sha256)throw Error('object integrity error');
  const recorded=await manifest('record_verified',m.sha256,m.size);
  if(recorded?.ok!==true||recorded.verified!==true||recorded.objectKey!==key||recorded.sha256!==m.sha256||recorded.size!==m.size)throw Error('manifest not verified');
  return {ok:true,companyId:company,reportId,sha256:m.sha256,size:m.size,shadowVerified:true};
 };
}
