// Maintenance only: no HTTP route, no public URL and no changes to report rows.
// Run only inside the existing Fly QA target with its private R2 storage.
import {createHash} from 'node:crypto';

const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SHA=/^[0-9a-f]{64}$/;
const BUCKET='auditar-sst-qa-media';
const receiptSql='SELECT auditar_sst.r2_shadow_receipt_v1($1::uuid,$2,$3,$4::uuid,$5::uuid,$6,$7,$8,$9::integer) AS result';
const fileSql='SELECT auditar_sst.external_report_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result';
const sha=bytes=>createHash('sha256').update(bytes).digest('hex');

export function createPublishedReportBackfill({env,transaction,storage}){
 if(env?.FLY_APP_NAME!=='auditar-sst-qa'||env.SST_ENVIRONMENT!=='homologacao'||
    env.NEON_BRANCH_ID!=='br-snowy-lab-besdjf1f'||env.SST_SYNC_EPOCH!=='sst-homologacao-fly-20261223'||
    typeof transaction!=='function'||typeof storage?.put!=='function'||typeof storage?.get!=='function')
  throw Error('published report backfill disabled');
 return async ({subject,company,reportId,confirmedPublishedReport=false}={})=>{
  if(confirmedPublishedReport!==true||typeof subject!=='string'||!subject.trim()||subject.length>512||!UUID.test(company??'')||!UUID.test(reportId??''))
   throw Error('invalid report scope');
  const run=(sql,args)=>transaction(subject,async q=>(await q(sql,args)).rows?.[0]?.result);
  const manifest=(mode,h=null,n=null)=>run(receiptSql,[company,'published_report_backfill',null,reportId,null,null,mode,h,n]);
  const check=(m,expected=null)=>{
   if(m?.ok!==true||m.provider!=='cloudflare-r2'||m.companyId!==company||m.reportId!==reportId||
      m.mime!=='application/pdf'||!SHA.test(m.sha256??'')||!Number.isSafeInteger(m.size)||m.size<16||m.size>2097152||
      m.objectKey!=='companies/'+company+'/external-reports/'+reportId+'/'+m.sha256+'.pdf'||
      (expected&&(m.sha256!==expected.sha256||m.size!==expected.size||m.objectKey!==expected.objectKey)))
    throw Error('invalid report receipt');
   return m;
  };
  const first=check(await manifest('metadata'));
  const source=await run(fileSql,[company,reportId,'file',null]);
  if(source?.ok!==true||source.id!==reportId||source.sha256!==first.sha256||typeof source.base64!=='string'||source.base64.length>2796204)
   throw Error('invalid report source');
  const bytes=Buffer.from(source.base64,'base64');
  if(bytes.length!==first.size||bytes.toString('base64')!==source.base64||bytes.subarray(0,5).toString()!=='%PDF-'||sha(bytes)!==first.sha256)
   throw Error('report source integrity failure');
  const reservation=check(await manifest('reserve',first.sha256,first.size),first);
  if(reservation.reserved!==true)throw Error('report reservation failed');
  try{await storage.put({bucket:BUCKET,key:first.objectKey,body:bytes,contentType:first.mime,ifNoneMatch:'*'});}
  catch(e){if(e?.$metadata?.httpStatusCode!==412)throw e;}
  const retrieved=await storage.get({bucket:BUCKET,key:first.objectKey,maxBytes:first.size,expectedContentType:first.mime});
  if(!Buffer.isBuffer(retrieved)||!retrieved.equals(bytes)||sha(retrieved)!==first.sha256)
   throw Error('report object integrity failure');
  const recorded=check(await manifest('record_verified',first.sha256,first.size),first);
  if(recorded.verified!==true||recorded.reserved!==true)throw Error('report verification failed');
  const final=check(await manifest('recover'),first);
  if(final.verified!==true||final.reserved!==true)throw Error('report recovery not verified');
  return {ok:true,shadowVerified:true,size:first.size,sha256:first.sha256};
 };
}
