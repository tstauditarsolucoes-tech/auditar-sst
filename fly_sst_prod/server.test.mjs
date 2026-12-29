import test from 'node:test';
import assert from 'node:assert/strict';
import {APP,ORIGIN,BRANCH,AUTH_BASE,EPOCH,productionConfig,productionPostgresOptions} from './config.mjs';
import {makeProductionServer,productionDatabaseState} from './server.mjs';
const connection='postgresql://auditar_sst_native_login:synthetic@ep-shy-haze-bemmfxt1-pooler.c-9.us-east-2.aws.neon.tech/neondb?sslmode=disable';
const env={FLY_APP_NAME:APP,SST_ENVIRONMENT:'producao',NEON_BRANCH_ID:BRANCH,SST_NATIVE_ENABLED:'false',
 SST_SYNC_EPOCH:EPOCH,SST_AUTH_BASE_URL:AUTH_BASE,SST_AUTH_JWKS_URL:AUTH_BASE+'/.well-known/jwks.json',SST_AUTH_ORIGIN:ORIGIN,SST_DATABASE_URL:connection};
const keys=['restricted_role','expected_login','no_subject','schema_ok','session_ok','limiter_ok','media_ok','media_private','limits_private','followup_ok','client_catalog_ok','external_report_ok','external_photo_ok','external_report_private','external_photo_private','action_ok','action_private','action_no_public','correction_evidence_ok','correction_evidence_private','correction_evidence_no_public','least_privilege'];
const good=Object.fromEntries(keys.map(k=>[k,true]));
const schema={database_ok:true,tables_ok:true,functions_ok:true,panel_config_ok:true,client_invite_ok:true,management_ok:true,technical_documents_ok:true,cipa_member_invite_ok:true,group_manual_ok:true,admin_published_media_ok:true,director_access_ok:true,technician_worksite_ok:true,technician_company_groups_ok:true};
test('prod exact branch, auth origin, epoch and diagnostics only',()=>{
 assert.equal(productionConfig(env).port,8080);
 for(const edit of [{FLY_APP_NAME:'auditar-sst-qa'},{SST_ENVIRONMENT:'homologacao'},{NEON_BRANCH_ID:'br-noisy-mode-bess53yc'},{SST_NATIVE_ENABLED:'true'},{SST_SYNC_EPOCH:'sst-homologacao-20261207'},{SST_AUTH_ORIGIN:'https://auditar-sst-qa.fly.dev'},{SST_AUTH_BASE_URL:'https://qa.example/auth'},{SST_AUTH_JWKS_URL:'https://qa.example/jwks'},{PORT:'80'}])
  assert.throws(()=>productionConfig({...env,...edit}));
});
test('TLS strict, role and production endpoint pinned',()=>{
 const p=productionPostgresOptions(connection);
 assert.equal(p.ssl.rejectUnauthorized,true);assert.equal(p.user,'auditar_sst_native_login');
 for(const v of [connection.replace('ep-shy-haze-bemmfxt1','ep-divine-butterfly-bea0o7k0'),connection.replace('auditar_sst_native_login','neondb_owner'),connection.replace('/neondb?','/other?'),connection.replace(':synthetic@','@')])assert.throws(()=>productionPostgresOptions(v));
});
test('database probe fails closed, closes connection, and never writes application records',async()=>{
 let ended=0,queries=[];
 const mock=(permissions,installed,anonymousCode='42501',receipt=true,panel=true,clientMedia=true,admin=true,publication=true,webEnrollment=true,publicationMedia=true)=>class{
  constructor(o){assert.equal(o.ssl.rejectUnauthorized,true);}
  async connect(){return {query:async sql=>{queries.push(sql);if(sql.includes('device_session() AS result')){if(anonymousCode)throw Object.assign(Error('denied'),{code:anonymousCode});return {rows:[{result:{ok:true}}]};}return {rows:sql.includes('restricted_role')?[permissions]:sql.includes('tables_ok')?[installed]:sql.includes('web_enrollment_permissions')?[{web_enrollment_permissions:webEnrollment}]:sql.includes('publication_media_permissions')?[{publication_media_permissions:publicationMedia}]:sql.includes('publication_permissions')?[{publication_permissions:publication}]:sql.includes('receipt_private')?[{receipt_private:receipt}]:sql.includes('panel_permissions')?[{panel_permissions:panel}]:sql.includes('archive_permissions')?[{archive_permissions:true}]:sql.includes('client_media_permissions')?[{client_media_permissions:clientMedia}]:sql.includes('admin_permissions')?[{admin_permissions:admin}]:[]};},release(){}};}
  async end(){ended++;}
 };
 assert.equal(await productionDatabaseState(env,mock(good,schema)),'ready');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,panel_config_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,client_invite_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,management_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,technical_documents_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,cipa_member_invite_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,group_manual_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,admin_published_media_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{...schema,director_access_ok:false})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{database_ok:true,tables_ok:true,functions_ok:true,panel_config_ok:true})),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,{database_ok:true,tables_ok:true,functions_ok:true})),'blocked');
 assert.equal(await productionDatabaseState(env,mock({...good,media_private:false},schema)),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,schema,null)),'blocked');
 assert.equal(await productionDatabaseState(env,mock(good,schema,'08006')),'blocked');
 assert.equal(await productionDatabaseState({...env,SST_DATABASE_URL:''},mock(good,schema)),'not_configured');
 assert.equal(await productionDatabaseState({...env,SST_MEDIA_STAGE:'true'},mock(good,schema,'42501',true)),'ready');
 assert.equal(await productionDatabaseState({...env,SST_MEDIA_STAGE:'true'},mock(good,schema,'42501',false)),'blocked');
 assert.equal(await productionDatabaseState({...env,SST_CLIENT_PANEL_STAGE:'true'},mock(good,schema,'42501',true,true)),'ready');
 assert.equal(await productionDatabaseState({...env,SST_CLIENT_PANEL_STAGE:'true'},mock(good,schema,'42501',true,false)),'blocked');
 assert.equal(await productionDatabaseState({...env,SST_CLIENT_MEDIA_STAGE:'true'},mock(good,schema,'42501',true,true,true)),'ready');
 assert.equal(await productionDatabaseState({...env,SST_CLIENT_MEDIA_STAGE:'true'},mock(good,schema,'42501',true,true,false)),'blocked');
 assert.equal(await productionDatabaseState({...env,SST_ADMIN_PANEL_STAGE:'true'},mock(good,schema,'42501',true,true,true,true)),'ready');
 assert.equal(await productionDatabaseState({...env,SST_ADMIN_PANEL_STAGE:'true'},mock(good,schema,'42501',true,true,true,false)),'blocked');
 assert.equal(await productionDatabaseState({...env,SST_TECH_PUBLICATION_STAGE:'true'},mock(good,schema)),'ready');
 assert.equal(await productionDatabaseState({...env,SST_TECH_PUBLICATION_STAGE:'true'},mock(good,schema,'42501',true,true,true,true,false)),'blocked');
 assert.equal(await productionDatabaseState({...env,SST_TECH_WEB_ENROLL_STAGE:'true'},mock(good,schema)),'ready');
 assert.equal(await productionDatabaseState({...env,SST_TECH_WEB_ENROLL_STAGE:'true'},mock(good,schema,'42501',true,true,true,true,true,false)),'blocked');
 assert.equal(await productionDatabaseState({...env,SST_TECH_PUBLICATION_MEDIA_STAGE:'true'},mock(good,schema)),'ready');
 assert.equal(await productionDatabaseState({...env,SST_TECH_PUBLICATION_MEDIA_STAGE:'true'},mock(good,schema,'42501',true,true,true,true,true,true,false)),'blocked');
 for(const key of ['technician_worksite_ok','technician_company_groups_ok'])assert.equal(await productionDatabaseState(env,mock(good,{...schema,[key]:false})),'blocked');
 assert.equal(ended,30);
 assert.equal(queries.some(q=>/^\s*(INSERT|UPDATE|DELETE|ALTER|CREATE|DROP)\b/i.test(q)),false);
});
test('public health shows only database state; operational routes never execute',async()=>{
 let calls=0;
 const server=makeProductionServer({probe:async()=>{calls++;return 'ready';}});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{
  const base='http://127.0.0.1:'+server.address().port;
  assert.equal((await fetch(base+'/api/live')).status,200);assert.equal(calls,0);
  assert.equal((await fetch(base+'/api/v1/device/session')).status,404);
  assert.equal((await fetch(base+'/api/v1/auth/device-login',{method:'POST'})).status,405);
  const resp=await fetch(base+'/api/health');
  assert.equal(resp.status,200);assert.deepEqual(await resp.json(),{ok:true,service:APP,environment:'producao',apiEnabled:false,database:'ready',operational:false});
  await fetch(base+'/api/health');assert.equal(calls,1);
 }finally{await new Promise(r=>server.close(r));}
});
test('health stays 503 with missing or failed connection and never leaks errors',async()=>{
 for(const [probe,expected] of [[async()=> 'not_configured','not_configured'],[async()=>{throw Error('synthetic secret');},'blocked']]){
  const s=makeProductionServer({probe});await new Promise(r=>s.listen(0,'127.0.0.1',r));
  try{const res=await fetch('http://127.0.0.1:'+s.address().port+'/api/health');assert.equal(res.status,503);const data=await res.json();assert.equal(data.database,expected);assert.equal(data.operational,false);assert.equal(JSON.stringify(data).includes('secret'),false);}
  finally{await new Promise(r=>s.close(r));}
 }
});

