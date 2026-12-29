\set signature 'auditar_sst.technician_company_groups_v1(jsonb)'
\set table 'auditar_sst.technician_company_groups_v1'
\ir common.sql
CREATE FUNCTION pg_temp.gs(p jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.technician_company_groups_v1(p) $$;
CREATE FUNCTION pg_temp.change(id text,v numeric) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('companyId',id,'group','  Grupo   QA  ','type','Obra','alias',' Unidade X ','baseVersion',v,'favorite',true) $$;
CREATE FUNCTION pg_temp.batch(VARIADIC items jsonb[]) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('changes',to_jsonb(items)) $$;
SELECT pg_temp.as_('');
SELECT pg_temp.is(pg_temp.gs('{}'),'AUTH_REQUIRED','anonymous');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.is(pg_temp.gs('{}'),'AUTH_REQUIRED','client');
SELECT pg_temp.as_(:'T3');
SELECT pg_temp.is(pg_temp.gs('{}'),'AUTH_REQUIRED','inactive');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.ok(pg_temp.is(pg_temp.gs('{}'),'OK','empty read')@>'{"items":[]}','empty items');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-b',0))),'FORBIDDEN','other company');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-c',0))),'FORBIDDEN','inactive company');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-d',0))),'FORBIDDEN','no membership');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('11111111-1111-4111-8111-111111111111',0))),'FORBIDDEN','internal uuid');
SELECT pg_temp.is(pg_temp.gs('[]'),'INVALID_INPUT','invalid payload');
SELECT pg_temp.is(pg_temp.gs('{"changes":{}}'),'INVALID_INPUT','invalid changes');
SELECT pg_temp.is(pg_temp.gs(jsonb_build_object('changes',(SELECT jsonb_agg(pg_temp.change('qa-a',0)) FROM generate_series(1,251)))),'INVALID_INPUT','batch max');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0),pg_temp.change('qa-a',0))),'DUPLICATE_COMPANY','duplicate');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',-1))),'INVALID_INPUT','negative version');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0.5))),'INVALID_INPUT','fractional version');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0)||'{"baseVersion":"0"}')),'INVALID_INPUT','string version');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0)||'{"group":"*"}')),'INVALID_INPUT','reserved group');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0)||jsonb_build_object('alias',repeat('x',121)))),'INVALID_INPUT','alias length');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0)||'{"type":"Desconhecido"}')),'INVALID_INPUT','type');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0),pg_temp.change('qa-b',0))),'FORBIDDEN','batch denied atomically');
SELECT pg_temp.ok((SELECT count(*) FROM auditar_sst.technician_company_groups_v1)=0,'no partial writes');
SELECT pg_temp.as_(:'T1');
SET ROLE auditar_sst_api;
SELECT auditar_sst.technician_company_groups_v1('{}') AS api_read \gset
RESET ROLE;
SELECT pg_temp.ok(:'api_read'::jsonb->'ok'='true','API role can read via definer');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-b',0),pg_temp.change('qa-a',0))),'OK','atomic first save') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'items')=2 AND (:'r'::jsonb->'items'->0)='{"companyId":"qa-a","group":"Grupo QA","type":"Obra","alias":"Unidade X","version":1}'::jsonb,'normalized items, no favorite or internal fields');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',1)||'{"group":"Não gravar"}',pg_temp.change('qa-b',0))),'GROUP_CONFLICT','stale second item') AS r \gset
SELECT pg_temp.ok((:'r'::jsonb->'items'->0)@>'{"group":"Grupo QA","version":1}' AND (:'r'::jsonb->'items'->1)@>'{"version":1}','conflict no partial writes');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.ok(jsonb_array_length(pg_temp.is(pg_temp.gs('{}'),'OK','read limited')->'items')=1,'scope of read');
SELECT pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',0))),'GROUP_CONFLICT','conflict limited') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'items')=1 AND (:'r'::jsonb->'items'->0)@>'{"companyId":"qa-a","version":1}','no leaked B in conflict');
SELECT pg_temp.ok(pg_temp.is(pg_temp.gs(pg_temp.batch(pg_temp.change('qa-a',1)||'{"group":"","type":"","alias":""}')),'OK','clear organization')@>'{"items":[{"companyId":"qa-a","group":"","type":"","alias":"","version":2}]}','empty retained revision');
SELECT pg_temp.ok((SELECT revision=2 AND updated_by='00000000-0000-4000-8000-0000000000d2' FROM auditar_sst.technician_company_groups_v1 WHERE company_id='11111111-1111-4111-8111-111111111111'),'stored revision and actor');
SELECT pg_temp.as_(:'ADM2');
SELECT pg_temp.ok(jsonb_array_length(pg_temp.is(pg_temp.gs('{}'),'OK','restricted admin')->'items')=1,'restricted admin scope');
