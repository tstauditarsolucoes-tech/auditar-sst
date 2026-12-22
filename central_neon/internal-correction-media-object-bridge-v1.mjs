// Explicit staff-only shadow copy; never changes the original record or publication.
import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const hash=/^[0-9a-f]{64}$/;
const qaBucket='auditar-sst-homologacao';
const digest=b=>createHash('sha256').update(b).digest('hex');
function magic(b,m){
 if(m==='application/pdf')return b.length>=16&&b.subarray(0,5).toString()==='%PDF-';
 if(m==='image/jpeg')return b.length>=16&&b[0]===255&&b[1]===216&&b[2]===255&&b.at(-2)===255&&b.at(-1)===217;
 if(m==='image/png')return b.length>=8&&b.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]));
 return m==='image/webp'&&b.length>=12&&b.toString('ascii',0,4)==='RIFF'&&b.toString('ascii',8,12)==='WEBP';
}
export function createInternalMediaObjectBridge({transaction,storage,enabled=false,allowSignature=false,bucket=qaBucket}){
 return async ({subject,company,recordId,kind,assetId,findingId,correctionId,confirmedNewDataSource})=>{
  const correction=correctionId!==undefined;
  if(enabled!==true||confirmedNewDataSource!==true||typeof subject!=='string'||!subject.trim()||subject.length>512||!uuid.test(company))throw Error('invalid scope');
  if(correction?(!uuid.test(findingId)||!uuid.test(correctionId)||!['before','after'].includes(kind)||recordId!==undefined||assetId!==undefined):(!/^[A-Za-z0-9_-]{1,120}$/.test(recordId??'')||!uuid.test(assetId)||!['photo','pdf',...(allowSignature===true?['signature']:[])].includes(kind)||findingId!==undefined))throw Error('invalid media scope');
  const run=(sql,p)=>transaction(subject,async q=>(await q(sql,p)).rows[0]?.result);
  const manifest=(mode,h=null,n=null)=>correction?run('SELECT auditar_sst.correction_media_object_v1($1::uuid,$2::uuid,$3::uuid,$4,$5,$6,$7::integer) AS result',[company,findingId,correctionId,kind,mode,h,n]):run('SELECT auditar_sst.internal_media_object_v1($1::uuid,$2,$3,$4::uuid,$5,$6,$7::integer) AS result',[company,recordId,kind,assetId,mode,h,n]);
  const m=await manifest('metadata');
  const allowed=correction?['image/jpeg']:kind==='pdf'?['application/pdf']:kind==='signature'?['image/jpeg','image/png']:['image/jpeg','image/png','image/webp'];
  const max=correction?524288:3145728;
  if(m?.ok!==true||!hash.test(m.sha256??'')||!allowed.includes(m.mime)||!Number.isSafeInteger(m.size)||m.size<1||m.size>max)throw Error('invalid metadata');
  const scope=correction?{companyId:company,findingId,correctionId,kind}:{companyId:company,recordId,kind,assetId};
  const key=correction?'companies/'+company+'/findings/'+findingId+'/corrections/'+correctionId+'/'+kind+'/'+m.sha256+'.jpg':'companies/'+company+'/inspections/'+recordId+'/'+kind+'/'+assetId+'/'+m.sha256;
  const same=r=>r?.ok===true&&Object.entries(scope).every(([k,v])=>r[k]===v)&&r.objectKey===key&&r.sha256===m.sha256&&r.size===m.size&&r.mime===m.mime;
  if(!same(m))throw Error('invalid manifest scope');
  const f=correction?await run('SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[company,findingId,'photo',JSON.stringify({correctionId,kind})]):await run('SELECT auditar_sst.private_media_get_v1($1::uuid,$2,$3,$4::uuid) AS result',[company,recordId,kind,assetId]);
  const fm=correction?f:f?.meta;
  if(!fm||!Object.entries(scope).every(([k,v])=>fm[k]===v)||fm.sha256!==m.sha256||(!correction&&(fm.mime!==m.mime||fm.size!==m.size))||typeof f.base64!=='string'||f.base64.length>Math.ceil(max/3)*4+Math.ceil(max/57)+4)throw Error('invalid source');
  // PostgreSQL encode(base64) inserts line feeds in internal media, unlike correction evidence.
  const encoded=f.base64.replace(/\n/g,'');
  const bytes=Buffer.from(encoded,'base64');
  if(bytes.length!==m.size||bytes.toString('base64')!==encoded||digest(bytes)!==m.sha256||!magic(bytes,m.mime))throw Error('source integrity failure');
  const reservation=await manifest('reserve',m.sha256,m.size);
  if(!same(reservation)||reservation.reserved!==true)throw Error('reservation failed');
  try{await storage.put({bucket,key,body:bytes,contentType:m.mime,ifNoneMatch:'*'});}catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
  const read=await storage.get({bucket,key,maxBytes:m.size,expectedContentType:m.mime});
  if(!Buffer.isBuffer(read)||read.length!==m.size||digest(read)!==m.sha256)throw Error('object integrity failure');
  const saved=await manifest('record_verified',m.sha256,m.size);
  if(!same(saved)||saved.verified!==true)throw Error('verification failed');
  return {ok:true,...scope,sha256:m.sha256,size:m.size,shadowVerified:true};
 };
}