test('full original panel takes /cliente and /api/legacy; the integration preview moves to /cliente-integracao',async()=>{
 const page=label=>(req,res)=>{res.setHeader('Content-Type','text/html');res.end(req.method==='HEAD'?undefined:label);};
 const apiCalls=[];let db='ready';
 const originalPanel={
  page:async(req,res,path)=>{if(!['/cliente','/cliente/','/cliente-original.js'].includes(path))return false;res.setHeader('Content-Type','text/html');res.end('full panel '+path);return true;},
  api:async(req,res)=>{apiCalls.push(req.url);res.statusCode=200;res.end('{"ok":true}');}
 };
 const server=makeProductionServer({probe:async()=>db,portalPage:page('integration preview'),originalPanel,stage:(req,res)=>{res.statusCode=403;res.end();}});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{
  const b='http://127.0.0.1:'+server.address().port;
  for(const path of ['/cliente','/cliente/','/cliente?from=app'])assert.equal(await (await fetch(b+path)).text(),'full panel '+path.split('?')[0]);
  assert.equal(await (await fetch(b+'/cliente-original.js')).text(),'full panel /cliente-original.js');
  for(const path of ['/cliente-integracao','/cliente-integracao/'])assert.equal(await (await fetch(b+path)).text(),'integration preview');
  const r=await fetch(b+'/',{redirect:'manual'});assert.equal(r.status,302);assert.equal(r.headers.get('location'),'/cliente');
  const ok=await fetch(b+'/api/legacy',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});
  assert.equal(ok.status,200);assert.deepEqual(apiCalls,['/api/legacy']);
  db='blocked';await new Promise(r=>setTimeout(r,5));
 }finally{await new Promise(r=>server.close(r));}
 const blocked=makeProductionServer({probe:async()=> 'blocked',originalPanel});
 await new Promise(r=>blocked.listen(0,'127.0.0.1',r));
 try{
  const res=await fetch('http://127.0.0.1:'+blocked.address().port+'/api/legacy',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});
  assert.equal(res.status,503);assert.equal(apiCalls.length,1);
 }finally{await new Promise(r=>blocked.close(r));}
 const without=makeProductionServer({probe:async()=> 'ready',portalPage:page('integration preview')});
 await new Promise(r=>without.listen(0,'127.0.0.1',r));
 try{
  const b='http://127.0.0.1:'+without.address().port;
  assert.equal(await (await fetch(b+'/cliente')).text(),'integration preview');
  assert.equal((await fetch(b+'/cliente-integracao')).status,404);
  assert.equal((await fetch(b+'/api/legacy',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'})).status,405);
 }finally{await new Promise(r=>without.close(r));}
});

test('browser navigation accepts root, trailing slash and query only for enabled public HTML pages',async()=>{
 let staged=[];
 const page=label=>(req,res)=>{res.setHeader('Content-Type','text/html');res.end(req.method==='HEAD'?undefined:label);};
 const server=makeProductionServer({probe:async()=> 'ready',portalPage:page('portal'),firstAccessPage:page('first access'),stage:(req,res)=>{staged.push(req.url);res.statusCode=403;res.end();}});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 try{
  const b='http://127.0.0.1:'+server.address().port;
  for(const path of ['/','/?from=app','/?next=https://example.invalid']){
   const r=await fetch(b+path,{redirect:'manual'});assert.equal(r.status,302);assert.equal(r.headers.get('location'),'/cliente');assert.equal(r.headers.get('cache-control'),'no-store');
  }
  for(const path of ['/cliente','/cliente/','/cliente?from=app','/cliente/?from=app']){
   const r=await fetch(b+path);assert.equal(r.status,200);assert.equal(await r.text(),'portal');
  }
  for(const path of ['/primeiro-acesso','/primeiro-acesso/','/primeiro-acesso?from=app','/primeiro-acesso/?from=app']){
   const r=await fetch(b+path);assert.equal(r.status,200);assert.equal(await r.text(),'first access');
   assert.equal((await fetch(b+path,{method:'HEAD'})).status,200);
  }
  for(const path of ['/primeiro-acesso-extra','/cliente/extra','/api/health?from=app'])assert.equal((await fetch(b+path)).status,404);
  assert.equal((await fetch(b+'/primeiro-acesso',{method:'POST'})).status,405);
  assert.equal((await fetch(b+'/api/v1/auth/first-access/email-code?from=app',{method:'POST'})).status,403);
  assert.deepEqual(staged,['/api/v1/auth/first-access/email-code?from=app']);
 }finally{await new Promise(r=>server.close(r));}
 const disabled=makeProductionServer({probe:async()=> 'ready'});
 await new Promise(r=>disabled.listen(0,'127.0.0.1',r));
 try{for(const path of ['/','/cliente/','/primeiro-acesso?from=app'])assert.equal((await fetch('http://127.0.0.1:'+disabled.address().port+path)).status,404);}
 finally{await new Promise(r=>disabled.close(r));}
});

test('every readiness probe statement has balanced parentheses',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const body=src.slice(src.indexOf('export async function productionDatabaseState'),src.indexOf('export function makeProductionServer'));
 const statements=[...body.matchAll(/await q\(`([\s\S]*?)`[,)]/g)].map(m=>m[1]);
 assert.ok(statements.length>=8);
 for(const app of ['true','false'])for(const s of statements){
  const sql=s.replaceAll("${APP==='auditar-sst-qa'}",app);
  assert.equal(sql.includes('${'),false,'unexpected interpolation');
  let depth=0,quoted=false;
  for(const ch of sql){
   if(ch==="'")quoted=!quoted;
   else if(!quoted&&ch==='(')depth++;
   else if(!quoted&&ch===')'){depth--;assert.ok(depth>=0,'closing parenthesis without opening: '+sql.slice(0,80));}
  }
  assert.equal(quoted,false);assert.equal(depth,0,'unbalanced statement: '+sql.slice(0,80));
 }
});

