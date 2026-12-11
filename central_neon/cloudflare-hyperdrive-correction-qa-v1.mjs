// Fixed synthetic QA only. No public application endpoint or client-supplied input.
import pg from 'pg';
import {createHash} from 'node:crypto';
import {createSstDatabase} from './native-infrastructure.mjs';
import {createCloudflareMediaBridges} from './cloudflare-r2-media-v1.mjs';
import {verifyR2Database} from './cloudflare-r2-db-preflight-v1.mjs';
const company='8390c42a-174d-4b91-9508-31164f180021',findingId='8390c42a-174d-4b91-9508-31164f180024',operationId='8390c42a-174d-4b91-9508-31164f180026';
const staff='qa-hyperdrive-correction-staff-20261211',client='qa-hyperdrive-correction-client-20261211';
const jpg=Buffer.from('/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAABAAEDASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAAAP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AAA//2Q==','base64');
const before=jpg,after=Buffer.concat([jpg.subarray(0,2),Buffer.from([255,254,0,5,81,65,49]),jpg.subarray(2)]);
const hash=b=>createHash('sha256').update(b).digest('hex');
const headers={'Cache-Control':'private, no-store','X-Robots-Tag':'noindex, nofollow','X-Content-Type-Options':'nosniff'};
const out=(status,data)=>Response.json(data,{status,headers});
export default {async fetch(request,env){
 const u=new URL(request.url);
 if(request.method!=='GET'||u.pathname!=='/api/qa/hyperdrive-correction'||u.search)return out(404,{ok:false});
 const expiry=Number(env.SST_QA_EXPIRES);
 if(env.SST_QA_ENABLED!=='true'||!Number.isSafeInteger(expiry)||expiry<=Date.now()||expiry>Date.now()+300000)return out(410,{ok:false});
 let stage='preflight',pool;
 try{
  pool=new pg.Pool({connectionString:env.SST_DB.connectionString,max:1,connectionTimeoutMillis:8000});
  const runtime={...env,SST_ENVIRONMENT:'homologacao',SST_R2_SHADOW_ENABLED:'true',SST_R2_PROVIDER_RECEIPTS_QA:'true',SST_R2_QA_NEON_BRANCH_ID:'br-still-shape-bekdrile',SST_R2_QA_NEON_PROJECT_ID:'plain-lake-39845601',SST_R2_QA_NEON_ENDPOINT_ID:'ep-hidden-truth-bewlb7d0'};
  const conn=await pool.connect();try{if(!await verifyR2Database(conn,runtime))throw Error('wrong database');const r=(await conn.query("SELECT session_user='auditar_sst_native_login' AS ok")).rows[0];if(!r.ok)throw Error('wrong login');}finally{conn.release();}
  const {transaction}=createSstDatabase(pool);
  const q=(subject,sql,args)=>transaction(subject,async run=>(await run(sql,args)).rows[0]?.result);
  const evidence=(subject,mode,payload)=>q(subject,'SELECT auditar_sst.finding_correction_evidence_v1($1::uuid,$2::uuid,$3,$4::jsonb) AS result',[company,findingId,mode,JSON.stringify(payload)]);
  const bridge=createCloudflareMediaBridges({env:runtime,transaction});
  const payload={operationId,description:'QA correction only',before:before.toString('base64'),after:after.toString('base64'),confirmed:true,reviewedForPrivacy:true};
  stage='submit';const submitted=await evidence(client,'submit',payload);const correctionId=submitted?.correctionId;
  if(!correctionId||submitted.submissionStatus!=='submitted')throw Error('submit');
  const retry=await evidence(client,'submit',payload);if(retry.correctionId!==correctionId)throw Error('duplicate correction');
  const deny=async fn=>{try{await fn();}catch(e){if(e.code==='42501')return;throw e;}throw Error('unauthorized accepted');};
  for(const [kind,bytes] of [['before',before],['after',after]]){
   stage=kind;const args={company,findingId,correctionId,kind,confirmedNewDataSource:true};
   await deny(()=>bridge.internalMedia({...args,subject:client}));
   for(let i=0;i<2;i++){const saved=await bridge.internalMedia({...args,subject:staff});if(!saved.shadowVerified||saved.sha256!==hash(bytes)||saved.size!==bytes.length)throw Error('verification');}
   const recovered=await bridge.recoverCorrection({...args,subject:staff});
   if(!recovered.bytes.equals(bytes)||recovered.meta.sha256!==hash(bytes))throw Error('recovery');
   const original=await evidence(client,'photo',{correctionId,kind});if(original.sha256!==hash(bytes))throw Error('original client read');
   await deny(()=>bridge.recoverCorrection({...args,subject:client}));
  }
  return out(200,{ok:true,syntheticOnly:true,hyperdrive:true,before:true,after:true,retry:true,staffRecovery:true,clientOriginalRead:true,clientR2Denied:true,verifiedObjects:2});
 }catch(e){return out(503,{ok:false,stage,code:e?.code??null});}finally{if(pool)try{await pool.end();}catch{}}
}};
