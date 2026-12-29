// Definitive server: restricted database and explicitly gated identity/sync.
// The complete operational product is not released yet.
import http from 'node:http';
import {pathToFileURL} from 'node:url';
import {productionConfig,productionPostgresOptions,APP,ENVIRONMENT,ORIGIN} from './config.mjs';
import {checkNativePermissions} from '../central_neon/native-preflight.mjs';
import {createSstDatabase} from '../central_neon/native-infrastructure.mjs';
import {createProductionIdentityCandidate} from './identity-runtime.mjs';
import {createStageHttpHandler} from './stage-http.mjs';
import {createProductionR2} from './r2-production.mjs';
import {adminEvidenceBinary} from './admin-panel-runtime.mjs';
import {clientMediaIsPath,clientMediaIsBinary} from './client-panel-media-runtime.mjs';
import {loadOriginalPortalPage,loadFirstAccessPage} from './original-portal-page.mjs';
import {loadOriginalTechnicianWeb} from './technician-web-page.mjs';
import {isOriginalMediaPath} from './production-media-runtime.mjs';
import {fullPanelEnabled,createFullPanelPage,createLegacyHttp} from './original-panel-runtime.mjs';
import {technicalDocumentsMediaPath} from './technical-documents-runtime.mjs';
export async function productionDatabaseState(env,Pool){
 productionConfig(env);
 if(!env.SST_DATABASE_URL)return 'not_configured';
 let pool;
 try{
  pool=new Pool(productionPostgresOptions(env.SST_DATABASE_URL));
  pool.on?.('error',()=>{});
  if((await checkNativePermissions(pool)).ok!==true)return 'blocked';
  // Check the installed application schema and that unauthenticated sessions
  // never receive a usable account. No customer rows or credentials returned.
  const {transaction}=createSstDatabase(pool);
  const result=await transaction('',async q=>(await q(`
   SELECT current_database()='neondb' AS database_ok,
    (SELECT count(*) FROM pg_class WHERE relnamespace=to_regnamespace('auditar_sst') AND relkind IN ('r','p') AND relname NOT IN ('original_panel_config_v1','original_client_invites_v1','original_management_records_v1','technical_documents_v1','technical_document_media_v1','cipa_member_invites_v1','original_group_manual_records_v1','original_group_manual_media_v1','original_director_access_v1','original_director_sessions_v1','r2_primary_companies_v1','r2_primary_settings_v1','technician_agenda_v1','technician_agenda_events_v1','technician_worksite_followup_v1','technician_company_groups_v1'))=91 AS tables_ok,
    ((SELECT count(*) FROM pg_proc WHERE pronamespace=to_regnamespace('auditar_sst')
      AND oid NOT IN (coalesce(to_regprocedure('auditar_sst.original_publication_time_v1(text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_projection_v1(uuid,text,bigint)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.original_panel_config_valid_v1(jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_management_record_v1(text,uuid,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.treatment_inbox_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_director_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_agenda_v1(text,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.technician_agenda_public_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_treatment_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_worksite_followup_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_company_groups_v1(jsonb)')::oid,0::oid)))=149
     OR ((SELECT count(*) FROM pg_proc WHERE pronamespace=to_regnamespace('auditar_sst')
      AND oid NOT IN (coalesce(to_regprocedure('auditar_sst.original_publication_time_v1(text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_projection_v1(uuid,text,bigint)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.original_panel_config_valid_v1(jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_management_record_v1(text,uuid,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.treatment_inbox_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_director_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_agenda_v1(text,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.technician_agenda_public_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_treatment_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_worksite_followup_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_company_groups_v1(jsonb)')::oid,0::oid)))=150
         AND to_regprocedure('auditar_sst.original_client_permissions_edit_v1(uuid,jsonb)') IS NOT NULL)
     OR ((SELECT count(*) FROM pg_proc WHERE pronamespace=to_regnamespace('auditar_sst')
      AND oid NOT IN (coalesce(to_regprocedure('auditar_sst.original_publication_time_v1(text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_projection_v1(uuid,text,bigint)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.original_panel_config_valid_v1(jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_management_record_v1(text,uuid,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.treatment_inbox_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_director_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_agenda_v1(text,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.technician_agenda_public_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_treatment_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_worksite_followup_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_company_groups_v1(jsonb)')::oid,0::oid)))=151
         AND to_regprocedure('auditar_sst.original_client_permissions_edit_v1(uuid,jsonb)') IS NOT NULL
         AND to_regprocedure('auditar_sst.client_panel_visible_v1(uuid)') IS NOT NULL)
     OR ((SELECT count(*) FROM pg_proc WHERE pronamespace=to_regnamespace('auditar_sst')
      AND oid NOT IN (coalesce(to_regprocedure('auditar_sst.original_publication_time_v1(text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_projection_v1(uuid,text,bigint)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.original_panel_config_valid_v1(jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_management_record_v1(text,uuid,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.treatment_inbox_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.original_director_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_agenda_v1(text,jsonb)')::oid,0::oid),coalesce(to_regprocedure('auditar_sst.technician_agenda_public_v1(uuid)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_treatment_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_worksite_followup_v1(text,jsonb)')::oid,0::oid),
       coalesce(to_regprocedure('auditar_sst.technician_company_groups_v1(jsonb)')::oid,0::oid)))=152
         AND to_regprocedure('auditar_sst.original_client_permissions_edit_v1(uuid,jsonb)') IS NOT NULL
         AND to_regprocedure('auditar_sst.client_panel_visible_v1(uuid)') IS NOT NULL
         AND to_regprocedure('auditar_sst.original_company_create_web_v1(text,text,text,text,text)') IS NOT NULL)) AS functions_ok,
    -- Optional panel configuration (20261225): absent, or present with private table and API-only function.
    (CASE WHEN to_regclass('auditar_sst.original_panel_config_v1') IS NULL AND to_regprocedure('auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)') IS NULL
      AND to_regprocedure('auditar_sst.original_panel_config_valid_v1(jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.original_panel_config_v1') IS NOT NULL AND to_regprocedure('auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)') IS NOT NULL
      AND to_regprocedure('auditar_sst.original_panel_config_valid_v1(jsonb)') IS NOT NULL THEN
      coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
       FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)')),false)
      AND NOT has_function_privilege('public',to_regprocedure('auditar_sst.original_panel_config_valid_v1(jsonb)'),'EXECUTE')
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.original_panel_config_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.original_panel_config_v1'),'SELECT,INSERT,UPDATE,DELETE')
     ELSE false END) AS panel_config_ok,
    -- Optional client invitations (20261228): absent, or present with private table and API-only function.
    (CASE WHEN to_regclass('auditar_sst.original_client_invites_v1') IS NULL AND to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.original_client_invites_v1') IS NOT NULL AND to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)') IS NOT NULL THEN
      coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
       FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)')),false)
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.original_client_invites_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.original_client_invites_v1'),'SELECT,INSERT,UPDATE,DELETE')
     ELSE false END) AS client_invite_ok,
    -- Optional management records and treatment inbox (20261228): all absent, or all present and private.
    (CASE WHEN to_regclass('auditar_sst.original_management_records_v1') IS NULL AND to_regprocedure('auditar_sst.original_management_record_v1(text,uuid,jsonb)') IS NULL
       AND to_regprocedure('auditar_sst.treatment_inbox_v1(uuid)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.original_management_records_v1') IS NOT NULL AND to_regprocedure('auditar_sst.original_management_record_v1(text,uuid,jsonb)') IS NOT NULL
       AND to_regprocedure('auditar_sst.treatment_inbox_v1(uuid)') IS NOT NULL THEN
      coalesce((SELECT bool_and(prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE'))
       FROM pg_proc WHERE oid IN (to_regprocedure('auditar_sst.original_management_record_v1(text,uuid,jsonb)'),to_regprocedure('auditar_sst.treatment_inbox_v1(uuid)'))),false)
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.original_management_records_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.original_management_records_v1'),'SELECT,INSERT,UPDATE,DELETE')
     ELSE false END) AS management_ok,
    -- Optional technical documents (20261228): all absent, or all present and private.
    (CASE WHEN to_regclass('auditar_sst.technical_documents_v1') IS NULL AND to_regclass('auditar_sst.technical_document_media_v1') IS NULL
       AND to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.technical_documents_v1') IS NOT NULL AND to_regclass('auditar_sst.technical_document_media_v1') IS NOT NULL
       AND to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)') IS NOT NULL THEN
      coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
       FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.technical_document_v1(text,uuid,jsonb)')),false)
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.technical_documents_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.technical_documents_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.technical_document_media_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.technical_document_media_v1'),'SELECT,INSERT,UPDATE,DELETE')
     ELSE false END) AS technical_documents_ok,
    -- Optional Minha CIPA invitations (20261228): absent, or present with private table and API-only function.
    (CASE WHEN to_regclass('auditar_sst.cipa_member_invites_v1') IS NULL AND to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.cipa_member_invites_v1') IS NOT NULL AND to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)') IS NOT NULL THEN
      coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
       FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)')),false)
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.cipa_member_invites_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.cipa_member_invites_v1'),'SELECT,INSERT,UPDATE,DELETE')
     ELSE false END) AS cipa_member_invite_ok,
    -- Optional group manual records (20261228): both tables private, the function absent
    -- (never applied, or rolled back with the history kept) or present and API-only.
    (CASE WHEN to_regclass('auditar_sst.original_group_manual_records_v1') IS NULL AND to_regclass('auditar_sst.original_group_manual_media_v1') IS NULL
       AND to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.original_group_manual_records_v1') IS NOT NULL AND to_regclass('auditar_sst.original_group_manual_media_v1') IS NOT NULL THEN
      (to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)') IS NULL OR
       coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
        FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)')),false))
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.original_group_manual_records_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.original_group_manual_records_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.original_group_manual_media_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.original_group_manual_media_v1'),'SELECT,INSERT,UPDATE,DELETE')
     ELSE false END) AS group_manual_ok,
    -- Optional ADM read of published app media (20261228): absent, or present and API-only.
    (CASE WHEN to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)') IS NULL THEN true
     ELSE coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
       FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)')),false) END) AS admin_published_media_ok,
    -- Optional director access: both tables absent, or both private with
    -- API-only SECURITY DEFINER function (rollback may retain history).
    (CASE WHEN to_regclass('auditar_sst.original_director_access_v1') IS NULL AND to_regclass('auditar_sst.original_director_sessions_v1') IS NULL
      AND to_regprocedure('auditar_sst.original_director_v1(text,jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.original_director_access_v1') IS NOT NULL AND to_regclass('auditar_sst.original_director_sessions_v1') IS NOT NULL THEN
      (to_regprocedure('auditar_sst.original_director_v1(text,jsonb)') IS NULL OR
       coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
        FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_director_v1(text,jsonb)')),false))
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.original_director_access_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.original_director_access_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.original_director_sessions_v1'),'SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.original_director_sessions_v1'),'SELECT,INSERT,UPDATE,DELETE')
     ELSE false END) AS director_access_ok,
    -- Optional technician legacy module: all absent or complete and private.
    (CASE WHEN to_regclass('auditar_sst.technician_worksite_followup_v1') IS NULL AND to_regprocedure('auditar_sst.technician_worksite_followup_v1(text,jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.technician_worksite_followup_v1') IS NOT NULL AND to_regprocedure('auditar_sst.technician_worksite_followup_v1(text,jsonb)') IS NOT NULL THEN
      coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
       FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.technician_worksite_followup_v1(text,jsonb)')),false)
      AND coalesce((SELECT relrowsecurity FROM pg_class WHERE oid=to_regclass('auditar_sst.technician_worksite_followup_v1')),false)
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.technician_worksite_followup_v1'),'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.technician_worksite_followup_v1'),'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
     ELSE false END) AS technician_worksite_ok,
    -- Optional technician legacy module: all absent or complete and private.
    (CASE WHEN to_regclass('auditar_sst.technician_company_groups_v1') IS NULL AND to_regprocedure('auditar_sst.technician_company_groups_v1(jsonb)') IS NULL THEN true
     WHEN to_regclass('auditar_sst.technician_company_groups_v1') IS NOT NULL AND to_regprocedure('auditar_sst.technician_company_groups_v1(jsonb)') IS NOT NULL THEN
      coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')
       FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.technician_company_groups_v1(jsonb)')),false)
      AND coalesce((SELECT relrowsecurity FROM pg_class WHERE oid=to_regclass('auditar_sst.technician_company_groups_v1')),false)
      AND NOT has_table_privilege(current_user,to_regclass('auditar_sst.technician_company_groups_v1'),'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      AND NOT has_table_privilege('public',to_regclass('auditar_sst.technician_company_groups_v1'),'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
     ELSE false END) AS technician_company_groups_ok
  `)).rows[0]);
  if(!['database_ok','tables_ok','functions_ok','panel_config_ok','client_invite_ok','management_ok','technical_documents_ok','cipa_member_invite_ok','group_manual_ok','admin_published_media_ok','director_access_ok','technician_worksite_ok','technician_company_groups_ok'].every(k=>result?.[k]===true))return 'blocked';
  if(env.SST_TECH_WEB_ENROLL_STAGE==='true'){
   const grant=await transaction('',async q=>(await q(`
    SELECT coalesce((SELECT prosecdef
     AND has_function_privilege(current_user,oid,'EXECUTE')
     AND NOT has_function_privilege('public',oid,'EXECUTE')
     FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_company_create_web_v1(text,text,text,text,text)')),false)
     AND NOT has_table_privilege(current_user,'auditar_sst.web_sync_company_gate_v1','SELECT,INSERT,UPDATE,DELETE')
     AND NOT has_table_privilege('public','auditar_sst.web_sync_company_gate_v1','SELECT,INSERT,UPDATE,DELETE')
     AS web_enrollment_permissions
   `)).rows[0]);
   if(grant?.web_enrollment_permissions!==true)return 'blocked';
  }
  if(env.SST_TECH_PUBLICATION_STAGE==='true'){
   const grant=await transaction('',async q=>(await q(`
    SELECT coalesce((SELECT prosecdef
     AND has_function_privilege(current_user,oid,'EXECUTE')
     AND NOT has_function_privilege('public',oid,'EXECUTE')
     FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.publish_synced_inspection(uuid,text,bigint,jsonb,jsonb,uuid,text)')),false)
     AND coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE')
     AND NOT has_function_privilege('public',oid,'EXECUTE')
     FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_publication_projection_v1(uuid,text,bigint)')),false) AS publication_permissions
   `)).rows[0]);
   if(grant?.publication_permissions!==true)return 'blocked';
  }
  if(env.SST_TECH_PUBLICATION_MEDIA_STAGE==='true'){
   const grant=await transaction('',async q=>(await q(`
    SELECT coalesce((SELECT prosecdef AND has_function_privilege(current_user,oid,'EXECUTE')
     AND NOT has_function_privilege('public',oid,'EXECUTE')
     FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)')),false)
     AND NOT has_table_privilege(current_user,'auditar_sst.portal_media_links_v1','SELECT,INSERT,UPDATE,DELETE')
     AS publication_media_permissions
   `)).rows[0]);
   if(grant?.publication_media_permissions!==true)return 'blocked';
  }
  if(env.SST_MEDIA_STAGE==='true'){
   const grant=await transaction('',async q=>(await q(`
    SELECT has_function_privilege(current_user,'auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer)','EXECUTE')
      AND NOT has_function_privilege('public','auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer)','EXECUTE')
      AND NOT has_table_privilege(current_user,'auditar_sst.r2_shadow_receipts_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      AND NOT has_table_privilege('public','auditar_sst.r2_shadow_receipts_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      AS receipt_private
    `)).rows[0]);
   if(grant?.receipt_private!==true)return 'blocked';
  }
  if(env.SST_R2_PRIMARY_COMPANIES==='true'){
   if(env.SST_R2_PRIMARY_INTERNAL_QA==='true'||env.SST_MEDIA_STAGE!=='true')return 'blocked';
   const grant=await transaction('',async q=>(await q(`
    SELECT (SELECT count(*)=3 AND bool_and(prosecdef AND has_function_privilege(current_user,oid,'EXECUTE')
     AND NOT has_function_privilege('public',oid,'EXECUTE'))
     FROM pg_proc WHERE oid IN (to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)'),
       to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)'),
       to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)')))
    AND EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='auditar_sst.private_media_pilot_v1'::regclass AND attname='r2_size_bytes' AND NOT attisdropped)
    AND NOT has_table_privilege(current_user,'auditar_sst.private_media_pilot_v1','SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('public','auditar_sst.private_media_pilot_v1','SELECT,INSERT,UPDATE,DELETE')
    AND CASE WHEN to_regclass('auditar_sst.r2_primary_companies_v1') IS NULL OR to_regclass('auditar_sst.r2_primary_settings_v1') IS NULL THEN false
     ELSE NOT has_table_privilege(current_user,'auditar_sst.r2_primary_companies_v1','SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public','auditar_sst.r2_primary_companies_v1','SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege(current_user,'auditar_sst.r2_primary_settings_v1','SELECT,INSERT,UPDATE,DELETE')
      AND NOT has_table_privilege('public','auditar_sst.r2_primary_settings_v1','SELECT,INSERT,UPDATE,DELETE') END AS primary_media_companies
   `)).rows[0]);
   if(grant?.primary_media_companies!==true)return 'blocked';
  }
  if(env.SST_R2_PRIMARY_INTERNAL_QA==='true'){
   if(APP!=='auditar-sst-qa'||env.SST_MEDIA_STAGE!=='true')return 'blocked';
   const grant=await transaction('',async q=>(await q(`
    SELECT (SELECT count(*)=2 AND bool_and(prosecdef AND has_function_privilege(current_user,oid,'EXECUTE')
     AND NOT has_function_privilege('public',oid,'EXECUTE'))
     FROM pg_proc WHERE oid IN (to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)'),
       to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)')))
    AND EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='auditar_sst.private_media_pilot_v1'::regclass AND attname='r2_size_bytes' AND NOT attisdropped)
    AND NOT has_table_privilege(current_user,'auditar_sst.private_media_pilot_v1','SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('public','auditar_sst.private_media_pilot_v1','SELECT,INSERT,UPDATE,DELETE') AS primary_media_permissions
   `)).rows[0]);
   if(grant?.primary_media_permissions!==true)return 'blocked';
  }
  if(env.SST_CLIENT_PANEL_STAGE==='true'){
   const grant=await transaction('',async q=>(await q(`
    SELECT coalesce(bool_and(has_function_privilege(current_user,signature,'EXECUTE')
     AND NOT has_function_privilege('public',signature,'EXECUTE')),false) AS panel_permissions
    FROM unnest(ARRAY[
     'auditar_sst.panel_session_v1()','auditar_sst.client_panel_catalog_v1(uuid)',
     'auditar_sst.company_followup_v1(uuid,jsonb)','auditar_sst.finding_action_v1(uuid,uuid,text,jsonb)',
     'auditar_sst.finding_correction_evidence_v1(uuid,uuid,text,jsonb)','auditar_sst.treatment_topics(uuid)',
     'auditar_sst.treatment_list(uuid,text)','auditar_sst.treatment_post(uuid,text,jsonb)',
     'auditar_sst.submit_correction(uuid,uuid,text,uuid,text)','auditar_sst.treatment_email_preferences(uuid,jsonb)'
    ]) AS signature
   `)).rows[0]);
   if(grant?.panel_permissions!==true)return 'blocked';
   const archive=await transaction('',async q=>(await q(`
    SELECT CASE WHEN to_regprocedure('auditar_sst.client_panel_visible_v1(uuid)') IS NULL THEN true
      ELSE has_function_privilege(current_user,to_regprocedure('auditar_sst.client_panel_visible_v1(uuid)'),'EXECUTE')
       AND NOT has_function_privilege('public',to_regprocedure('auditar_sst.client_panel_visible_v1(uuid)'),'EXECUTE')
       AND has_function_privilege(current_user,'auditar_sst.original_panel_archive_change_v1(uuid,boolean,text)','EXECUTE')
       AND NOT has_function_privilege('public','auditar_sst.original_panel_archive_change_v1(uuid,boolean,text)','EXECUTE')
       AND NOT has_table_privilege(current_user,'auditar_sst.original_panel_archive_v1','SELECT,INSERT,UPDATE,DELETE')
       AND NOT has_table_privilege(current_user,'auditar_sst.original_panel_archive_events_v1','SELECT,INSERT,UPDATE,DELETE')
       END AS archive_permissions
    `,[])).rows[0]);
   if(archive?.archive_permissions!==true)return 'blocked';
  }
  if(env.SST_CLIENT_MEDIA_STAGE==='true'){
   const grant=await transaction('',async q=>(await q(`
    SELECT has_function_privilege(current_user,'auditar_sst.portal_media_v1(uuid,uuid,text,text,uuid)','EXECUTE')
     AND NOT has_function_privilege('public','auditar_sst.portal_media_v1(uuid,uuid,text,text,uuid)','EXECUTE')
     AND position('client_actor boolean' IN pg_get_functiondef('auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer)'::regprocedure))>0 AS client_media_permissions
   `)).rows[0]);
   if(grant?.client_media_permissions!==true)return 'blocked';
  }
  if(env.SST_ADMIN_PANEL_STAGE==='true'){
   const grant=await transaction('',async q=>(await q(`
    SELECT coalesce(bool_and(has_function_privilege(current_user,signature,'EXECUTE')
     AND NOT has_function_privilege('public',signature,'EXECUTE')),false)
     AND case when to_regprocedure('auditar_sst.original_client_permissions_edit_v1(uuid,jsonb)') IS NULL THEN true
     ELSE has_function_privilege(current_user,to_regprocedure('auditar_sst.original_client_permissions_edit_v1(uuid,jsonb)'),'EXECUTE')
      AND NOT has_function_privilege('public',to_regprocedure('auditar_sst.original_client_permissions_edit_v1(uuid,jsonb)'),'EXECUTE') END AS admin_permissions
    FROM unnest(ARRAY[
     'auditar_sst.admin_overview()','auditar_sst.admin_users(integer,integer)',
     'auditar_sst.business_catalog()','auditar_sst.legacy_client_users()',
     'auditar_sst.original_admin_pending_v1()','auditar_sst.original_panel_archived_v1()',
     'auditar_sst.review_correction(uuid,uuid,text,text,uuid,text)',
     'auditar_sst.legacy_portal_admin_stats()','auditar_sst.legacy_portal_catalog(uuid,boolean)',
     'auditar_sst.original_company_directory_v1(integer,integer)',
     'auditar_sst.original_company_create_v3(text,text,text,text,text)',
     'auditar_sst.original_company_edit_v1(uuid,text,text,text,text)',
     'auditar_sst.original_technician_detail_v1(uuid)','auditar_sst.original_technician_edit_v1(uuid,text,uuid[],boolean)'
    ]) AS signature
   `)).rows[0]);
   if(grant?.admin_permissions!==true)return 'blocked';
  }
  // The real SQL function raises insufficient_privilege for an anonymous
  // session. Test in a separate transaction so that expected rollback does
  // not mask the schema probe or leave an aborted connection.
  try{
   const profile=await transaction('',async q=>(await q('SELECT auditar_sst.device_session() AS result')).rows[0]?.result);
   return profile?.ok===false?'ready':'blocked';
  }catch(e){return e?.code==='42501'?'ready':'blocked';}
 }catch{return 'blocked';}
 finally{if(pool)try{await pool.end();}catch{}}
}
export function makeProductionServer({probe,stage=null,storageProbe=null,allowMedia=false,allowClientPanel=false,allowClientMedia=false,portalPage=null,allowAdmin=false,firstAccessPage=null,technicianWeb=null,allowPublication=false,allowWebCompanyEnrollment=false,allowPublicationMedia=false,originalPanel=null,allowTechnicalDocuments=false,cipaMemberWeb=false,cipaFirstAccessPage=null}){
 if(typeof probe!=='function'||stage!==null&&typeof stage!=='function')throw Error('production_probe_required');
 if(cipaMemberWeb!==false&&(cipaMemberWeb!==true||typeof technicianWeb!=='function'))throw Error('cipa_member_web_invalid');
 if(originalPanel!==null&&(typeof originalPanel?.page!=='function'||typeof originalPanel?.api!=='function'))throw Error('original_panel_invalid');
 // With the full original panel, the earlier integration preview stays reachable for comparison.
 const portalPaths=originalPanel?['/cliente-integracao','/cliente-integracao/']:['/cliente','/cliente/'];
 let pending, cached, expires=0;
 let storagePending,storageCached,storageExpires=0;
 const storageState=async()=>{
  if(Date.now()<storageExpires)return storageCached;
  if(!storagePending)storagePending=Promise.resolve().then(storageProbe).then(s=>['ready','blocked','not_configured'].includes(s)?s:'blocked',()=>'blocked')
   .then(s=>{storageCached=s;storageExpires=Date.now()+30000;storagePending=null;return s;});
  return storagePending;
 };
 const state=async()=>{
  if(Date.now()<expires)return cached;
  if(!pending)pending=Promise.resolve().then(probe).then(s=>['ready','blocked','not_configured'].includes(s)?s:'blocked',()=> 'blocked')
   .then(s=>{cached=s;expires=Date.now()+30000;pending=null;return s;});
  return pending;
 };
 const server=http.createServer({maxHeaderSize:8192,requestTimeout:10000,headersTimeout:5000},async(req,res)=>{
  res.setHeader('Content-Type','application/json; charset=utf-8');
  res.setHeader('Cache-Control','no-store');
  res.setHeader('X-Content-Type-Options','nosniff');
  res.setHeader('Referrer-Policy','no-referrer');
  const end=(status,body)=>{res.statusCode=status;res.end(JSON.stringify(body));};
  if(stage&&typeof req.url==='string'&&req.url.startsWith('/api/v1/')){
   if(await state()!=='ready')return end(503,{ok:false,error:'central_unavailable'});
   if((allowMedia&&isOriginalMediaPath(req.url.split('?')[0])||allowClientMedia&&(allowAdmin&&adminEvidenceBinary(req.url.split('?')[0])||clientMediaIsBinary(req.url.split('?')[0])||req.method==='POST'&&clientMediaIsPath(req.url.split('?')[0]))||allowTechnicalDocuments&&technicalDocumentsMediaPath(req.url.split('?')[0]))&&(!storageProbe||await storageState()!=='ready'))return end(503,{ok:false,error:'media_unavailable'});
   return stage(req,res);
  }
  if(originalPanel&&typeof req.url==='string'&&req.url.split('?')[0]==='/api/legacy'){
   if(await state()!=='ready')return end(503,{ok:false,message:'Central indisponível.'});
   return originalPanel.api(req,res);
  }
  // Browser navigation may add a query or a trailing slash. Match only
  // these public HTML routes; keep every API and authentication route exact.
  if(['GET','HEAD'].includes(req.method)&&typeof req.url==='string'){
   const path=req.url.split('?')[0];
   if(firstAccessPage&&['/primeiro-acesso','/primeiro-acesso/'].includes(path))return firstAccessPage(req,res);
   // QA only: Minha CIPA is the same verified web app, opened at its own address.
   if(cipaFirstAccessPage&&['/minha-cipa/primeiro-acesso','/minha-cipa/primeiro-acesso/'].includes(path))return cipaFirstAccessPage(req,res);
   if(cipaMemberWeb&&['/minha-cipa','/minha-cipa/'].includes(path)&&technicianWeb(req,res,'/'))return;
   if(originalPanel&&await originalPanel.page(req,res,path))return;
   if(portalPage&&portalPaths.includes(path))return portalPage(req,res);
   if(technicianWeb&&technicianWeb(req,res,path))return;
   if(portalPage&&path==='/'){
    res.statusCode=302;res.setHeader('Location','/cliente');return res.end();
   }
  }
  if(req.method!=='GET')return end(405,{ok:false,error:'method_not_allowed'});
  const base={service:APP,environment:ENVIRONMENT,apiEnabled:stage!==null,...(stage?{stage:'identity_sync'+(allowMedia?'_media':'')+(allowClientPanel?'_client_panel':'')+(allowClientMedia?'_files':'')+(portalPage?'_web_preview':'')+(allowAdmin?'_admin_access':'')+(firstAccessPage?'_first_access':'')+(allowPublication?'_publication':'')+(allowPublicationMedia?'_publication_media':'')+(allowWebCompanyEnrollment?'_web_enrollment':'')}:{})};
  if(req.url==='/api/live')return end(200,{ok:true,...base});
  if(req.url!=='/api/health')return end(404,{ok:false,error:'not_found'});
  const database=await state();
  // Ready here means ONLY the restricted database connection, not operational acceptance.
  return end(database==='ready'?200:503,{ok:database==='ready',...base,database,...(storageProbe?{r2:await storageState()}:{}),...(portalPage?{portalPreview:true}:{}),...(technicianWeb?{technicianWebPreview:true}:{}),operational:false});
 });
 server.maxConnections=32;
 return server;
}
// Primary R2 needs the media stages that read R2-only rows; the two switches never run together.
export function r2PrimaryStageError(env,app=APP){
 const media=env.SST_MEDIA_STAGE==='true'&&env.SST_TECH_PUBLICATION_MEDIA_STAGE==='true'&&env.SST_CLIENT_MEDIA_STAGE==='true';
 if(env.SST_R2_PRIMARY_INTERNAL_QA==='true'&&env.SST_R2_PRIMARY_COMPANIES==='true')return 'primary_media_stage_ambiguous';
 if(env.SST_R2_PRIMARY_INTERNAL_QA==='true'&&(app!=='auditar-sst-qa'||!media))return 'primary_media_stage_not_ready';
 if(env.SST_R2_PRIMARY_COMPANIES==='true'&&!media)return 'primary_media_stage_not_ready';
 return null;
}
async function main(){
 const env=process.env;
 const {port}=productionConfig(env);
 const pg=await import('pg');
 let stage=null,candidate=null,storage=null,storageProbe=null;
 const allowMedia=env.SST_MEDIA_STAGE==='true';
 const stageError=r2PrimaryStageError(env);
 if(stageError)throw Error(stageError);
 const allowClientPanel=env.SST_CLIENT_PANEL_STAGE==='true';
 const allowClientMedia=env.SST_CLIENT_MEDIA_STAGE==='true';
 const allowPortal=env.SST_CLIENT_PORTAL_PREVIEW==='true';
 const allowAdmin=env.SST_ADMIN_PANEL_STAGE==='true';
 const allowFirstAccess=env.SST_FIRST_ACCESS_STAGE==='true';
 const allowTechnicianWeb=env.SST_TECH_WEB_PREVIEW==='true';
 const allowPublication=env.SST_TECH_PUBLICATION_STAGE==='true';
 const allowPublicationMedia=env.SST_TECH_PUBLICATION_MEDIA_STAGE==='true';
 const allowWebCompanyEnrollment=env.SST_TECH_WEB_ENROLL_STAGE==='true';
 // QA only: the technician's own documents (the identity candidate validates the configuration).
 const allowTechnicalDocuments=env.SST_TECH_DOCUMENTS_QA==='true';
 if(allowTechnicalDocuments&&(APP!=='auditar-sst-qa'||!allowMedia||env.SST_IDENTITY_SYNC_STAGE!=='true'))throw Error('technical_documents_not_configured');
 // QA only: the technician app's old actions (agenda first), one closed SQL function each.
 const allowTechnicianLegacy=env.SST_TECH_LEGACY_QA==='true';
 if(allowTechnicianLegacy&&(APP!=='auditar-sst-qa'||env.SST_IDENTITY_SYNC_STAGE!=='true'))throw Error('technician_legacy_not_configured');
 // QA only: the app's AI analyses (the identity candidate validates the whole configuration).
 const allowOriginalAi=env.SST_ORIGINAL_AI_QA==='true';
 if(allowOriginalAi&&(APP!=='auditar-sst-qa'||env.SST_IDENTITY_SYNC_STAGE!=='true'))throw Error('original_ai_not_configured');
 if(allowWebCompanyEnrollment&&(!allowTechnicianWeb||!allowAdmin||env.SST_IDENTITY_SYNC_STAGE!=='true'))throw Error('web_enrollment_stage_not_ready');
 if(allowPublicationMedia&&(!allowPublication||!allowClientMedia||!allowMedia))throw Error('publication_media_stage_not_ready');
 if(allowPublication&&(env.SST_IDENTITY_SYNC_STAGE!=='true'||!allowClientPanel))throw Error('publication_stage_not_ready');
 if(allowTechnicianWeb&&(env.SST_IDENTITY_SYNC_STAGE!=='true'||!allowAdmin))throw Error('technician_web_stage_not_ready');
 const technicianWeb=allowTechnicianWeb?loadOriginalTechnicianWeb(env.SST_WEB_CANDIDATE_COMMIT):null;
 if(allowFirstAccess&&!allowAdmin)throw Error('first_access_stage_not_ready');
 if(allowAdmin&&!allowPortal)throw Error('admin_stage_not_ready');
 if(allowPortal&&!allowClientMedia)throw Error('portal_preview_not_ready');
 const qaFirstAccess=allowFirstAccess&&APP==='auditar-sst-qa'&&env.SST_FIRST_ACCESS_QA_BINDINGS!==undefined;
 // QA client invitations; the identity candidate validates the whole configuration.
 const inviteFirstAccess=allowFirstAccess&&APP==='auditar-sst-qa'&&env.SST_CLIENT_INVITE_QA==='true';
 // QA only: Minha CIPA members at /minha-cipa (the identity candidate validates the configuration).
 const allowCipaMember=env.SST_CIPA_MEMBER_QA==='true';
 if(allowCipaMember&&(APP!=='auditar-sst-qa'||env.SST_CIPA_STAFF_QA!=='true'||env.SST_IDENTITY_SYNC_STAGE!=='true'))throw Error('cipa_member_not_configured');
 const cipaMemberInvites=inviteFirstAccess&&env.SST_CIPA_MEMBER_INVITE_QA==='true';
 const allowFullPanel=fullPanelEnabled(env,APP);
 if(allowFullPanel&&(env.SST_IDENTITY_SYNC_STAGE!=='true'||!allowPortal))throw Error('full_panel_stage_not_ready');
 const portalPage=allowPortal?loadOriginalPortalPage(allowAdmin,allowFirstAccess,qaFirstAccess):null;
 if(allowClientMedia&&(!allowClientPanel||!allowMedia))throw Error('client_media_stage_not_ready');
 if(allowClientPanel&&env.SST_IDENTITY_SYNC_STAGE!=='true')throw Error('client_panel_stage_not_ready');
 if(env.SST_R2_PROD_PROBE==='true'||allowMedia){
  try{storage=createProductionR2({env});storageProbe=()=>storage.probe();}
  catch{storageProbe=async()=> 'not_configured';}
 }
 if(allowMedia&&(!storage||env.SST_IDENTITY_SYNC_STAGE!=='true'))throw Error('media_stage_not_ready');
 const clientIps=new WeakMap();
 if(env.SST_IDENTITY_SYNC_STAGE==='true'){
  candidate=createProductionIdentityCandidate({env,Pool:pg.default.Pool,jose:await import('jose'),
   trustedClientIp:request=>clientIps.get(request),allowSync:true,mediaBinding:allowMedia?storage.binding:null});
  // QA only: CIPA management by the technician (configuration validated by the identity candidate).
  const allowCipaStaff=env.SST_CIPA_STAFF_QA==='true';
  stage=createStageHttpHandler(candidate.handle,clientIps,{allowMedia,allowClientPanel,allowClientMedia,allowAdmin,allowFirstAccess,allowPublication,allowPublicationMedia,allowCipaStaff,allowTechnicalDocuments,allowCipaMember,allowTechnicianLegacy,allowOriginalAi});
 }
 let originalPanel=null;
 if(allowFullPanel){
  if(typeof candidate?.fullPanelApi!=='function')throw Error('full_panel_stage_not_ready');
  // Generated at image build time from the hash-verified reference assets.
  const {originalUiSource}=await import('../central_neon/generated-original-ui-assets.mjs');
  originalPanel={page:await createFullPanelPage({source:originalUiSource,firstAccess:allowFirstAccess,firstAccessLabel:inviteFirstAccess?'Primeiro acesso do cliente':'Primeiro acesso de homologação'}),api:createLegacyHttp(candidate.fullPanelApi,{origin:ORIGIN,clientIps})};
 }
 const server=makeProductionServer({probe:()=>productionDatabaseState(env,pg.default.Pool),stage,storageProbe,allowMedia,allowClientPanel,allowClientMedia,portalPage,allowAdmin,firstAccessPage:allowFirstAccess?loadFirstAccessPage(qaFirstAccess,inviteFirstAccess):null,technicianWeb,allowPublication,allowWebCompanyEnrollment,allowPublicationMedia,originalPanel,allowTechnicalDocuments,
  // The /minha-cipa address needs the packaged web app; the member API does not.
  cipaMemberWeb:allowCipaMember&&technicianWeb!==null,cipaFirstAccessPage:cipaMemberInvites?loadFirstAccessPage(false,true,'cipa'):null});
 server.listen(port,'0.0.0.0',()=>console.log(stage?'Auditar SST: etapa restrita de identidade e sincronização.':'Auditar SST: servidor definitivo em preparação.'));
 for(const signal of ['SIGTERM','SIGINT'])process.once(signal,()=>server.close(async()=>{await candidate?.close();process.exit(0);}));

}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href)
 main().catch(()=>{console.error('Auditar SST: ambiente de produção inválido.');process.exitCode=1;});

