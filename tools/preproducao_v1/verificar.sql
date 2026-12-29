-- Auditar SST: fingerprint da QA em b4eb68fb, 29/12/2026; atualizado pelo Claude com
-- 20261229-cipa-member-review-fixes.sql (aplicada no QA em 29/12).
-- SOMENTE METADADOS. Nada de tabelas de negócio, funções da aplicação ou dados de pessoas.
-- Executar via psql -X -v ON_ERROR_STOP=1 -f tools/preproducao_v1/verificar.sql
-- depois de verificar o alvo fora do SQL. Produção exige autorização e manifesto promovido.
-- MD5 = md5(pg_proc.prosrc), não pg_get_functiondef. Proprietário esperado: neondb_owner.
-- Baseline QA NÃO é autorização de replay em produção (R2 primário contém fixture fixa).
-- Ausência é FALTA, divergência é DIFERENTE; qualquer um dos dois bloqueia o aceite.
BEGIN READ ONLY;
SET LOCAL search_path = pg_catalog;
WITH
expected_functions(signature, expected_md5, expected_definer, expected_api, expected_config, source_file) AS (
  VALUES
    ('auditar_sst.cipa_mandates_v1(uuid, text, uuid, jsonb)', 'ff412b8b2b511238d5b436cb36fa1ed5', true, true, 'search_path=pg_catalog, auditar_sst', 'BASE_QA_22_12'),
    ('auditar_sst.cipa_member_invite_v1(text, uuid, jsonb)', '3b49205044d16d790186ed864a5a8375', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-cipa-member-review-fixes.sql'),
    ('auditar_sst.cipa_member_scope()', '3bec0099f7decd091344bc216705a01d', true, false, 'search_path=pg_catalog, auditar_sst', '20261229-cipa-member-review-fixes.sql'),
    ('auditar_sst.cipa_staff_overview_v1(uuid)', '7307d7048c468e5d9009dc82fa4bc5b9', true, true, 'search_path=pg_catalog, auditar_sst', 'BASE_QA_22_12'),
    ('auditar_sst.internal_media_object_v1(uuid, text, text, uuid, text, text, integer)', '3bef09b132f2663f11e27d089a4a7f6b', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.original_admin_published_media_v1(uuid, uuid, text, text, uuid)', '9606136bad3ea58fb3f4978ef3089afe', true, true, 'search_path=pg_catalog, auditar_sst', '20261228-original-admin-published-media.sql'),
    ('auditar_sst.original_client_invite_v1(text, uuid, jsonb)', 'b769c9bedc3b59e3cc1a51a945f2665b', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-client-invite-conflicts.sql'),
    ('auditar_sst.original_client_pdfs_v1(uuid, uuid, uuid)', '54366a277a9a53855b75b1fc3c15fe46', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.original_director_v1(text, jsonb)', '7bd8e8fa9c5336bfc24c49381a9bf4db', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-original-director-access.sql'),
    ('auditar_sst.original_group_manual_v1(text, jsonb)', '1deda11e4ec86a921b8f027ec1af8521', true, true, 'search_path=pg_catalog, auditar_sst', '20261228-original-group-manual.sql'),
    ('auditar_sst.original_management_record_v1(text, uuid, jsonb)', '13e86ee3ec3a3786928f6cb2d0d507a9', true, true, 'search_path=pg_catalog, auditar_sst', '20261228-original-panel-management-archive.sql'),
    ('auditar_sst.original_panel_config_v1(text, uuid, jsonb, uuid)', 'e599b08cc935861a912d222995655b2d', true, true, 'search_path=pg_catalog, auditar_sst', '20261225-original-panel-config.sql'),
    ('auditar_sst.original_panel_config_valid_v1(jsonb)', '24c8ba2287eca388ed9f429a7240942b', false, false, 'search_path=pg_catalog', '20261225-original-panel-config.sql'),
    ('auditar_sst.original_panel_session_v1(text, text, integer)', '426c12c9064d8650b4eee35cb3f5e232', true, true, 'search_path=pg_catalog, auditar_sst', '20261228-original-panel-session-sliding.sql'),
    ('auditar_sst.original_publication_media_v1(uuid, uuid, text, text, uuid, text, text)', '04b9a52c7a8268d3293a462b0d4f05de', true, true, 'search_path=pg_catalog, auditar_sst', '20261228-publication-pdf-replacement.sql'),
    ('auditar_sst.original_publication_projection_v1(uuid, text, bigint)', '565490a67153037886fa3fcfe6c5a924', true, true, 'search_path=pg_catalog, auditar_sst', '20261223-publication-source-projection.sql'),
    ('auditar_sst.original_publication_time_v1(text)', 'dd2b29b852752249d69c7979678d1ed9', false, false, 'search_path=pg_catalog, auditar_sst', '20261223-publication-source-projection.sql'),
    ('auditar_sst.portal_media_v1(uuid, uuid, text, text, uuid)', 'dc08024d9d09595d54df46cef51d7589', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.private_media_get_v1(uuid, text, text, uuid)', '0936e72de4d84088d1d7e3b30036da51', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.private_media_put_v1(uuid, text, text, uuid, text, text, bytea)', 'e54227b5b6bc834a2fbf1f695fe1750b', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.publish_synced_inspection(uuid, text, bigint, jsonb, jsonb, uuid, text)', 'dd0be9683255a5dd1afd6d0798c0f166', true, true, 'search_path=pg_catalog, auditar_sst', '20261223-publication-source-projection.sql'),
    ('auditar_sst.r2_primary_internal_restore_v1(uuid, text, text, uuid, bytea)', '583534c3d945aa483e999692c546889f', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.r2_primary_enabled_v1(uuid)', 'd125512ea4c15bd115937549bd981e92', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.r2_primary_internal_v1(uuid, text, text, uuid, text, text, integer, text)', 'ea7811b8e156888f7a1f8d0b609e666c', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.r2_shadow_receipt_v1(uuid, text, text, uuid, uuid, text, text, text, integer)', '91ddcda7fa19e43c5ba673a0571a6424', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.ronda_photo_put_v1(uuid, text, uuid, text, text, bytea)', '0f893b19ae78dc6b54ceca49ea23a904', true, true, 'search_path=pg_catalog, auditar_sst', '20261229-r2-primary-companies.sql'),
    ('auditar_sst.technical_document_v1(text, uuid, jsonb)', 'ed39bbc81f31b6c4fbbe8a4201d398ec', true, true, 'search_path=pg_catalog, auditar_sst', '20261228-technical-documents.sql'),
    ('auditar_sst.treatment_inbox_v1(uuid)', 'c203f3e2630d23d673f686f7f334f2aa', true, true, 'search_path=pg_catalog, auditar_sst', '20261228-original-panel-management.sql')
),
expected_tables(qualified_name, expected_kind, expected_rls, expected_force_rls) AS (
  VALUES
    ('auditar_sst.cipa_mandates_v1', 'r', true, false),
    ('auditar_sst.cipa_member_invites_v1', 'r', true, false),
    ('auditar_sst.cipa_member_links', 'r', true, false),
    ('auditar_sst.cipa_member_profiles_v1', 'r', true, false),
    ('auditar_sst.original_client_invites_v1', 'r', false, false),
    ('auditar_sst.original_director_access_v1', 'r', true, false),
    ('auditar_sst.original_director_sessions_v1', 'r', true, false),
    ('auditar_sst.original_group_manual_media_v1', 'r', false, false),
    ('auditar_sst.original_group_manual_records_v1', 'r', false, false),
    ('auditar_sst.original_management_records_v1', 'r', false, false),
    ('auditar_sst.original_panel_config_v1', 'r', false, false),
    ('auditar_sst.private_media_pilot_v1', 'r', true, false),
    ('auditar_sst.r2_primary_companies_v1', 'r', true, false),
    ('auditar_sst.r2_primary_settings_v1', 'r', true, false),
    ('auditar_sst.technical_document_media_v1', 'r', true, false),
    ('auditar_sst.technical_documents_v1', 'r', true, false)
),
expected_columns(qualified_name, column_name, expected_type, expected_notnull) AS (
  VALUES
    ('auditar_sst.original_management_records_v1', 'archived_at', 'timestamp with time zone', false),
    ('auditar_sst.original_management_records_v1', 'archived_by', 'uuid', false),
    ('auditar_sst.private_media_pilot_v1', 'r2_size_bytes', 'integer', false),
    ('auditar_sst.private_media_pilot_v1', 'data', 'bytea', false)
),
roles AS (
  SELECT to_regrole('neondb_owner')::oid AS owner_oid,
         to_regrole('auditar_sst_api')::oid AS api_oid,
         to_regrole('auditar_sst_native_login')::oid AS login_oid
),
function_meta AS (
  SELECT e.*, p.oid, md5(p.prosrc) AS actual_md5, p.prosecdef AS actual_definer,
         pg_get_userbyid(p.proowner) AS actual_owner, array_to_string(p.proconfig, ';') AS actual_config,
         has_function_privilege(r.api_oid, p.oid, 'EXECUTE') AS actual_api,
         has_function_privilege(r.login_oid, p.oid, 'EXECUTE') AS actual_login,
         ARRAY(SELECT DISTINCT CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(x.grantee)::text END
               FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
               WHERE x.privilege_type='EXECUTE' AND x.grantee<>p.proowner ORDER BY 1) AS actual_grants,
         EXISTS(SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) x
                WHERE x.grantee<>p.proowner AND x.is_grantable) AS delegation
  FROM expected_functions e
  CROSS JOIN roles r
  LEFT JOIN pg_proc p ON p.oid=to_regprocedure(e.signature)
),
table_meta AS (
  SELECT e.*, c.oid, c.relkind::text AS actual_kind, c.relrowsecurity AS actual_rls,
         c.relforcerowsecurity AS actual_force_rls, pg_get_userbyid(c.relowner) AS actual_owner,
         CASE WHEN c.relkind IN ('r','p','v','m','f') THEN has_table_privilege(r.api_oid,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') END AS api_table,
         CASE WHEN c.relkind IN ('r','p','v','m','f') THEN has_any_column_privilege(r.api_oid,c.oid,'SELECT,INSERT,UPDATE,REFERENCES') END AS api_column,
         CASE WHEN c.relkind IN ('r','p','v','m','f') THEN has_table_privilege(r.login_oid,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') END AS login_table,
         CASE WHEN c.relkind IN ('r','p','v','m','f') THEN has_any_column_privilege(r.login_oid,c.oid,'SELECT,INSERT,UPDATE,REFERENCES') END AS login_column,
         ARRAY(SELECT DISTINCT CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(x.grantee)::text END||':'||x.privilege_type
               FROM aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) x
               WHERE x.grantee<>c.relowner ORDER BY 1) AS actual_grants,
         (SELECT count(*) FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped AND a.attacl IS NOT NULL) AS column_acls,
         (SELECT count(*) FROM pg_policy pol WHERE pol.polrelid=c.oid) AS policy_count
  FROM expected_tables e CROSS JOIN roles r
  LEFT JOIN pg_class c ON c.oid=to_regclass(e.qualified_name)
),
column_meta AS (
  SELECT e.*,a.attnum,format_type(a.atttypid,a.atttypmod) AS actual_type,a.attnotnull AS actual_notnull
  FROM expected_columns e LEFT JOIN pg_attribute a ON a.attrelid=to_regclass(e.qualified_name)
    AND a.attname=e.column_name AND a.attnum>0 AND NOT a.attisdropped
),
expected_constraint AS (
 SELECT 'auditar_sst.private_media_pilot_v1.private_media_storage_v1'::text AS name,
        'CHECK ((((data IS NOT NULL) AND (r2_size_bytes IS NULL)) OR ((data IS NULL) AND (r2_size_bytes IS NOT NULL) AND ((r2_size_bytes >= 1) AND (r2_size_bytes <= 3145728)))))'::text AS expected_definition
),
constraint_meta AS (
 SELECT e.*,c.oid,c.convalidated,pg_get_constraintdef(c.oid) AS actual_definition
 FROM expected_constraint e LEFT JOIN pg_constraint c
 ON c.conrelid=to_regclass('auditar_sst.private_media_pilot_v1') AND c.conname='private_media_storage_v1' AND c.contype='c'
),
role_meta AS (
 SELECT r.*,api.rolcanlogin AS api_login, api.rolsuper AS api_super,api.rolbypassrls AS api_bypass,
        login.rolcanlogin AS login_login,login.rolsuper AS login_super,login.rolbypassrls AS login_bypass,
        pg_has_role(r.login_oid,r.api_oid,'MEMBER') AS login_member,
        pg_has_role(r.login_oid,r.api_oid,'USAGE') AS login_inherits,
        pg_has_role(r.api_oid,r.owner_oid,'MEMBER') AS api_owner,
        pg_has_role(r.login_oid,r.owner_oid,'MEMBER') AS login_owner,
        EXISTS(SELECT 1 FROM pg_auth_members am WHERE am.roleid=r.api_oid AND am.member=r.login_oid AND am.set_option) AS can_set_role
 FROM roles r LEFT JOIN pg_roles api ON api.oid=r.api_oid LEFT JOIN pg_roles login ON login.oid=r.login_oid
),
results AS (
 SELECT 'FUNCAO' AS tipo, signature AS objeto,
   CASE WHEN oid IS NULL THEN 'FALTA'
        WHEN actual_md5 IS DISTINCT FROM expected_md5 OR actual_definer IS DISTINCT FROM expected_definer
          OR actual_owner IS DISTINCT FROM 'neondb_owner' OR actual_config IS DISTINCT FROM expected_config
          OR actual_api IS DISTINCT FROM expected_api OR actual_login IS DISTINCT FROM false
          OR actual_grants IS DISTINCT FROM CASE WHEN expected_api THEN ARRAY['auditar_sst_api']::text[] ELSE ARRAY[]::text[] END
          OR delegation THEN 'DIFERENTE' ELSE 'OK' END AS resultado,
   jsonb_build_object('md5',expected_md5,'security_definer',expected_definer,'owner','neondb_owner','config',expected_config,
       'execute_api',expected_api,'execute_login_direto',false,'grants_nao_owner',CASE WHEN expected_api THEN ARRAY['auditar_sst_api']::text[] ELSE ARRAY[]::text[] END,'migracao',source_file) AS esperado,
   jsonb_build_object('md5',actual_md5,'security_definer',actual_definer,'owner',actual_owner,'config',actual_config,
       'execute_api',actual_api,'execute_login_direto',actual_login,'grants_nao_owner',actual_grants,'delegacao',delegation) AS atual
 FROM function_meta
 UNION ALL
 SELECT 'TABELA',qualified_name,
   CASE WHEN oid IS NULL THEN 'FALTA'
        WHEN actual_kind IS DISTINCT FROM expected_kind OR actual_rls IS DISTINCT FROM expected_rls
          OR actual_force_rls IS DISTINCT FROM expected_force_rls OR actual_owner IS DISTINCT FROM 'neondb_owner'
          OR api_table IS DISTINCT FROM false OR api_column IS DISTINCT FROM false
          OR login_table IS DISTINCT FROM false OR login_column IS DISTINCT FROM false
          OR cardinality(actual_grants)<>0 OR column_acls<>0 OR policy_count<>0 THEN 'DIFERENTE' ELSE 'OK' END,
   jsonb_build_object('kind',expected_kind,'rls',expected_rls,'force_rls',expected_force_rls,'owner','neondb_owner','grants_nao_owner',ARRAY[]::text[],'column_acls',0,'policies',0,'api_table',false,'api_column',false,'login_table',false,'login_column',false),
   jsonb_build_object('kind',actual_kind,'rls',actual_rls,'force_rls',actual_force_rls,'owner',actual_owner,'grants_nao_owner',actual_grants,'column_acls',column_acls,'policies',policy_count,'api_table',api_table,'api_column',api_column,'login_table',login_table,'login_column',login_column)
 FROM table_meta
 UNION ALL
 SELECT 'COLUNA',qualified_name||'.'||column_name,
   CASE WHEN attnum IS NULL THEN 'FALTA' WHEN actual_type IS DISTINCT FROM expected_type OR actual_notnull IS DISTINCT FROM expected_notnull THEN 'DIFERENTE' ELSE 'OK' END,
   jsonb_build_object('tipo',expected_type,'not_null',expected_notnull),jsonb_build_object('tipo',actual_type,'not_null',actual_notnull)
 FROM column_meta
 UNION ALL
 SELECT 'CONSTRAINT',name,
   CASE WHEN oid IS NULL THEN 'FALTA' WHEN actual_definition IS DISTINCT FROM expected_definition OR convalidated IS DISTINCT FROM true THEN 'DIFERENTE' ELSE 'OK' END,
   jsonb_build_object('definicao',expected_definition,'validada',true),jsonb_build_object('definicao',actual_definition,'validada',convalidated)
 FROM constraint_meta
 UNION ALL
 SELECT 'PAPEIS','auditar_sst_native_login -> auditar_sst_api',
   CASE WHEN owner_oid IS NULL OR api_oid IS NULL OR login_oid IS NULL THEN 'FALTA'
        WHEN api_login IS DISTINCT FROM false OR api_super IS DISTINCT FROM false OR api_bypass IS DISTINCT FROM false
          OR login_login IS DISTINCT FROM true OR login_super IS DISTINCT FROM false OR login_bypass IS DISTINCT FROM false
          OR login_member IS DISTINCT FROM true OR login_inherits IS DISTINCT FROM false
          OR api_owner IS DISTINCT FROM false OR login_owner IS DISTINCT FROM false OR can_set_role IS DISTINCT FROM true
          THEN 'DIFERENTE' ELSE 'OK' END,
   jsonb_build_object('api_login',false,'api_super',false,'api_bypass',false,'login_login',true,'login_super',false,'login_bypass',false,'login_member',true,'login_inherits',false,'api_owner',false,'login_owner',false,'set_role',true),
   jsonb_build_object('api_login',api_login,'api_super',api_super,'api_bypass',api_bypass,'login_login',login_login,'login_super',login_super,'login_bypass',login_bypass,'login_member',login_member,'login_inherits',login_inherits,'api_owner',api_owner,'login_owner',login_owner,'set_role',can_set_role)
 FROM role_meta
)
SELECT tipo,objeto,resultado,esperado,atual FROM results ORDER BY tipo,objeto;
ROLLBACK;
