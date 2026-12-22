import {createHash} from 'node:crypto';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const hash=/^[0-9a-f]{64}$/;
const qaBucket='auditar-sst-homologacao';
export function createExternalPhotoObjectBridge({transaction,storage,enabled=false,bucket=qaBucket}){
 return async ({subject,company,findingId,assetId,confirmedNewDataSource})=>{
  if(enabled!==true||confirmedNewDataSource!==true||typeof subject!=='string'||!subject.trim()||subject.length>512||![company,findingId,assetId].every(v=>uuid.test(v)))throw Error('photo bridge disabled or invalid scope');
  const manifest=(mode,h=null,n=null)=>transaction(subject,async q=>(await q('SELECT auditar_sst.external_photo_object_v1($1::uuid,$2::uuid,$3::uuid,$4,$5,$6::integer) AS result',[company,findingId,assetId,mode,h,n])).rows[0]?.result);
  const m=await manifest('metadata');
  if(m?.ok!==true||m.companyId!==company||m.findingId!==findingId||m.assetId!==assetId||!hash.test(m.sha256??'')||!Number.isSafeInteger(m.size)||m.size<16||m.size>524288)throw Error('invalid manifest');
  const key='companies/'+company+'/findings/'+findingId+'/external-photos/'+assetId+'/'+m.sha256+'.jpg';
  const same=r=>r?.ok===true&&r.companyId===company&&r.findingId===findingId&&r.assetId===assetId&&r.objectKey===key&&r.sha256===m.sha256&&r.size===m.size;
  if(!same(m))throw Error('invalid object key');
  const file=await transaction(subject,async q=>(await q('SELECT auditar_sst.external_finding_photo_v1($1::uuid,$2::uuid,$3::uuid,$4,$5::jsonb) AS result',[company,findingId,assetId,'get',null])).rows[0]?.result);
  if(file?.ok!==true||file.findingId!==findingId||file.assetId!==assetId||file.sha256!==m.sha256||typeof file.base64!=='string'||file.base64.length>699052)throw Error('invalid photo file');
  const bytes=Buffer.from(file.base64,'base64');
  if(bytes.length!==m.size||bytes.toString('base64')!==file.base64||bytes[0]!==255||bytes[1]!==216||bytes[2]!==255||bytes.at(-2)!==255||bytes.at(-1)!==217||createHash('sha256').update(bytes).digest('hex')!==m.sha256)throw Error('photo integrity error');
  const reservation=await manifest('reserve',m.sha256,m.size);
  if(!same(reservation)||reservation.reserved!==true)throw Error('reservation failed');
  try{await storage.put({bucket,key,body:bytes,contentType:'image/jpeg',ifNoneMatch:'*'});}catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
  const read=await storage.get({bucket,key,maxBytes:m.size,expectedContentType:'image/jpeg'});
  if(!Buffer.isBuffer(read)||read.length!==m.size||createHash('sha256').update(read).digest('hex')!==m.sha256)throw Error('object integrity error');
  const recorded=await manifest('record_verified',m.sha256,m.size);
  if(!same(recorded)||recorded.verified!==true)throw Error('manifest not verified');
  return {ok:true,companyId:company,findingId,assetId,sha256:m.sha256,size:m.size,shadowVerified:true};
 };
}
