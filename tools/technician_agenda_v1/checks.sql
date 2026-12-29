-- Behaviour checks for 20261229-technician-agenda.sql (local Postgres 16).
-- Contract: feature_sources/OperationalAgendaV1.gs (list, create, status),
-- plus 'technicians' for the ADM screen. Ids in and out are the app's legacy ids.
CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.as_(subject text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',subject,false) $$;
CREATE FUNCTION pg_temp.ag(op text, p jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.technician_agenda_v1(op,p) $$;
-- Every refusal is a JSON answer with a code and a Portuguese message (the
-- screen shows the message); every success has ok true.
CREATE FUNCTION pg_temp.is(r jsonb, expected text, label text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE got text:=CASE WHEN r->'ok'='true'::jsonb THEN 'OK' ELSE coalesce(r->>'code','?') END;
BEGIN
 IF got IS DISTINCT FROM expected THEN RAISE EXCEPTION 'check failed: % (expected %, got %)',label,expected,r; END IF;
 IF expected<>'OK' AND (r->'ok'<>'false'::jsonb OR char_length(coalesce(r->>'message',''))<8) THEN
  RAISE EXCEPTION 'check failed: % needs ok false and a message (%)',label,r; END IF;
 RETURN r;
END $$;
CREATE FUNCTION pg_temp.task(company text, tech text, title text, at text, due text, rid text) RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('companyId',company,'technicianId',tech,'title',title,'description','Levar o checklist',
  'scheduledAt',at,'dueAt',due,'requestId',rid) $$;

\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set ADM2 'aaaaaaaa-0000-4000-8000-0000000000a2'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set T2 'dddddddd-0000-4000-8000-0000000000d2'
\set T3 'dddddddd-0000-4000-8000-0000000000d3'
\set C1 'cccccccc-0000-4000-8000-0000000000c1'

-- Grants: only the API role runs the one entry point; tables and helper stay closed.
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.technician_agenda_v1(text,jsonb)','EXECUTE'),'api executes');
SELECT pg_temp.ok(NOT has_function_privilege('public','auditar_sst.technician_agenda_v1(text,jsonb)','EXECUTE'),'public cannot');
SELECT pg_temp.ok((SELECT prosecdef FROM pg_proc WHERE oid='auditar_sst.technician_agenda_v1(text,jsonb)'::regprocedure),'security definer');
SELECT pg_temp.ok((SELECT proconfig::text LIKE '%search_path=pg_catalog, auditar_sst%' FROM pg_proc WHERE oid='auditar_sst.technician_agenda_v1(text,jsonb)'::regprocedure),'fixed search path');
SELECT pg_temp.ok(NOT has_function_privilege('auditar_sst_api','auditar_sst.technician_agenda_public_v1(uuid)','EXECUTE')
 AND NOT has_function_privilege('public','auditar_sst.technician_agenda_public_v1(uuid)','EXECUTE'),'helper closed');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api','auditar_sst.technician_agenda_v1','SELECT,INSERT,UPDATE,DELETE')
 AND NOT has_table_privilege('auditar_sst_api','auditar_sst.technician_agenda_events_v1','SELECT,INSERT,UPDATE,DELETE')
 AND NOT has_table_privilege('public','auditar_sst.technician_agenda_v1','SELECT,INSERT,UPDATE,DELETE')
 AND NOT has_table_privilege('public','auditar_sst.technician_agenda_events_v1','SELECT,INSERT,UPDATE,DELETE'),'tables private');
SELECT pg_temp.ok((SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN ('auditar_sst.technician_agenda_v1'::regclass,'auditar_sst.technician_agenda_events_v1'::regclass)),'row security on');

-- Access: no session, clients and inactive technicians are refused.
SELECT pg_temp.as_('');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'ACCESS_DENIED','anonymous list');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'ACCESS_DENIED','client list');
SELECT pg_temp.as_(:'T3');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'ACCESS_DENIED','inactive technician list');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.is(pg_temp.ag('delete','{}'),'BAD_ACTION','unknown operation');
SELECT pg_temp.is(pg_temp.ag(NULL,'{}'),'BAD_ACTION','missing operation');
SELECT pg_temp.is(pg_temp.ag('list','[]'),'BAD_ACTION','payload not an object');
SELECT pg_temp.is(pg_temp.ag('list',NULL),'BAD_ACTION','payload missing');

