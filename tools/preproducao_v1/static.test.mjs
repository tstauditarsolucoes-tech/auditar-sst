import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';

const sql=readFileSync(new URL('./verificar.sql',import.meta.url),'utf8');
const plan=readFileSync(new URL('../../docs/PLANO_PRODUCAO_SST.md',import.meta.url),'utf8');
const review=readFileSync(new URL('../../docs/REVISAO_CHATGPT_CICLO_CIPA_20261229.md',import.meta.url),'utf8');
const ordered=[
 '20261223-publication-finalized-guard','20261223-publication-source-projection','20261223-publication-media-share',
 '20261223-publication-media-management','20261225-original-panel-config','20261228-original-client-invite',
 '20261228-original-panel-session-sliding','20261228-r2-published-report-backfill','20261229-r2-primary-companies',
 '20261228-publication-pdf-replacement','20261228-original-panel-management','20261228-technical-documents',
 '20261228-cipa-member-invite','20261228-original-panel-management-archive','20261228-original-group-manual',
 '20261228-original-admin-published-media','20261229-original-director-access','20261229-cipa-member-access-lifecycle',
 '20261229-client-invite-conflicts','20261229-cipa-member-review-fixes',
];
const readMigration=name=>readFileSync(new URL('../../central_neon/migrations/'+name+'.sql',import.meta.url),'utf8');
const md5=s=>createHash('md5').update(s).digest('hex');
const funcs=[...sql.matchAll(/^\s*\('auditar_sst\.(\w+)\(([^\n']*)\)', '([a-f\d]{32})', (true|false), (true|false), '([^']+)', '([^']+)'\)/gm)]
 .map(([_,name,args,hash,definer,api,config,source])=>({name,args,hash,definer:definer==='true',api:api==='true',config,source}));
const tables=[...sql.matchAll(/^\s*\('auditar_sst\.(\w+)', 'r', (true|false), (true|false)\)/gm)].map(m=>m[1]);

