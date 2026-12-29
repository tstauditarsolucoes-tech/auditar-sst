\set signature 'auditar_sst.technician_worksite_followup_v1(text,jsonb)'
\set table 'auditar_sst.technician_worksite_followup_v1'
\ir common.sql
CREATE FUNCTION pg_temp.ws(op text,p jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.technician_worksite_followup_v1(op,p) $$;
CREATE FUNCTION pg_temp.payload(id text,v numeric) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('companyId',id,'baseVersion',v,'record',
 '{"phase":" Estrutura ","status":"Em andamento","progress":25,"responsible":" Técnico ","nextVisit":"2026-12-31","targetDate":"","notes":" Teste ","log":[{"at":"2026-12-29T09:00:00Z","type":"Visita","note":" Diário ","ignored":true}],"ignored":true}'::jsonb) $$;
SELECT pg_temp.as_('');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-a"}'),'FORBIDDEN','anonymous');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-a"}'),'FORBIDDEN','client');
SELECT pg_temp.as_(:'T3');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-a"}'),'FORBIDDEN','inactive technician');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-b"}'),'FORBIDDEN','other company read');
SELECT pg_temp.is(pg_temp.ws('save',pg_temp.payload('qa-b',0)),'FORBIDDEN','other company write');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-c"}'),'FORBIDDEN','inactive company');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-d"}'),'FORBIDDEN','no membership');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"11111111-1111-4111-8111-111111111111"}'),'FORBIDDEN','internal uuid refused');
SELECT pg_temp.is(pg_temp.ws('delete','{}'),'INVALID_MODE','unknown mode');
SELECT pg_temp.is(pg_temp.ws('read','[]'),'INVALID_RECORD','bad payload');
SELECT pg_temp.ok(pg_temp.is(pg_temp.ws('read','{"companyId":"qa-a"}'),'OK','empty read')@>'{"companyId":"qa-a","version":0,"record":null,"updatedAt":"","updatedBy":""}','empty shape');
SELECT pg_temp.is(pg_temp.ws('save',pg_temp.payload('qa-a',-1)),'BAD_VERSION','negative version');
SELECT pg_temp.is(pg_temp.ws('save',pg_temp.payload('qa-a',0.5)),'BAD_VERSION','fractional version');
SELECT pg_temp.is(pg_temp.ws('save',pg_temp.payload('qa-a',0)||'{"baseVersion":"0"}'),'BAD_VERSION','string version');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,progress}','101')),'INVALID_RECORD','progress too high');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,progress}','2.5')),'INVALID_RECORD','fractional progress');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,phase}','"errada"')),'INVALID_RECORD','phase');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,status}','"errada"')),'INVALID_RECORD','status');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,targetDate}','"2026-02-30"')),'INVALID_RECORD','calendar date');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,log}','{}')),'INVALID_RECORD','log object');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,log}',(SELECT jsonb_agg('{"at":"2026-12-29T09:00:00Z","type":"Visita","note":"x"}'::jsonb) FROM generate_series(1,81)))),'INVALID_RECORD','log length');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,log,0,note}',to_jsonb(repeat('x',801)))),'INVALID_RECORD','note length');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,log,0,note}','" "')),'INVALID_RECORD','blank note');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,log,0,type}','"errado"')),'INVALID_RECORD','log type');
SELECT pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',0),'{record,log,0,at}','"2026-12-29T99:00:00Z"')),'INVALID_RECORD','invalid time');
SELECT pg_temp.ok((SELECT count(*) FROM auditar_sst.technician_worksite_followup_v1)=0,'invalid saves no writes');
SELECT pg_temp.as_(:'T1');
SET ROLE auditar_sst_api;
SELECT auditar_sst.technician_worksite_followup_v1('read','{"companyId":"qa-a"}') AS api_read \gset
RESET ROLE;
SELECT pg_temp.ok(:'api_read'::jsonb->'ok'='true','API role can read via definer');
SELECT pg_temp.is(pg_temp.ws('save',pg_temp.payload('qa-a',0)),'OK','first save') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb@>'{"companyId":"qa-a","version":1,"updatedBy":"tec.1@qa","record":{"schemaVersion":1,"phase":"Estrutura","progress":25,"responsible":"Técnico","notes":"Teste","log":[{"note":"Diário"}]}}','legacy state and normalization');
SELECT pg_temp.ok(NOT (:'r'::jsonb->'record' ? 'ignored') AND NOT (:'r'::jsonb->'record'->'log'->0 ? 'ignored') AND (:'r'::jsonb->>'updatedAt')~'Z$','only known fields and timestamp');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.ws('save',pg_temp.payload('qa-a',0)),'WORKSITE_CONFLICT','stale first write') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb@>'{"version":1,"updatedBy":"tec.1@qa"}','conflict current state');
SELECT pg_temp.ok(pg_temp.is(pg_temp.ws('save',jsonb_set(pg_temp.payload('qa-a',1),'{record,progress}','30')),'OK','second save')@>'{"version":2,"updatedBy":"tec2","record":{"progress":30}}','second version');
SELECT pg_temp.ok((SELECT revision=2 AND updated_by='00000000-0000-4000-8000-0000000000d2' FROM auditar_sst.technician_worksite_followup_v1),'stored revision and actor');
SELECT pg_temp.as_(:'ADM2');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-a"}'),'OK','restricted admin allowed');
SELECT pg_temp.is(pg_temp.ws('read','{"companyId":"qa-b"}'),'FORBIDDEN','restricted admin denied');