-- Technicians for the ADM form: active technicians who share a company the ADM
-- reaches, legacy ids only, no e-mail; refused to technicians.
SELECT pg_temp.is(pg_temp.ag('technicians','{}'),'OK','adm technicians') AS r \gset
SELECT pg_temp.ok((SELECT array_agg(x->>'id' ORDER BY x->>'id') FROM jsonb_array_elements(:'r'::jsonb->'technicians') x)=ARRAY['tec.1@qa','tec2'],'adm sees T1 and T2 only');
SELECT pg_temp.ok((SELECT x->'companyIds' FROM jsonb_array_elements(:'r'::jsonb->'technicians') x WHERE x->>'id'='tec.1@qa')='["qa-a","qa-b"]'::jsonb,'T1 companies');
SELECT pg_temp.ok((SELECT bool_and(x->>'role'='tecnico' AND x->'active'='true'::jsonb AND NOT x ? 'email' AND char_length(x->>'name')>0) FROM jsonb_array_elements(:'r'::jsonb->'technicians') x),'technician fields');
SELECT pg_temp.as_(:'ADM2');
SELECT pg_temp.is(pg_temp.ag('technicians','{}'),'OK','restricted adm technicians') AS r \gset
SELECT pg_temp.ok((SELECT x->'companyIds' FROM jsonb_array_elements(:'r'::jsonb->'technicians') x WHERE x->>'id'='tec.1@qa')='["qa-a"]'::jsonb,'restricted adm sees only shared company');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.is(pg_temp.ag('technicians','{}'),'ACCESS_DENIED','technician cannot list technicians');

