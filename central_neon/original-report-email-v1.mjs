// Port of report_email_send / auditarSendReportPdfV2_ from gs central.txt.
// No Apps Script or GmailApp. Host must supply durable reservation and verified
// authorization plus a real mail provider. Never enable with a memory store.
import {createHash} from 'node:crypto';
const fail=(code)=>({ok:false,code});
const validEmail=s=>typeof s==='string'&&s.length<=254&&/^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(s);
const idPattern=/^[a-zA-Z0-9._-]{12,100}$/;
const hash=x=>createHash('sha256').update(x).digest('hex');
export function createOriginalReportEmail({enabled=false,authorize,reserve,finish,send}={}){
 if(enabled&&[authorize,reserve,finish,send].some(f=>typeof f!=='function'))throw new TypeError('Durable email dependencies required');
 return async function reportEmail(actor,request){
  if(!enabled)return fail('EMAIL_NOT_CONFIGURED');
  if(!actor||typeof actor.id!=='string'||!actor.id||!['admin','tecnico'].includes(actor.role))return fail('ACCESS_DENIED');
  const p=request&&typeof request==='object'&&!Array.isArray(request)?request:{};
  const str=k=>typeof p[k]==='string'?p[k].trim():'';
  const companyId=str('companyId'),inspectionId=str('inspectionId'),requestId=str('requestId');
  const to=str('to').toLowerCase(),cc=str('cc').toLowerCase(),fileName=str('fileName'),encoded=str('pdfBase64');
  if(!companyId||companyId.length>200||inspectionId.length>120)return fail('ACCESS_DENIED');
  let scope;
  try{scope=await authorize(actor,companyId,inspectionId);}catch{return fail('ACCESS_DENIED');}
  if(scope?.ok!==true||scope.companyId!==companyId||typeof scope.companyName!=='string'||!scope.companyName.trim())return fail('ACCESS_DENIED');
  if(!idPattern.test(requestId))return fail('INVALID_REQUEST_ID');
  if(!validEmail(to)||(cc&&!validEmail(cc)))return fail('INVALID_RECIPIENT');
  if(!fileName||fileName.length>164||/[\/\\\u0000-\u001f\u007f]/.test(fileName)||!/\.pdf$/i.test(fileName))return fail('INVALID_FILENAME');
  if(encoded.length<100||encoded.length>10000000||!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded))return fail('INVALID_PDF');
  const bytes=Buffer.from(encoded,'base64');
  if(bytes.length<5||bytes.length>7500000||bytes.subarray(0,5).toString()!=='%PDF-'||bytes.toString('base64')!==encoded)return fail('INVALID_PDF');
  const normalizedCc=cc===to?'':cc;
  const fingerprint=hash(JSON.stringify([actor.id,companyId,inspectionId,to,normalizedCc,fileName,hash(bytes)]));
  const record={requestId,companyId,inspectionId,actorId:actor.id,to,cc:normalizedCc,fileName,fingerprint};
  // reserve MUST atomically insert a unique request ID with SENDING status,
  // or return the existing fingerprint and status. Commit before provider I/O.
  let reservation;
  try{reservation=await reserve(record);}catch{return fail('EMAIL_LOG_FAILED');}
  if(reservation?.fingerprint!==fingerprint)return fail('SEND_ALREADY_REGISTERED');
  if(reservation.created!==true){
   if(reservation.status==='SENT')return {ok:true,duplicate:true,message:'Este relatório já foi enviado.'};
   return fail('SEND_ALREADY_REGISTERED');
  }
  if(reservation.status!=='SENDING')return fail('EMAIL_LOG_FAILED');
  const display=scope.companyName.trim().replace(/[\r\n\u0000-\u001f\u007f]/g,' ').slice(0,160);
  const message={to,...(normalizedCc?{cc:normalizedCc}:{}),subject:'Auditar SST | Relatório de vistoria - '+display,
   text:'Segue em anexo o relatório de vistoria SST da empresa '+display+'.',
   attachment:{filename:fileName,contentType:'application/pdf',bytes},idempotencyKey:requestId};
  let accepted;
  try{accepted=await send(message);}catch{
   // Provider may have accepted before connection failed. Do not auto-retry.
   try{await finish(record,'UNKNOWN');}catch{}
   return fail('EMAIL_SEND_UNCONFIRMED');
  }
  if(accepted?.accepted!==true){
   try{await finish(record,'UNKNOWN');}catch{}
   return fail('EMAIL_SEND_UNCONFIRMED');
  }
  // Once the provider accepts, a later logging failure must not report
  // send failure and invite a duplicate. SENDING remains non-retryable.
  let recorded=true;
  try{await finish(record,'SENT');}catch{recorded=false;}
  return {ok:true,message:'PDF encaminhado ao provedor de e-mail.',...(recorded?{}:{historyPending:true})};
 };
}
