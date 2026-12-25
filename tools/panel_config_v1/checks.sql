\set ON_ERROR_STOP on
\set A '00000000-0000-4000-8000-0000000000aa'
\set C1 '11111111-1111-4111-8111-111111111111'
\set C2 '22222222-2222-4222-8222-222222222222'
\set C3 '33333333-3333-4333-8333-333333333333'
\set CFG '{"preset":"PERSONALIZADO","audience":"diretoria","modules":{"summary":true,"cipa":false},"home":{"summary":true},"highlights":["actions"],"order":["summary","actions"]}'
DO $t$
DECLARE r jsonb; ok boolean;
BEGIN
 PERFORM set_config('test.actor','00000000-0000-4000-8000-0000000000aa',true);
 -- non-admin cannot save or read
 BEGIN PERFORM auditar_sst.original_panel_config_v1('save','11111111-1111-4111-8111-111111111111','{"audience":"gerencia","modules":{},"home":{},"highlights":[],"order":[]}'); RAISE EXCEPTION 'expected forbidden'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.global','1',true);
 r:=auditar_sst.original_panel_config_v1('read','11111111-1111-4111-8111-111111111111');
 ASSERT r->'config'='null'::jsonb, 'empty read '||r;
 r:=auditar_sst.original_panel_config_v1('save','11111111-1111-4111-8111-111111111111','{"preset":"PERSONALIZADO","audience":"diretoria","modules":{"summary":true,"cipa":false},"home":{"summary":true},"highlights":["actions"],"order":["summary","actions"]}');
 ASSERT r->>'ok'='true';
 ASSERT (auditar_sst.original_panel_config_v1('read','11111111-1111-4111-8111-111111111111')->'config'->'modules'->>'cipa')='false';
 -- invalid shapes
 FOREACH r IN ARRAY ARRAY['{"audience":"x","modules":{},"home":{},"highlights":[],"order":[]}','{"audience":"gerencia","modules":{"bogus":true},"home":{},"highlights":[],"order":[]}','{"audience":"gerencia","modules":{"summary":1},"home":{},"highlights":[],"order":[]}','{"audience":"gerencia","modules":{},"home":{},"highlights":["nope"],"order":[]}','{"audience":"gerencia","modules":{},"home":{},"highlights":[],"order":[],"extra":1}','[]']::jsonb[] LOOP
  BEGIN PERFORM auditar_sst.original_panel_config_v1('save','11111111-1111-4111-8111-111111111111',r); RAISE EXCEPTION 'expected invalid for %',r; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 END LOOP;
 -- inactive company
 BEGIN PERFORM auditar_sst.original_panel_config_v1('save','33333333-3333-4333-8333-333333333333','{"audience":"gerencia","modules":{},"home":{},"highlights":[],"order":[]}'); RAISE EXCEPTION 'expected unavailable'; EXCEPTION WHEN no_data_found THEN NULL; END;
 -- copy C1 -> C2, then copy default C2? (C2 now has config) ; copy from empty clears
 r:=auditar_sst.original_panel_config_v1('copy','11111111-1111-4111-8111-111111111111',NULL,'22222222-2222-4222-8222-222222222222');
 ASSERT (auditar_sst.original_panel_config_v1('read','22222222-2222-4222-8222-222222222222')->'config'->>'audience')='diretoria';
 DELETE FROM auditar_sst.original_panel_config_v1 WHERE company_id='11111111-1111-4111-8111-111111111111';
 r:=auditar_sst.original_panel_config_v1('copy','11111111-1111-4111-8111-111111111111',NULL,'22222222-2222-4222-8222-222222222222');
 ASSERT auditar_sst.original_panel_config_v1('read','22222222-2222-4222-8222-222222222222')->'config'='null'::jsonb;
 BEGIN PERFORM auditar_sst.original_panel_config_v1('copy','11111111-1111-4111-8111-111111111111',NULL,'11111111-1111-4111-8111-111111111111'); RAISE EXCEPTION 'expected invalid target'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 -- read_many returns only visible companies
 PERFORM auditar_sst.original_panel_config_v1('save','11111111-1111-4111-8111-111111111111','{"audience":"gerencia","modules":{},"home":{},"highlights":[],"order":[]}');
 PERFORM auditar_sst.original_panel_config_v1('save','22222222-2222-4222-8222-222222222222','{"audience":"diretoria","modules":{},"home":{},"highlights":[],"order":[]}');
 PERFORM set_config('test.global','0',true);
 PERFORM set_config('test.client_of','22222222-2222-4222-8222-222222222222',true);
 r:=auditar_sst.original_panel_config_v1('read_many',NULL,'["11111111-1111-4111-8111-111111111111","22222222-2222-4222-8222-222222222222"]');
 ASSERT r->'configs' ? '22222222-2222-4222-8222-222222222222' AND NOT (r->'configs' ? '11111111-1111-4111-8111-111111111111'), 'client sees only own: '||r;
 PERFORM set_config('test.staff','1',true);
 r:=auditar_sst.original_panel_config_v1('read_many',NULL,'["11111111-1111-4111-8111-111111111111","22222222-2222-4222-8222-222222222222"]');
 ASSERT (SELECT count(*) FROM jsonb_object_keys(r->'configs'))=2;
 BEGIN PERFORM auditar_sst.original_panel_config_v1('read_many',NULL,'["x"]'); RAISE EXCEPTION 'expected invalid ids'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM set_config('test.actor','',true);
 BEGIN PERFORM auditar_sst.original_panel_config_v1('read_many',NULL,'[]'); RAISE EXCEPTION 'expected forbidden'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE NOTICE 'PANEL_CONFIG_CHECKS_OK';
END $t$;
SELECT has_function_privilege('auditar_sst_api','auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)','EXECUTE') AS api_exec,
 has_function_privilege('public','auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid)','EXECUTE') AS public_exec,
 has_table_privilege('auditar_sst_api','auditar_sst.original_panel_config_v1','SELECT') AS api_table;
