// Media-only fail-closed guard; never infer DB branch from a Worker variable alone.
export const R2_DATABASE_PREFLIGHT_SQL = "SELECT current_setting('neon.branch_id',true)=$1 AS expected_branch, current_setting('neon.project_id',true)=$2 AS expected_project, current_setting('neon.endpoint_id',true)=$3 AS expected_endpoint, (SELECT count(*)=3 AND bool_and(source='configuration file' AND ((name='neon.endpoint_id' AND context='superuser') OR (name IN ('neon.branch_id','neon.project_id') AND context='postmaster'))) FROM pg_settings WHERE name IN ('neon.branch_id','neon.project_id','neon.endpoint_id')) AS provider_settings, pg_has_role(session_user,'auditar_sst_api','MEMBER') AS api_member, coalesce((SELECT bool_and(has_function_privilege('auditar_sst_api',p.oid,'EXECUTE')) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='auditar_sst' AND p.proname='r2_shadow_receipt_v1' AND p.pronargs=9),false) AS receipt_execute";
export function validR2DatabaseConfig(env){
 return /^br-[a-z0-9-]+$/.test(env?.SST_R2_QA_NEON_BRANCH_ID??'')&&
 /^[a-z0-9-]+$/.test(env?.SST_R2_QA_NEON_PROJECT_ID??'')&&
 /^ep-[a-z0-9-]+$/.test(env?.SST_R2_QA_NEON_ENDPOINT_ID??'')&&
 typeof env?.SST_MEDIA?.put==='function'&&typeof env?.SST_MEDIA?.get==='function';
}
export async function verifyR2Database(client,env){
 if(!validR2DatabaseConfig(env))return false;
 const res=await client.query(R2_DATABASE_PREFLIGHT_SQL,[env.SST_R2_QA_NEON_BRANCH_ID,env.SST_R2_QA_NEON_PROJECT_ID,env.SST_R2_QA_NEON_ENDPOINT_ID]);
 const r=res?.rows?.[0];
 return ['expected_branch','expected_project','expected_endpoint','provider_settings','api_member','receipt_execute'].every(k=>r?.[k]===true);
}
