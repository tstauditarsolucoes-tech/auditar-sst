// Production rehearsal on a throwaway Neon branch copied from production (optional second argument: volta).
// Runs on a machine that reaches Neon; reads the branch URL once from /tmp/ensaio.url (then deletes it).
// Applies the 20 migrations of docs/PLANO_PRODUCAO_SST.md in order, from a pinned commit,
// then runs tools/preproducao_v1/verificar.sql (READ ONLY) and the server's fixed schema count.
import fs from 'node:fs';
import crypto from 'node:crypto';
const pg=(await import('/app/node_modules/pg/lib/index.js')).default;
const url=fs.readFileSync('/tmp/ensaio.url','utf8').trim();fs.unlinkSync('/tmp/ensaio.url');
const SHA=process.argv[2];
if(!/^[0-9a-f]{40}$/.test(SHA||''))throw Error('pinned commit required');
const base='https://raw.githubusercontent.com/tstauditarsolucoes-tech/auditar-sst/'+SHA+'/';
const order=[
 '20261223-publication-finalized-guard','20261223-publication-source-projection','20261223-publication-media-share',
 '20261223-publication-media-management','20261225-original-panel-config','20261228-original-client-invite',
 '20261228-original-panel-session-sliding','20261228-r2-published-report-backfill','20261229-r2-primary-companies',
 '20261228-publication-pdf-replacement','20261228-original-panel-management','20261228-technical-documents',
 '20261228-cipa-member-invite','20261228-original-panel-management-archive','20261228-original-group-manual',
 '20261228-original-admin-published-media','20261229-original-director-access','20261229-cipa-member-access-lifecycle',
 '20261229-client-invite-conflicts','20261229-cipa-member-review-fixes',
];
const log=(...a)=>console.log(new Date().toISOString().slice(11,19),...a);
const get=async path=>{const r=await fetch(base+path);if(!r.ok)throw Error('fetch '+path+' '+r.status);return r.text();};
const client=new pg.Client({connectionString:url,ssl:{rejectUnauthorized:true},statement_timeout:120000});
await client.connect();
const who=(await client.query("SELECT current_user AS role, current_database() AS db, (SELECT count(*) FROM auditar_sst.companies) AS companies")).rows[0];
log('connected',JSON.stringify(who));
// Mode "volta": the documented way back, in reverse order (docs/PLANO_PRODUCAO_SST.md, section 2.2).
const back=process.argv[3]==='volta';
const files=back?order.slice(3).reverse().map(x=>x+'-rollback').concat('20261223-publication-rollback'):order;
const failed=[];
for(const [i,name] of files.entries()){
 const text=await get('central_neon/migrations/'+name+'.sql');
 const sha=crypto.createHash('sha256').update(text).digest('hex').slice(0,12),t0=Date.now();
 try{await client.query(text);log('OK',i+1,name,sha,(Date.now()-t0)+'ms');}
 catch(e){
  failed.push(name);
  log('FAIL',i+1,name,sha,e.code,String(e.message).slice(0,220),e.where?'| '+String(e.where).replace(/\s+/g,' ').slice(0,200):'');
  try{await client.query('ROLLBACK');}catch{}
 }
}
const v=(await get('tools/preproducao_v1/verificar.sql')).replace(/--[^\n]*/g,'');
const q=v.slice(v.indexOf('WITH'),v.lastIndexOf('ROLLBACK')).trim().replace(/;$/,'');
await client.query('BEGIN READ ONLY');await client.query('SET LOCAL search_path = pg_catalog');
const rows=(await client.query(q)).rows;
const counts=(await client.query(`SELECT
 (SELECT count(*) FROM pg_class WHERE relnamespace=to_regnamespace('auditar_sst') AND relkind IN ('r','p') AND relname NOT IN ('original_panel_config_v1','original_client_invites_v1','original_management_records_v1','technical_documents_v1','technical_document_media_v1','cipa_member_invites_v1','original_group_manual_records_v1','original_group_manual_media_v1','original_director_access_v1','original_director_sessions_v1','r2_primary_companies_v1','r2_primary_settings_v1')) AS tables,
 (SELECT count(*) FROM pg_proc WHERE pronamespace=to_regnamespace('auditar_sst') AND oid NOT IN (SELECT coalesce(to_regprocedure(x)::oid,0::oid) FROM unnest(ARRAY['auditar_sst.original_publication_time_v1(text)','auditar_sst.original_publication_projection_v1(uuid,text,bigint)','auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)','auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)','auditar_sst.original_panel_config_valid_v1(jsonb)','auditar_sst.original_client_invite_v1(text,uuid,jsonb)','auditar_sst.original_management_record_v1(text,uuid,jsonb)','auditar_sst.treatment_inbox_v1(uuid)','auditar_sst.technical_document_v1(text,uuid,jsonb)','auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)','auditar_sst.original_group_manual_v1(text,jsonb)','auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)','auditar_sst.original_director_v1(text,jsonb)','auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)','auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)','auditar_sst.r2_primary_enabled_v1(uuid)']) x)) AS functions,
 to_regprocedure('auditar_sst.original_client_permissions_edit_v1(uuid,jsonb)') IS NOT NULL AS perm_edit,
 to_regprocedure('auditar_sst.client_panel_visible_v1(uuid)') IS NOT NULL AS visible,
 to_regprocedure('auditar_sst.original_company_create_web_v1(text,text,text,text,text)') IS NOT NULL AS create_web,
 (SELECT count(*) FROM auditar_sst.r2_primary_companies_v1) AS r2_list,
 (SELECT total_quota_bytes FROM auditar_sst.r2_primary_settings_v1) AS r2_total`)).rows[0];
await client.query('ROLLBACK');
log('VERIFIER',rows.length,'OK',rows.filter(r=>r.resultado==='OK').length);
for(const r of rows.filter(r=>r.resultado!=='OK'))log('NOT OK',r.resultado,r.tipo,r.objeto,JSON.stringify(r.atual).slice(0,220));
log('SCHEMA COUNT',JSON.stringify(counts));
log('DONE failed='+failed.length+(failed.length?' '+failed.join(','):''));
await client.end();
