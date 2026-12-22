-- Expected signatures differ solely by equivalent parentheses in the external_reports_v1_check constraint.
-- Run as database owner before initial enrollment only. No customer fields returned.
-- A passing structural check is not authorization to publish or enable sync.
with baseline as (
with inventory as (
 select 'table:'||relname||':'||relrowsecurity as item from pg_class where relnamespace=to_regnamespace('auditar_sst') and relkind='r'
 union all select 'column:'||table_name||':'||column_name||':'||udt_name||':'||is_nullable from information_schema.columns where table_schema='auditar_sst'
 union all select 'function:'||proname||':'||pg_get_function_identity_arguments(oid)||':'||prosecdef from pg_proc where pronamespace=to_regnamespace('auditar_sst')
 union all select 'constraint:'||conname||':'||pg_get_constraintdef(oid) from pg_constraint where connamespace=to_regnamespace('auditar_sst')
 union all select 'policy:'||tablename||':'||policyname||':'||cmd from pg_policies where schemaname='auditar_sst'
 union all select 'trigger:'||tgname||':'||pg_get_triggerdef(oid) from pg_trigger where not tgisinternal and tgrelid in (select oid from pg_class where relnamespace=to_regnamespace('auditar_sst'))
)
select md5(string_agg(item,chr(10) order by item collate "C")) as signature from inventory
), checks as (
 select coalesce(signature IN ('679912b11febc71667f6bcade7485035','a774be784405bc0f44171340077288eb'),false) as structure_matches,
 not exists(select 1 from neon_auth."user") as no_accounts,
 not exists(select 1 from pg_class c where relnamespace=to_regnamespace('auditar_sst')
 and relkind in ('r','p') and exists(
 select 1 from unnest(xpath('/table/row',query_to_xml(format('select 1 as present from auditar_sst.%I limit 1',c.relname),false,false,'')))
 )) as no_application_rows,
 exists(select 1 from pg_roles where rolname='auditar_sst_api' and not rolcanlogin and not rolsuper and not rolbypassrls) as restricted_api,
 exists(select 1 from pg_roles l join pg_roles a on a.rolname='auditar_sst_api' where l.rolname='auditar_sst_native_login' and l.rolcanlogin and not l.rolsuper and not l.rolbypassrls and pg_has_role(l.oid,a.oid,'MEMBER')) as restricted_login
 from baseline
)
select *,structure_matches and no_accounts and no_application_rows and restricted_api and restricted_login as initial_checks_pass from checks;