test('only read-only transaction and one catalog SELECT; no mutation or app invocation',()=>{
 // Ignore comments and SQL strings before looking at executable tokens.
 const clean=sql.replace(/--[^\n]*/g,'').replace(/'(?:''|[^'])*'/g,"''").trim();
 const statements=clean.split(';').map(x=>x.trim()).filter(Boolean);
 assert.equal(statements.length,4);
 assert.match(statements[0],/^BEGIN READ ONLY$/i);
 assert.match(statements[1],/^SET LOCAL search_path = pg_catalog$/i);
 assert.match(statements[2],/^WITH\s+expected_functions\b/i);
 assert.match(statements[2],/SELECT tipo,objeto,resultado,esperado,atual FROM results ORDER BY tipo,objeto$/i);
 assert.match(statements[3],/^ROLLBACK$/i);
 assert.doesNotMatch(statements[2],/\b(INSERT|UPDATE|DELETE|MERGE|TRUNCATE|CREATE|ALTER|DROP|GRANT|REVOKE|COPY|CALL|DO|LOCK|EXECUTE|INTO|VACUUM|ANALYZE|SET_CONFIG)\b/i);
 assert.doesNotMatch(statements[2],/\bauditar_sst\s*\./i);
 assert.doesNotMatch(clean,/\\(i|ir|gexec|!|connect)\b/i);
 const relations=[...statements[2].matchAll(/(?<!DISTINCT )\b(?:FROM|JOIN)\s+([a-z_][a-z_0-9]*)/gi)].map(m=>m[1].toLowerCase());
 const allowed=new Set(['pg_proc','pg_class','pg_attribute','pg_policy','pg_constraint','pg_roles','pg_auth_members','aclexplode','expected_functions','expected_tables','expected_columns','expected_constraint','roles','function_meta','table_meta','column_meta','constraint_meta','role_meta','results']);
 for(const name of relations)assert.ok(allowed.has(name),name);
});
test('fixed manifest, full coverage and no duplicate object identities',()=>{
 assert.equal(funcs.length,28); assert.equal(new Set(funcs.map(f=>f.name+'('+f.args+')')).size,28);
 assert.equal(tables.length,16); assert.equal(new Set(tables).size,16);
 for(const name of ['original_director_access_v1','original_director_sessions_v1','cipa_member_invites_v1','original_client_invites_v1','technical_documents_v1','technical_document_media_v1','original_panel_config_v1','original_management_records_v1','original_group_manual_records_v1','original_group_manual_media_v1','private_media_pilot_v1','cipa_mandates_v1','cipa_member_links','cipa_member_profiles_v1'])assert.ok(tables.includes(name),name);
 assert.match(sql,/'archived_at', 'timestamp with time zone', false/);
 assert.match(sql,/'archived_by', 'uuid', false/);
 assert.match(sql,/'r2_size_bytes', 'integer', false/);
 assert.match(sql,/'data', 'bytea', false/);
 assert.match(sql,/private_media_storage_v1/);
 assert.match(plan,/50 linhas esperadas/);
});
test('all 20 migrations represented and every body fingerprint matches source, including intermediate versions',()=>{
 const final=new Map();
 for(const file of ordered){
  const source=readMigration(file);
  const matches=[...source.matchAll(/CREATE(?: OR REPLACE)? FUNCTION auditar_sst\.(\w+)\((.*?)\)(.*?)\bAS\s+(\$\w*\$)(.*?)\4/gis)];
  assert.ok(matches.length,file); assert.ok(plan.includes(file+'.sql'),file);
  for(const [_,name,args,definition,tag,body] of matches){
   const hash=md5(body);
   assert.ok(plan.includes(hash),file+':'+name);
   final.set(name,{hash,source:file+'.sql',definer:/SECURITY DEFINER/i.test(definition)});
  }
 }
 assert.equal(final.size,26);
 for(const [name,expected] of final){
  const f=funcs.find(x=>x.name===name);
  assert.ok(f,name);
  assert.equal(f.hash,expected.hash,name);
  assert.equal(f.source,expected.source,name);
  assert.equal(f.definer,expected.definer,name);
 }
 assert.deepEqual(funcs.filter(f=>f.source==='BASE_QA_22_12').map(f=>f.name).sort(),['cipa_mandates_v1','cipa_staff_overview_v1']);
});
test('29 December hashes and no API grants on private helpers',()=>{
 for(const [name,expected] of Object.entries({original_director_v1:'7bd8e8fa9c5336bfc24c49381a9bf4db',cipa_member_invite_v1:'3b49205044d16d790186ed864a5a8375',original_client_invite_v1:'b769c9bedc3b59e3cc1a51a945f2665b'})){
  const f=funcs.find(x=>x.name===name);
  assert.equal(f.hash,expected);assert.equal(f.api,true);assert.equal(f.definer,true);
 }
 for(const name of ['original_publication_time_v1','original_panel_config_valid_v1','cipa_member_scope'])assert.equal(funcs.find(x=>x.name===name).api,false);
});
test('fail closed on missing/different objects; owner, path, direct ACL and effective privileges are checked',()=>{
 assert.match(sql,/WHEN oid IS NULL THEN 'FALTA'/);
 assert.match(sql,/actual_md5 IS DISTINCT FROM expected_md5/);
 assert.match(sql,/actual_definer IS DISTINCT FROM expected_definer/);
 assert.match(sql,/actual_config IS DISTINCT FROM expected_config/);
 assert.match(sql,/actual_owner IS DISTINCT FROM 'neondb_owner'/);
 assert.match(sql,/actual_grants IS DISTINCT FROM CASE WHEN expected_api/);
 assert.match(sql,/x\.grantee=0 THEN 'PUBLIC'/);
 assert.match(sql,/x\.is_grantable/);
 assert.match(sql,/has_function_privilege\(r\.api_oid/);
 assert.match(sql,/actual_login IS DISTINCT FROM false/);
 for(const term of ['actual_rls IS DISTINCT FROM expected_rls','api_table IS DISTINCT FROM false','api_column IS DISTINCT FROM false','login_table IS DISTINCT FROM false','login_column IS DISTINCT FROM false','column_acls<>0','policy_count<>0','can_set_role IS DISTINCT FROM true','login_inherits IS DISTINCT FROM false','api_owner IS DISTINCT FROM false','login_owner IS DISTINCT FROM false'])assert.ok(sql.includes(term),term);
 assert.match(sql,/'DIFERENTE' ELSE 'OK'/);
});
test('plan covers reverse order, explicit environment gates, and review stays documentary',()=>{
 const section=plan.split('### 2.2.')[1].split('### 2.3.')[0];
 const got=[...section.matchAll(/^\d+\. `([^\n`]+-rollback\.sql)`/gm)].map(x=>x[1]);
 const expected=ordered.slice(3).reverse().map(x=>x+'-rollback.sql').concat('20261223-publication-rollback.sql');
 assert.deepEqual(got,expected);
 for(const file of got)assert.ok(readMigration(file.slice(0,-4)).length,file);
 for(const flag of ['SST_DIRECTOR_INVITE_QA','SST_CIPA_MEMBER_QA','SST_CIPA_MEMBER_WRITE_QA','SST_CIPA_MEMBER_INVITE_QA','SST_CIPA_MEMBER_ORIGINAL_QA','SST_CIPA_STAFF_QA','SST_CIPA_STAFF_WRITE_QA'])assert.ok(plan.includes(flag),flag);
 assert.match(plan,/Não executar esse SQL em produção/);
 for(let i=1;i<=8;i++)assert.ok(review.includes('CICLO-0'+i));
});