-- Create: ADM only, technician with access to the company, valid fields.
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec2','Inspeção de extintores','2026-12-30T12:00:00.000Z','2026-12-30T14:00:00.000Z','r-1')),'ACCESS_DENIED','technician cannot create');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec2','  Inspeção de extintores  ','2026-12-30T12:00:00.000Z','2026-12-30T14:00:00.000Z','r-1')),'OK','adm creates') AS r \gset
SELECT (:'r'::jsonb->'task'->>'id') AS t2a \gset
SELECT pg_temp.ok((:'r'::jsonb->'task')@>'{"companyId":"qa-a","technicianId":"tec2","title":"Inspeção de extintores","description":"Levar o checklist","status":"planned","createdBy":"adm","lastReason":"","scheduledAt":"2026-12-30T12:00:00.000Z","dueAt":"2026-12-30T14:00:00.000Z"}','created task fields');
SELECT pg_temp.ok((:'r'::jsonb->'task'->>'createdAt') ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$' AND (:'r'::jsonb->'task'->>'updatedAt') ~ 'Z$','iso times');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec2','Inspeção de extintores','2026-12-30T12:00:00.000Z','2026-12-30T14:00:00.000Z','r-1')),'OK','same request repeats') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb->'task'->>'id'=:'t2a' AND :'r'::jsonb->'idempotent'='true'::jsonb,'repeat returns the same task');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec2','Outro serviço','2026-12-30T12:00:00.000Z','2026-12-30T14:00:00.000Z','r-1')),'IDEMPOTENCY_CONFLICT','request id reused with other data');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-b','tec2','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-2')),'INVALID_TECHNICIAN','technician without that company');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec3','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-3')),'INVALID_TECHNICIAN','inactive technician');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','c1','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-4')),'INVALID_TECHNICIAN','client is not a technician');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','adm','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-4b')),'INVALID_TECHNICIAN','admin is not a technician');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-c','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-5')),'ACCESS_DENIED','inactive company');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-zz','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-6')),'ACCESS_DENIED','unknown company');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa','abc','2026-12-30T12:00:00.000Z','','r-7')),'INVALID_INPUT','title too short');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa',repeat('x',141),'2026-12-30T12:00:00.000Z','','r-8')),'INVALID_INPUT','title too long');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa',E'Linha\num','2026-12-30T12:00:00.000Z','','r-8b')),'INVALID_INPUT','title with control character');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-9')||jsonb_build_object('description',repeat('y',1801))),'INVALID_INPUT','description too long');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','2026-12-30T11:00:00.000Z','r-10')),'INVALID_INPUT','due before start');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa','Vistoria da obra','amanhã','','r-11')),'INVALID_INPUT','start not a date');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa','Vistoria da obra','','','r-12')),'INVALID_INPUT','start missing');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-13')),'INVALID_INPUT','company missing');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','','')),'REQUEST_ID_REQUIRED','request id missing');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','',repeat('z',121))),'REQUEST_ID_REQUIRED','request id too long');
SELECT pg_temp.as_(:'ADM2');
SELECT pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-b','tec.1@qa','Vistoria da obra','2026-12-30T12:00:00.000Z','','r-14')),'ACCESS_DENIED','restricted adm outside its company');
SELECT pg_temp.as_(:'ADM');
SELECT (pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-b','tec.1@qa','Vistoria da obra B','2026-12-29T09:00:00.000Z','','r-15')),'OK','T1 in B')->'task'->>'id') AS t1b \gset
SELECT (pg_temp.is(pg_temp.ag('create',pg_temp.task('11111111-1111-4111-8111-111111111111','tec.1@qa','Treinamento NR-35','2026-12-31T08:00:00.000Z','','r-16')),'OK','central company id accepted')->'task'->>'id') AS t1a \gset
SELECT (pg_temp.is(pg_temp.ag('create',pg_temp.task('qa-a','tec2','Entrega de EPI','2026-12-28T10:00:00.000Z','','r-17')),'OK','second T2 task')->'task'->>'id') AS t2b \gset
SELECT pg_temp.ok((SELECT count(*) FROM auditar_sst.technician_agenda_events_v1 WHERE action='create')=4,'one create event per new task');

-- List: technicians see only their own tasks; ADM sees every company it reaches.
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','T2 list') AS r \gset
SELECT pg_temp.ok((SELECT array_agg(x->>'id') FROM jsonb_array_elements(:'r'::jsonb->'tasks') x)=ARRAY[:'t2b',:'t2a'] AND :'r'::jsonb->'truncated'='false'::jsonb,'T2 sees its two tasks by start time');
SELECT pg_temp.is(pg_temp.ag('list','{"companyId":"qa-b"}'),'ACCESS_DENIED','T2 cannot filter a company it lacks');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','T1 list') AS r \gset
SELECT pg_temp.ok((SELECT array_agg(x->>'id') FROM jsonb_array_elements(:'r'::jsonb->'tasks') x)=ARRAY[:'t1b',:'t1a'],'T1 sees only its tasks');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','adm list') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'tasks')=4 AND :'r'::jsonb->>'generatedAt' ~ 'Z$','adm sees all four');
SELECT pg_temp.is(pg_temp.ag('list','{"companyId":"qa-b"}'),'OK','adm filters B') AS r \gset
SELECT pg_temp.ok((SELECT array_agg(x->>'id') FROM jsonb_array_elements(:'r'::jsonb->'tasks') x)=ARRAY[:'t1b'],'B filter');
SELECT pg_temp.as_(:'ADM2');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','restricted adm list') AS r \gset
SELECT pg_temp.ok(NOT EXISTS(SELECT 1 FROM jsonb_array_elements(:'r'::jsonb->'tasks') x WHERE x->>'companyId'<>'qa-a') AND jsonb_array_length(:'r'::jsonb->'tasks')=3,'restricted adm sees only A');

-- Status: own tasks only, allowed transitions, reasons, cancel for ADM only.
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','in_progress')),'NOT_FOUND','T1 cannot touch T2 task');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','in_progress')),'OK','T2 starts') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb->'task'->>'status'='in_progress','in progress');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','cancelled','reason','Cliente pediu')),'INVALID_TRANSITION','technician cannot cancel');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','paused')),'INVALID_TRANSITION','unknown status');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','done','reason','ok')),'REASON_REQUIRED','done needs a summary');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','blocked','reason',repeat('m',501))),'REASON_REQUIRED','reason too long');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','blocked','reason',E'Portão\u0007 fechado')),'REASON_REQUIRED','reason with control character');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','blocked','reason',E'Portão fechado\nvolto amanhã')),'OK','T2 blocks with a two-line reason') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb->'task'->>'lastReason'=E'Portão fechado\nvolto amanhã','reason kept');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','done','reason','Serviço concluído e registrado')),'OK','T2 finishes') AS r \gset
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2a','status','in_progress')),'INVALID_TRANSITION','done is final');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId','x','status','in_progress')),'NOT_FOUND','bad task id');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId','99999999-9999-4999-8999-999999999999','status','in_progress')),'NOT_FOUND','unknown task');
SELECT pg_temp.ok((SELECT array_agg(from_status||'>'||to_status||':'||note ORDER BY event_at,id) FROM auditar_sst.technician_agenda_events_v1 WHERE task_id=:'t2a'::uuid)
 =ARRAY['>planned:','planned>in_progress:',E'in_progress>blocked:Portão fechado\nvolto amanhã','blocked>done:Serviço concluído e registrado'],'history of T2 task');
