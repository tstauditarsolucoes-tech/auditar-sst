-- Validate actual migration function against disposable synthetic PostgreSQL.
BEGIN;
DO $f$
BEGIN
 IF NOT has_function_privilege('auditar_sst_api','auditar_sst.original_company_create_web_v1(text,text,text,text,text)','EXECUTE')
 OR has_function_privilege('public','auditar_sst.original_company_create_web_v1(text,text,text,text,text)','EXECUTE')
 OR has_table_privilege('auditar_sst_api','auditar_sst.web_sync_company_gate_v1','SELECT,INSERT,UPDATE,DELETE')
 THEN RAISE EXCEPTION 'invalid permissions'; END IF;
END $f$;
SET LOCAL ROLE auditar_sst_api;
SELECT set_config('qa.actor','technician',true);
DO $f$
BEGIN
 BEGIN
  PERFORM auditar_sst.original_company_create_web_v1('not-admin','Unauthorized',null,null,null);
  RAISE EXCEPTION 'technician could enroll company';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $f$;
SELECT set_config('qa.actor','admin',true);
DO $f$
DECLARE first jsonb; retry jsonb; old jsonb;
BEGIN
 first:=auditar_sst.original_company_create_web_v1('web-new','QA only',null,null,null);
 retry:=auditar_sst.original_company_create_web_v1('web-new','QA only',null,null,null);
 IF first->>'created'<>'true' OR retry->>'created'<>'false'
 OR first->'company'->>'id' IS DISTINCT FROM retry->'company'->>'id'
 THEN RAISE EXCEPTION 'registration/retry contract mismatch'; END IF;
 old:=auditar_sst.original_company_create_v3('old-native','QA old only',null,null,null);
 IF old->>'created'<>'true' THEN RAISE EXCEPTION 'original contract changed'; END IF;
 BEGIN
  PERFORM auditar_sst.original_company_create_web_v1('old-native','QA old only',null,null,null);
  RAISE EXCEPTION 'existing legacy company silently enabled';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $f$;
RESET ROLE;
DO $f$
BEGIN
 IF (SELECT count(*) FROM auditar_sst.companies)<>2 OR
 (SELECT count(*) FROM auditar_sst.web_sync_company_gate_v1 WHERE enabled)<>1 OR
 NOT EXISTS(SELECT 1 FROM auditar_sst.web_sync_company_gate_v1 g JOIN auditar_sst.companies c ON c.id=g.company_id WHERE c.legacy_id='web-new' AND g.enabled)
 THEN RAISE EXCEPTION 'unexpected company/gate writes'; END IF;
END $f$;
-- Explicitly disable the synthetic enrollment; a retry must not reenable it.
UPDATE auditar_sst.web_sync_company_gate_v1 SET enabled=false;
SET LOCAL ROLE auditar_sst_api;
SELECT set_config('qa.actor','admin',true);
DO $f$
BEGIN
 BEGIN
  PERFORM auditar_sst.original_company_create_web_v1('web-new','QA only',null,null,null);
  RAISE EXCEPTION 'disabled company silently reenabled';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $f$;
RESET ROLE;
DO $f$
BEGIN
 IF EXISTS(SELECT 1 FROM auditar_sst.web_sync_company_gate_v1 WHERE enabled) THEN
  RAISE EXCEPTION 'disabled gate modified';
 END IF;
END $f$;
ROLLBACK;
SELECT 'WEB_COMPANY_ENROLLMENT_SQL_FIXTURE_OK' AS result;