test('readiness accepts the optional client invitation objects only with private grants',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const main=src.slice(src.indexOf("const result=await transaction('',async q=>(await q(`"),src.indexOf("AS client_invite_ok")+20);
 for(const name of ["relname NOT IN ('original_panel_config_v1','original_client_invites_v1'","to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)')"])assert.ok(main.includes(name),name);
 assert.equal(main.split("coalesce(to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)')::oid,0::oid)").length-1,4);
 assert.match(main,/NOT has_table_privilege\('public',to_regclass\('auditar_sst\.original_client_invites_v1'\)/);
 assert.match(src,/\['database_ok','tables_ok','functions_ok','panel_config_ok','client_invite_ok','management_ok','technical_documents_ok','cipa_member_invite_ok','group_manual_ok','admin_published_media_ok','director_access_ok','technician_worksite_ok','technician_company_groups_ok'\]/);
});

test('readiness accepts the optional management records and inbox only with private grants',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const main=src.slice(src.indexOf("const result=await transaction('',async q=>(await q(`"),src.indexOf("AS management_ok")+16);
 assert.ok(main.includes("relname NOT IN ('original_panel_config_v1','original_client_invites_v1','original_management_records_v1'"));
 for(const f of ['original_management_record_v1(text,uuid,jsonb)','treatment_inbox_v1(uuid)'])
  assert.equal(main.split("coalesce(to_regprocedure('auditar_sst."+f+"')::oid,0::oid)").length-1,4,f);
 assert.match(main,/NOT has_table_privilege\('public',to_regclass\('auditar_sst\.original_management_records_v1'\)/);
});

