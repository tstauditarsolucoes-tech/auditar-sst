// Single explicitly approved QA dispatch; no production policy or automatic retry.
import {createHash} from 'node:crypto';
const hash=b=>createHash('sha256').update(b).digest('hex');
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const email=s=>typeof s==='string'&&s.length<=254&&/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+$/i.test(s)&&!s.toLowerCase().endsWith('.invalid');
const exact=s=>typeof s==='string'&&s.length>0&&s===s.trim()&&!/[\x00-\x1f\x7f]/.test(s);
export function createOriginalReportEmailHost({env={},origin,createTransport,fetcher=fetch}={}){
 if(env.SST_ENVIRONMENT!=='homologacao'||env.NEON_BRANCH_ID!=='br-noisy-mode-bess53yc'||env.SST_ORIGINAL_REPORT_EMAIL_QA!=='true')return null;
 const company=env.SST_REPORT_MAIL_QA_COMPANY,subject=env.SST_REPORT_MAIL_QA_SUBJECT,requestId=env.SST_REPORT_MAIL_QA_REQUEST_ID,inspectionId=env.SST_REPORT_MAIL_QA_INSPECTION;
 const to=env.SST_REPORT_MAIL_QA_TO,cc=env.SST_REPORT_MAIL_QA_CC??'',filename=env.SST_REPORT_MAIL_QA_FILENAME,digest=env.SST_REPORT_MAIL_QA_PDF_SHA256;
 const from=env.SST_PANEL_MAIL_FROM,provider=env.SST_PANEL_MAIL_PROVIDER;
 if(!uuid.test(company??'')||!exact(subject)||subject.length>512||!/^[A-Za-z0-9._-]{12,100}$/.test(requestId??'')||!exact(inspectionId)||inspectionId.length>120||
 !email(to)||to!==to.toLowerCase()||(cc!==''&&(!email(cc)||cc!==cc.toLowerCase()||cc===to))||!exact(filename)||filename.length>164||/[\\/]/.test(filename)||!/\.pdf$/i.test(filename)||!/^[a-f0-9]{64}$/.test(digest??'')||!email(from)||typeof origin!=='string'||!origin.startsWith('https://'))return null;
 let dispatch;
 if(provider==='gmail'){
  const pass=env.SST_GMAIL_APP_PASSWORD?.replace(/\s/g,'');
  if(!/@gmail\.com$/i.test(from)||!/^[A-Za-z0-9]{16}$/.test(pass??'')||typeof createTransport!=='function')return null;
  // Create SMTP connection only at the actual dispatch, after committed reservation.
  dispatch=async m=>{
   const transport=createTransport({host:'smtp.gmail.com',port:465,secure:true,auth:{user:from,pass},tls:{minVersion:'TLSv1.2',rejectUnauthorized:true},connectionTimeout:10000,greetingTimeout:10000,socketTimeout:15000,logger:false,debug:false});
   try{
    const result=await transport.sendMail({from:{name:'Auditar Soluções',address:from},to:[to],...(cc?{cc:[cc]}:{}),subject:m.subject,text:m.text,messageId:'<auditar-report-'+m.idempotencyKey+'@gmail.com>',attachments:[{filename,content:m.attachment.bytes,contentType:'application/pdf'}],disableFileAccess:true,disableUrlAccess:true});
    const accepted=Array.isArray(result?.accepted)?result.accepted.map(x=>typeof x==='string'?x.toLowerCase():''):[];
    return {accepted:accepted.includes(to)&&(!cc||accepted.includes(cc))&&!result?.rejected?.length&&!result?.pending?.length};
   }finally{try{transport.close?.();}catch{}}
  };
 }else if(provider==='resend'){
  const key=env.RESEND_API_KEY;
  if(!/^re_[A-Za-z0-9_-]{12,}$/.test(key??'')||typeof fetcher!=='function')return null;
  dispatch=async m=>{
   const response=await fetcher('https://api.resend.com/emails',{method:'POST',redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:'Bearer '+key,'Content-Type':'application/json','Idempotency-Key':'auditar-report/'+m.idempotencyKey},body:JSON.stringify({from:'Auditar Soluções <'+from+'>',to:[to],...(cc?{cc:[cc]}:{}),subject:m.subject,text:m.text,attachments:[{filename,content:m.attachment.bytes.toString('base64')}]})});
   if(!response.ok)return {accepted:false};
   const result=await response.json();return {accepted:typeof result?.id==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(result.id)};
  };
 }else return null;
 const allowRequest=async s=>s.subject===subject&&s.company===company;
 return {origin,allowRequest,approvePayload:async s=>{
  if(!await allowRequest(s))return false;
  const p=s.payload;
  if(!p||p.companyId!==company||p.requestId!==requestId||p.inspectionId!==inspectionId||p.to!==to||(p.cc??'')!==cc||p.fileName!==filename||typeof p.pdfBase64!=='string'||p.pdfBase64.length>10000000)return false;
  const bytes=Buffer.from(p.pdfBase64,'base64');
  return bytes.toString('base64')===p.pdfBase64&&bytes.subarray(0,5).toString()==='%PDF-'&&hash(bytes)===digest;
 },send:async m=>{
  if(m.to!==to||(m.cc??'')!==cc||m.attachment?.filename!==filename||m.attachment?.contentType!=='application/pdf'||!Buffer.isBuffer(m.attachment?.bytes)||hash(m.attachment.bytes)!==digest||!/^[a-f0-9]{64}$/.test(m.idempotencyKey??''))throw Error('unapproved dispatch');
  return dispatch(m);
 }};
}