SELECT pg_temp.as_(:'ADM2');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t1b','status','cancelled','reason','Fora do escopo')),'NOT_FOUND','restricted adm cannot touch B');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2b','status','cancelled')),'OK','adm cancels') AS r \gset
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t2b','status','planned')),'INVALID_TRANSITION','cancelled is final');

-- Inactive company or membership: tasks disappear from the scope.
UPDATE auditar_sst.companies SET active=false WHERE legacy_id='qa-b';
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','adm list without B') AS r \gset
SELECT pg_temp.ok(NOT EXISTS(SELECT 1 FROM jsonb_array_elements(:'r'::jsonb->'tasks') x WHERE x->>'id'=:'t1b'),'B task hidden');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.is(pg_temp.ag('status',jsonb_build_object('taskId',:'t1b','status','in_progress')),'NOT_FOUND','T1 cannot touch a task of an inactive company');
UPDATE auditar_sst.companies SET active=true WHERE legacy_id='qa-b';
UPDATE auditar_sst.memberships SET active=false WHERE identity_id='00000000-0000-4000-8000-0000000000d2';
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','T2 without membership') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'tasks')=0,'T2 sees nothing without membership');
UPDATE auditar_sst.memberships SET active=true WHERE identity_id='00000000-0000-4000-8000-0000000000d2';

-- More than 300 tasks: exactly 300 fit; the 301st makes the list say so.
INSERT INTO auditar_sst.technician_agenda_v1(company_id,technician_id,title,scheduled_at,created_by,request_id)
SELECT '11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000d1','Rotina '||g,'2027-01-01'::timestamptz+g*interval '1 hour','00000000-0000-4000-8000-0000000000aa','bulk-'||g
FROM generate_series(1,298) g;
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','T1 with 300 tasks') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'tasks')=300 AND :'r'::jsonb->'truncated'='false'::jsonb,'300 tasks fit');
INSERT INTO auditar_sst.technician_agenda_v1(company_id,technician_id,title,scheduled_at,created_by,request_id)
VALUES('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000d1','Rotina final','2028-01-01','00000000-0000-4000-8000-0000000000aa','bulk-final');
SELECT pg_temp.is(pg_temp.ag('list','{}'),'OK','T1 with 301 tasks') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'tasks')=300 AND :'r'::jsonb->'truncated'='true'::jsonb AND :'r'::jsonb->'tasks'->0->>'id'=:'t1b'
 AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(:'r'::jsonb->'tasks') x WHERE x->>'title'='Rotina final'),'301st cut, earliest first');

SELECT 'agenda checks: all passed' AS result;