test('readiness accepts the optional technical documents only with private grants',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const main=src.slice(src.indexOf("const result=await transaction('',async q=>(await q(`"),src.indexOf("AS technical_documents_ok")+25);
 assert.ok(main.includes("'original_management_records_v1','technical_documents_v1','technical_document_media_v1'"));
 assert.equal(main.split("coalesce(to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)')::oid,0::oid)").length-1,4);
 for(const t of ['technical_documents_v1','technical_document_media_v1'])
  assert.match(main,new RegExp("NOT has_table_privilege\\('public',to_regclass\\('auditar_sst\\."+t+"'\\)"),t);
});

test('readiness leaves the optional technician agenda out of the fixed schema count',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const main=src.slice(src.indexOf("const result=await transaction('',async q=>(await q(`"),src.indexOf("AS technical_documents_ok")+25);
 assert.ok(main.includes("'r2_primary_companies_v1','r2_primary_settings_v1','technician_agenda_v1','technician_agenda_events_v1','technician_worksite_followup_v1','technician_company_groups_v1')"));
 for(const f of ['technician_agenda_v1(text,jsonb)','technician_agenda_public_v1(uuid)','technician_treatment_v1(text,jsonb)'])
  assert.equal(main.split("coalesce(to_regprocedure('auditar_sst."+f+"')::oid,0::oid)").length-1,4,f);
});

