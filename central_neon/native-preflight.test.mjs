import test from 'node:test';
import assert from 'node:assert/strict';
import {checkNativeDatabase} from './native-preflight.mjs';
const env={SST_ENVIRONMENT:'homologacao',SST_DATABASE_URL:'postgresql://auditar_sst_native_login:fixture@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
const good=Object.fromEntries(['restricted_role','expected_login','no_subject','schema_ok','session_ok','limiter_ok','media_ok','media_private','limits_private','followup_ok','client_catalog_ok','external_report_ok','external_photo_ok','external_report_private','external_photo_private','action_ok','action_private','action_no_public','correction_evidence_ok','correction_evidence_private','correction_evidence_no_public','least_privilege'].map(k=>[k,true]));
test('preflight validates restricted connection and closes pool',async()=>{
 let ended=false;
 class Pool{
  async connect(){return {query:async sql=>({rows:sql.includes('restricted_role')?[good]:[]}),release(){}};}
  async end(){ended=true;}
 }
 assert.equal((await checkNativeDatabase({env,Pool})).ok,true);assert.equal(ended,true);
});
test('preflight fails closed on missing permission and production',async()=>{
 class Pool{
  async connect(){return {query:async sql=>({rows:sql.includes('restricted_role')?[{...good,media_private:false}]:[]}),release(){}};}
  async end(){}
 }
 assert.equal((await checkNativeDatabase({env,Pool})).ok,false);
 assert.equal((await checkNativeDatabase({env:{...env,VERCEL_ENV:'production'},Pool})).code,'wrong_environment');
});

test('preflight refuses missing action or correction evidence privileges',async()=>{
 for(const key of ['action_ok','action_private','action_no_public','correction_evidence_ok','correction_evidence_private','correction_evidence_no_public']){
  class Pool{
   async connect(){return {query:async sql=>({rows:sql.includes('restricted_role')?[{...good,[key]:false}]:[]}),release(){}};}
   async end(){}
  }
  const result=await checkNativeDatabase({env,Pool});
  assert.equal(result.ok,false,key);assert.equal(result.checks[key],false,key);
 }
});
