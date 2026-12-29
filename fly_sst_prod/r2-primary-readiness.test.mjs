// Verify the candidate gate even outside the QA Fly runtime, with no network.
import test from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
test('primary R2 readiness requires the exact QA app, both functions and private permissions when enabled',()=>{
 const run=app=>{
  const source=String.raw`
   import assert from 'node:assert/strict';
   import {productionDatabaseState} from './fly_sst_prod/server.mjs';
   import {APP,BRANCH,ORIGIN,EPOCH,AUTH_BASE,ENVIRONMENT,deploymentTarget} from './fly_sst_prod/config.mjs';
   const t=deploymentTarget(APP);
   const env={FLY_APP_NAME:APP,SST_ENVIRONMENT:ENVIRONMENT,NEON_BRANCH_ID:BRANCH,SST_NATIVE_ENABLED:'false',SST_SYNC_EPOCH:EPOCH,
    SST_AUTH_BASE_URL:AUTH_BASE,SST_AUTH_JWKS_URL:AUTH_BASE+'/.well-known/jwks.json',SST_AUTH_ORIGIN:ORIGIN,
    SST_DATABASE_URL:'postgresql://auditar_sst_native_login:synthetic@'+t.hosts[0]+'/neondb',
    SST_MEDIA_STAGE:'true'};
   let probes=0,companyProbes=0;
   const mock=(permitted,functionsOk=true)=>class{
    async connect(){return {query:async sql=>{
     if(sql.includes('restricted_role')){
      const names=['restricted_role','expected_login','no_subject','schema_ok','session_ok','limiter_ok','media_ok','media_private','limits_private','followup_ok','client_catalog_ok','external_report_ok','external_photo_ok','external_report_private','external_photo_private','action_ok','action_private','action_no_public','correction_evidence_ok','correction_evidence_private','correction_evidence_no_public','least_privilege'];
      return {rows:[Object.fromEntries(names.map(x=>[x,true]))]};
     }
     if(sql.includes('tables_ok')){
      assert.match(sql,/r2_primary_internal_v1/);assert.match(sql,/r2_primary_internal_restore_v1/);
      // Optional R2 primary objects are left out of the fixed schema count in both apps.
      for(const name of ['r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)','r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)','r2_primary_enabled_v1(uuid)'])
       assert.equal(sql.split("coalesce(to_regprocedure('auditar_sst."+name+"')::oid,0::oid)").length-1,4,name);
      assert.match(sql,/'r2_primary_companies_v1','r2_primary_settings_v1','technician_agenda_v1','technician_agenda_events_v1'\)\)=91 AS tables_ok/);
      return {rows:[{database_ok:true,tables_ok:true,functions_ok:functionsOk,panel_config_ok:true,client_invite_ok:true,management_ok:true,technical_documents_ok:true,cipa_member_invite_ok:true,group_manual_ok:true,admin_published_media_ok:true,director_access_ok:true}]};
     }
     if(sql.includes('receipt_private'))return {rows:[{receipt_private:true}]};
     if(sql.includes('primary_media_companies')){companyProbes++;assert.match(sql,/count\(\*\)=3/);assert.match(sql,/r2_primary_enabled_v1\(uuid\)/);assert.match(sql,/r2_primary_companies_v1/);assert.match(sql,/r2_primary_settings_v1/);assert.match(sql,/attname='r2_size_bytes'/);assert.match(sql,/CASE WHEN to_regclass/);return {rows:[{primary_media_companies:permitted}]};}
     if(sql.includes('primary_media_permissions')){probes++;assert.match(sql,/count\(\*\)=2/);assert.match(sql,/attname='r2_size_bytes'/);assert.match(sql,/NOT has_table_privilege\('public'/);return {rows:[{primary_media_permissions:permitted}]};}
     if(sql.includes('device_session() AS result'))throw Object.assign(Error('anonymous'),{code:'42501'});
     return {rows:[]};
    },release(){}};}
    async end(){}
   };
   assert.equal(await productionDatabaseState(env,mock(false)),'ready');
   assert.equal(probes,0);
   assert.equal(await productionDatabaseState(env,mock(false,false)),'blocked');
   const enabled={...env,SST_R2_PRIMARY_INTERNAL_QA:'true'};
   if(APP==='auditar-sst-qa'){
    assert.equal(await productionDatabaseState(enabled,mock(false)),'blocked');
    assert.equal(await productionDatabaseState(enabled,mock(true)),'ready');
    assert.equal(await productionDatabaseState({...enabled,SST_MEDIA_STAGE:'false'},mock(true)),'blocked');
    assert.equal(probes,2);
   }else{
    assert.equal(await productionDatabaseState(enabled,mock(true)),'blocked');
    assert.equal(probes,0);
   }
   // Company switch: same rules in both apps, three functions and both list tables closed.
   const companies={...env,SST_R2_PRIMARY_COMPANIES:'true'};
   assert.equal(await productionDatabaseState(companies,mock(false)),'blocked');
   assert.equal(await productionDatabaseState(companies,mock(true)),'ready');
   assert.equal(await productionDatabaseState({...companies,SST_MEDIA_STAGE:'false'},mock(true)),'blocked');
   assert.equal(await productionDatabaseState({...companies,SST_R2_PRIMARY_INTERNAL_QA:'true'},mock(true)),'blocked');
   assert.equal(companyProbes,2);
  `;
  execFileSync(process.execPath,['--input-type=module','-e',source],{cwd:new URL('..',import.meta.url),env:{...process.env,FLY_APP_NAME:app},stdio:'pipe'});
 };
 assert.doesNotThrow(()=>run('auditar-sst-qa'));
 assert.doesNotThrow(()=>run('auditar-sst-prod'));
});
test('primary R2 switches start only with the media stages, and never both at once',()=>{
 const source=String.raw`
  import assert from 'node:assert/strict';
  import {r2PrimaryStageError} from './fly_sst_prod/server.mjs';
  const media={SST_MEDIA_STAGE:'true',SST_TECH_PUBLICATION_MEDIA_STAGE:'true',SST_CLIENT_MEDIA_STAGE:'true'};
  for(const app of ['auditar-sst-qa','auditar-sst-prod']){
   assert.equal(r2PrimaryStageError({},app),null);
   assert.equal(r2PrimaryStageError({...media,SST_R2_PRIMARY_COMPANIES:'true'},app),null);
   for(const off of ['SST_MEDIA_STAGE','SST_TECH_PUBLICATION_MEDIA_STAGE','SST_CLIENT_MEDIA_STAGE'])
    assert.equal(r2PrimaryStageError({...media,[off]:'false',SST_R2_PRIMARY_COMPANIES:'true'},app),'primary_media_stage_not_ready');
   assert.equal(r2PrimaryStageError({...media,SST_R2_PRIMARY_COMPANIES:'true',SST_R2_PRIMARY_INTERNAL_QA:'true'},app),'primary_media_stage_ambiguous');
  }
  assert.equal(r2PrimaryStageError({...media,SST_R2_PRIMARY_INTERNAL_QA:'true'},'auditar-sst-qa'),null);
  assert.equal(r2PrimaryStageError({...media,SST_R2_PRIMARY_INTERNAL_QA:'true'},'auditar-sst-prod'),'primary_media_stage_not_ready');
  assert.equal(r2PrimaryStageError({...media,SST_CLIENT_MEDIA_STAGE:'false',SST_R2_PRIMARY_INTERNAL_QA:'true'},'auditar-sst-qa'),'primary_media_stage_not_ready');
 `;
 execFileSync(process.execPath,['--input-type=module','-e',source],{cwd:new URL('..',import.meta.url),env:{...process.env,FLY_APP_NAME:'auditar-sst-qa'},stdio:'pipe'});
});