test('readiness accepts the optional Minha CIPA invitations only with private grants',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const main=src.slice(src.indexOf("const result=await transaction('',async q=>(await q(`"),src.indexOf("AS cipa_member_invite_ok")+24);
 assert.ok(main.includes("'technical_document_media_v1','cipa_member_invites_v1'"));
 assert.equal(main.split("coalesce(to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)')::oid,0::oid)").length-1,4);
 assert.match(main,/NOT has_table_privilege\('public',to_regclass\('auditar_sst\.cipa_member_invites_v1'\)/);
 assert.match(main,/NOT has_table_privilege\(current_user,to_regclass\('auditar_sst\.cipa_member_invites_v1'\)/);
});

test('readiness accepts the optional group manual records and the ADM published media only with private grants',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const main=src.slice(src.indexOf("const result=await transaction('',async q=>(await q(`"),src.indexOf("AS admin_published_media_ok")+26);
 assert.ok(main.includes("'cipa_member_invites_v1','original_group_manual_records_v1','original_group_manual_media_v1','original_director_access_v1','original_director_sessions_v1','r2_primary_companies_v1','r2_primary_settings_v1','technician_agenda_v1','technician_agenda_events_v1','technician_worksite_followup_v1','technician_company_groups_v1')"));
 for(const f of ['original_group_manual_v1(text,jsonb)','original_admin_published_media_v1(uuid,uuid,text,text,uuid)'])
  assert.equal(main.split("coalesce(to_regprocedure('auditar_sst."+f+"')::oid,0::oid)").length-1,4,f);
 for(const t of ['original_group_manual_records_v1','original_group_manual_media_v1']){
  assert.match(main,new RegExp("NOT has_table_privilege\\('public',to_regclass\\('auditar_sst\\."+t+"'\\)"),t);
  assert.match(main,new RegExp("NOT has_table_privilege\\(current_user,to_regclass\\('auditar_sst\\."+t+"'\\)"),t);
 }
});

test('director readiness: exclusion in four counts; both private tables and API-only function; false is blocked',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 const main=src.slice(src.indexOf("const result=await transaction('',async q=>(await q(`"),src.indexOf("AS director_access_ok")+21);
 assert.ok(main.includes("'original_director_access_v1','original_director_sessions_v1'"));
 assert.equal(main.split("coalesce(to_regprocedure('auditar_sst.original_director_v1(text,jsonb)')::oid,0::oid)").length-1,4);
 for(const t of ['original_director_access_v1','original_director_sessions_v1']){
  assert.ok(main.includes("NOT has_table_privilege(current_user,to_regclass('auditar_sst."+t+"')"));
  assert.ok(main.includes("NOT has_table_privilege('public',to_regclass('auditar_sst."+t+"')"));
 }
 assert.match(main,/AS director_access_ok/);
});


test('readiness excludes both legacy modules from all four fixed counts and checks private complete schemas',async()=>{
 const {readFileSync}=await import('node:fs');
 const src=readFileSync(new URL('./server.mjs',import.meta.url),'utf8');
 for(const [name,sig,key] of [['technician_worksite_followup_v1','text,jsonb','technician_worksite_ok'],['technician_company_groups_v1','jsonb','technician_company_groups_ok']]){
  assert.ok(src.includes("'"+name+"'"));
  assert.equal(src.split("coalesce(to_regprocedure('auditar_sst."+name+"("+sig+")')::oid,0::oid)").length-1,4);
  assert.ok(src.includes("NOT has_table_privilege(current_user,to_regclass('auditar_sst."+name+"')"));
  assert.ok(src.includes("NOT has_table_privilege('public',to_regclass('auditar_sst."+name+"')"));
  assert.ok(src.includes("relrowsecurity FROM pg_class WHERE oid=to_regclass('auditar_sst."+name+"')"));
  assert.ok(src.includes('ELSE false END) AS '+key));
 }
});
