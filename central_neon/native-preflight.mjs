// Read-only preflight, no user rows or credentials returned.
// Intended for a trusted server process only; never publish as a public route.
import {postgresOptions} from './native-hosting.mjs';
import {createSstDatabase} from './native-infrastructure.mjs';
export async function checkNativeDatabase({env,Pool}){
 if(env.SST_ENVIRONMENT!=='homologacao'||env.VERCEL_ENV==='production')return {ok:false,code:'wrong_environment'};
 let pool;
 try{
  pool=new Pool(postgresOptions(env.SST_DATABASE_URL));
  return await checkNativePermissions(pool);
 }catch{return {ok:false,code:'database_unavailable'};}
 finally{if(pool)try{await pool.end();}catch{}}
}
// Shared read-only permission probe. The caller must validate the connection
// for its own environment before supplying the pool. Does not own the pool.
export async function checkNativePermissions(pool){
 try{
  const {transaction}=createSstDatabase(pool);
  const result=await transaction('',async q=>(await q(`
   SELECT current_user = 'auditar_sst_api' AS restricted_role,
    session_user = 'auditar_sst_native_login' AS expected_login,
    current_setting('auditar.subject',true) = '' AS no_subject,
    has_schema_privilege(current_user,'auditar_sst','USAGE') AS schema_ok,
    has_function_privilege(current_user,'auditar_sst.device_session()','EXECUTE') AS session_ok,
    has_function_privilege(current_user,'auditar_sst.native_login_allow_v1(text,text)','EXECUTE') AS limiter_ok,
    has_function_privilege(current_user,'auditar_sst.private_media_get_v1(uuid,text,text,uuid)','EXECUTE') AS media_ok,
    NOT has_table_privilege(current_user,'auditar_sst.private_media_pilot_v1','SELECT') AS media_private,
    NOT has_table_privilege(current_user,'auditar_sst.native_login_limits_v1','SELECT') AS limits_private,

    has_function_privilege(current_user,'auditar_sst.company_followup_v1(uuid,jsonb)','EXECUTE') AS followup_ok,
    has_function_privilege(current_user,'auditar_sst.client_panel_catalog_v1(uuid)','EXECUTE') AS client_catalog_ok,
    has_function_privilege(current_user,'auditar_sst.external_report_v1(uuid,uuid,text,jsonb)','EXECUTE') AS external_report_ok,
    has_function_privilege(current_user,'auditar_sst.external_finding_photo_v1(uuid,uuid,uuid,text,jsonb)','EXECUTE') AS external_photo_ok,
    NOT has_table_privilege(current_user,'auditar_sst.external_reports_v1','SELECT,INSERT,UPDATE,DELETE') AS external_report_private,
    NOT has_table_privilege(current_user,'auditar_sst.external_finding_photos_v1','SELECT,INSERT,UPDATE,DELETE') AS external_photo_private,
    has_function_privilege(current_user,'auditar_sst.finding_action_v1(uuid,uuid,text,jsonb)','EXECUTE') AS action_ok,
    NOT has_table_privilege(current_user,'auditar_sst.finding_action_assignments_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') AS action_private,
    NOT has_function_privilege('public','auditar_sst.finding_action_v1(uuid,uuid,text,jsonb)','EXECUTE') AS action_no_public,
    has_function_privilege(current_user,'auditar_sst.finding_correction_evidence_v1(uuid,uuid,text,jsonb)','EXECUTE') AS correction_evidence_ok,
    NOT has_table_privilege(current_user,'auditar_sst.finding_correction_photos_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') AS correction_evidence_private,
    NOT has_function_privilege('public','auditar_sst.finding_correction_evidence_v1(uuid,uuid,text,jsonb)','EXECUTE') AS correction_evidence_no_public,
    NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=current_user AND (rolsuper OR rolbypassrls OR rolcreaterole OR rolcreatedb)) AS least_privilege
  `,[])).rows[0]);
  const required=['restricted_role','expected_login','no_subject','schema_ok','session_ok','limiter_ok','media_ok','media_private','limits_private','followup_ok','client_catalog_ok','external_report_ok','external_photo_ok','external_report_private','external_photo_private','action_ok','action_private','action_no_public','correction_evidence_ok','correction_evidence_private','correction_evidence_no_public','least_privilege'];
  const checks=Object.fromEntries(required.map(k=>[k,result?.[k]===true]));
  return {ok:Object.values(checks).every(Boolean),checks};
 }catch{return {ok:false,code:'database_unavailable'};}
}
