-- Auditar SST: verificacao somente leitura, antes de ligar o painel original.
-- Executar separadamente na branch de homologacao e na branch de producao.
-- Nenhuma credencial, dado de cliente ou alteracao de estado.
-- Escopo: funcoes visiveis na fonte original recuperada parcialmente.
-- Resultado positivo nao substitui verificacao de JWT, grants, UI ou teste E2E.
WITH required_functions(name, nargs) AS (
 VALUES ('legacy_portal_catalog',2),('legacy_client_users',0),
 ('legacy_portal_admin_stats',0),('business_catalog',0),
 ('treatment_topics',1),('treatment_list',2),('treatment_email_preferences',2)
), checks AS (
 SELECT 'schema_auditar_sst' AS item, EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='auditar_sst') AS ok
 UNION ALL
 SELECT 'schema_neon_auth', EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='neon_auth')
 UNION ALL
 SELECT 'function_'||r.name||'/'||r.nargs, EXISTS(
  SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='auditar_sst' AND p.proname=r.name AND p.pronargs=r.nargs
 ) FROM required_functions r
 UNION ALL
 SELECT 'restricted_login_exists', EXISTS(SELECT 1 FROM pg_roles WHERE rolname='auditar_sst_native_login')
 UNION ALL
 SELECT 'restricted_login_enabled', EXISTS(SELECT 1 FROM pg_roles WHERE rolname='auditar_sst_native_login' AND rolcanlogin AND NOT rolsuper AND NOT rolbypassrls)
 UNION ALL
 SELECT 'api_role_no_login_no_bypass', EXISTS(SELECT 1 FROM pg_roles WHERE rolname='auditar_sst_api' AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls)
)
SELECT item, ok FROM checks ORDER BY item;
