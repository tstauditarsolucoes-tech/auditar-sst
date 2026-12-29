CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.as_(subject text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',subject,false) $$;
CREATE FUNCTION pg_temp.is(r jsonb, expected text, label text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE got text:=CASE WHEN r->'ok'='true'::jsonb THEN 'OK' ELSE coalesce(r->>'code','?') END;
BEGIN
 IF got IS DISTINCT FROM expected THEN RAISE EXCEPTION 'check failed: % (expected %, got %)',label,expected,r; END IF;
 IF expected<>'OK' AND (r->'ok' IS DISTINCT FROM 'false'::jsonb OR char_length(coalesce(r->>'message',''))<8) THEN
  RAISE EXCEPTION 'check failed: % needs ok false and message (%)',label,r; END IF;
 RETURN r;
END $$;
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set ADM2 'aaaaaaaa-0000-4000-8000-0000000000a2'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set T2 'dddddddd-0000-4000-8000-0000000000d2'
\set T3 'dddddddd-0000-4000-8000-0000000000d3'
\set C1 'cccccccc-0000-4000-8000-0000000000c1'
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api',:'signature','EXECUTE'),'api executes');
SELECT pg_temp.ok(NOT has_function_privilege('public',:'signature','EXECUTE'),'public cannot execute');
SELECT pg_temp.ok((SELECT prosecdef AND proconfig::text LIKE '%search_path=pg_catalog, auditar_sst%' FROM pg_proc WHERE oid=:'signature'::regprocedure),'security definer fixed search path');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api',:'table','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 AND NOT has_table_privilege('public',:'table','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'),'private table');
SELECT pg_temp.ok((SELECT relrowsecurity FROM pg_class WHERE oid=:'table'::regclass),'RLS');
