-- Behaviour checks for 20261229-technician-treatment.sql (local Postgres 16).
-- Contract: feature_sources/ClientPortalTreatments_v1.gs, action client_treatment_v2
-- (inbox, topics, list, post) for the Auditar team in the app. Companies come and
-- go as the app's legacy ids; conversations are the central's treatment_events,
-- the same ones the client panel reads.
CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.as_(subject text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',subject,false) $$;
CREATE FUNCTION pg_temp.tr(mode text, p jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.technician_treatment_v1(mode,p) $$;
CREATE FUNCTION pg_temp.is(r jsonb, expected text, label text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE got text:=CASE WHEN r->'ok'='true'::jsonb THEN 'OK' ELSE coalesce(r->>'code','?') END;
BEGIN
 IF got IS DISTINCT FROM expected THEN RAISE EXCEPTION 'check failed: % (expected %, got %)',label,expected,r; END IF;
 IF expected<>'OK' AND (r->'ok'<>'false'::jsonb OR char_length(coalesce(r->>'message',''))<8) THEN
  RAISE EXCEPTION 'check failed: % needs ok false and a message (%)',label,r; END IF;
 RETURN r;
END $$;
CREATE FUNCTION pg_temp.rec(typ text, msg text, rid text, extra jsonb DEFAULT '{}') RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('type',typ,'message',msg,'responsible','','dueDate','','actionId','','requestId',rid)||extra $$;
CREATE FUNCTION pg_temp.thread(r jsonb, topic text) RETURNS jsonb LANGUAGE sql AS $$
 SELECT x FROM jsonb_array_elements(r->'threads') x WHERE x->>'topicId'=topic $$;

\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set ADM2 'aaaaaaaa-0000-4000-8000-0000000000a2'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set T2 'dddddddd-0000-4000-8000-0000000000d2'
\set T3 'dddddddd-0000-4000-8000-0000000000d3'
\set C1 'cccccccc-0000-4000-8000-0000000000c1'
\set F1 'f0000000-0000-4000-8000-000000000001'
\set F2 'f0000000-0000-4000-8000-000000000002'
\set F3 'f0000000-0000-4000-8000-000000000003'

-- Grants: only the API role runs the entry point; it runs as its owner.
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.technician_treatment_v1(text,jsonb)','EXECUTE'),'api executes');
SELECT pg_temp.ok(NOT has_function_privilege('public','auditar_sst.technician_treatment_v1(text,jsonb)','EXECUTE'),'public cannot');
SELECT pg_temp.ok((SELECT prosecdef AND proconfig::text LIKE '%search_path=pg_catalog, auditar_sst%' FROM pg_proc WHERE oid='auditar_sst.technician_treatment_v1(text,jsonb)'::regprocedure),'security definer, fixed path');

-- A conversation in company B (client C3) that only staff of B may see.
INSERT INTO auditar_sst.treatment_events VALUES('22222222-2222-4222-8222-222222222222','GERAL','rb-00000001','00000000-0000-4000-8000-0000000000c3','cliente','Cliente B','{"type":"mensagem","message":"Dúvida da empresa B","dueDate":""}',now()-interval '30 minutes');

-- Access: Auditar team only.
SELECT pg_temp.as_('');
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'ACCESS_DENIED','anonymous');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'ACCESS_DENIED','client in the app');
SELECT pg_temp.is(pg_temp.tr('list',jsonb_build_object('companyId','qa-a','topicId','GERAL')),'ACCESS_DENIED','client cannot read through the app route');
SELECT pg_temp.as_(:'T3');
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'ACCESS_DENIED','inactive technician');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.tr('delete','{}'),'INVALID_MODE','unknown mode');
SELECT pg_temp.is(pg_temp.tr(NULL,'{}'),'INVALID_MODE','missing mode');
SELECT pg_temp.is(pg_temp.tr('inbox','[]'),'INVALID_MODE','payload not an object');
SELECT pg_temp.is(pg_temp.tr('inbox','{"companyId":"qa-b"}'),'ACCESS_DENIED','company the technician lacks');
SELECT pg_temp.is(pg_temp.tr('inbox','{"companyId":"qa-zz"}'),'ACCESS_DENIED','unknown company');

-- Inbox: one line per conversation with events, newest first, with the old status names.
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'OK','T2 inbox') AS r \gset
SELECT pg_temp.ok((SELECT array_agg(x->>'topicId') FROM jsonb_array_elements(:'r'::jsonb->'threads') x)=ARRAY['GERAL',:'F2',:'F1'],'three conversations, newest first');
SELECT pg_temp.ok(pg_temp.thread(:'r'::jsonb,'GERAL')@>'{"companyId":"qa-a","companyName":"Empresa A","title":"Conversa geral","status":"Aguardando Auditar","lastRole":"cliente","lastMessage":"Olá","lastAuthor":"Cliente A","lastType":"mensagem","events":1,"dueDate":"","overdue":false,"actionId":""}','general conversation waits for Auditar');
SELECT pg_temp.ok(pg_temp.thread(:'r'::jsonb,:'F1')@>jsonb_build_object('title','Extintor vencido','status','Aguardando cliente','dueDate',to_char(current_date-18,'YYYY-MM-DD'),'overdue',true,'events',2,'lastType','resposta_tecnica'),'Auditar deadline wins over the client proposal; overdue');
SELECT pg_temp.ok(pg_temp.thread(:'r'::jsonb,:'F2')@>'{"title":"Escada sem corrimão","status":"Concluída","overdue":false}','effectiveness confirmed closes it');
SELECT pg_temp.ok((pg_temp.thread(:'r'::jsonb,:'F1')->>'updatedAt') ~ '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$','ISO time');
SELECT pg_temp.ok(:'r'::jsonb->'summary'='{"awaitingAuditar":1,"awaitingClient":1,"awaitingVerification":0,"overdue":1}'::jsonb AND :'r'::jsonb->'total'='3' AND :'r'::jsonb->'truncated'='false','summary counts');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.is(pg_temp.tr('inbox','{"companyId":"qa-b"}'),'OK','T1 inbox of B') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'threads')=1 AND :'r'::jsonb->'threads'->0@>'{"companyId":"qa-b","companyName":"Empresa B","topicId":"GERAL","status":"Aguardando Auditar"}'
 AND :'r'::jsonb->'summary'='{"awaitingAuditar":1,"awaitingClient":0,"awaitingVerification":0,"overdue":0}'::jsonb,'company filter: only B');
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'OK','T1 inbox of both') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'threads')=4 AND :'r'::jsonb->'threads'->0->>'companyId'='qa-b','T1 sees A and B, newest first');
SELECT pg_temp.is(pg_temp.tr('inbox','{"companyId":"qa-a"}'),'OK','T1 inbox of A') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'threads')=3,'company filter: A');
SELECT pg_temp.as_(:'ADM2');
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'OK','restricted adm inbox') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'threads')=3,'restricted adm reaches A');

-- Topics: the general conversation and the published, not archived findings.
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.tr('topics','{"companyId":"qa-a"}'),'OK','topics of A') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb->'topics'->0='{"id":"GERAL","title":"Comunicação geral"}'::jsonb,'general first');
SELECT pg_temp.ok((SELECT array_agg(x->>'id' ORDER BY x->>'id') FROM jsonb_array_elements(:'r'::jsonb->'topics') x WHERE x->>'id'<>'GERAL')=ARRAY[:'F1',:'F2',:'F3'],'published findings');
SELECT pg_temp.ok((SELECT bool_and(x ? 'title' AND x ? 'sector') FROM jsonb_array_elements(:'r'::jsonb->'topics') x WHERE x->>'id'<>'GERAL'),'topic fields');
SELECT pg_temp.is(pg_temp.tr('topics','{}'),'INVALID_INPUT','topics need a company');
SELECT pg_temp.is(pg_temp.tr('topics','{"companyId":"qa-b"}'),'ACCESS_DENIED','topics of a company the technician lacks');

-- List: the events of one conversation, company back as the legacy id.
SELECT pg_temp.is(pg_temp.tr('list',jsonb_build_object('companyId','qa-a','topicId',:'F1')),'OK','list F1') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb->>'companyId'='qa-a' AND :'r'::jsonb->>'topicId'=:'F1' AND jsonb_array_length(:'r'::jsonb->'events')=2
 AND :'r'::jsonb->'events'->0->>'role'='cliente' AND :'r'::jsonb->'events'->1->>'author'='ADM' AND :'r'::jsonb->'events'->1->>'message'='Prazo aceito'
 AND :'r'::jsonb->'events'->1 ? 'at','events in order with author, role, time and message');
SELECT pg_temp.is(pg_temp.tr('list','{"companyId":"qa-a","topicId":"nope"}'),'TOPIC_UNAVAILABLE','unknown topic');
SELECT pg_temp.is(pg_temp.tr('list','{"companyId":"qa-a"}'),'INVALID_INPUT','list needs a topic');
SELECT pg_temp.is(pg_temp.tr('list',jsonb_build_object('companyId','qa-b','topicId','GERAL')),'ACCESS_DENIED','list in a company the technician lacks');

-- Post: the technician's record goes through the central's own rules.
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId','GERAL','record',pg_temp.rec('mensagem','Bom dia, segue o plano.','req-00000001'))),'OK','T2 answers') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb->>'id'='treat_req-00000001' AND :'r'::jsonb ? 'at','post answer');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId','GERAL','record',pg_temp.rec('mensagem','Bom dia, segue o plano.','req-00000001'))),'OK','same send repeats') AS r \gset
SELECT pg_temp.ok(:'r'::jsonb->'duplicate'='true','repeat is a duplicate, not a second message');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F3','record',pg_temp.rec('mensagem','Quadro elétrico: aguardo a foto da correção','req-0000000a'))),'OK','T2 writes about F3');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId','GERAL','record',pg_temp.rec('mensagem','Outro texto','req-00000001'))),'REQUEST_COLLISION','same request id, other text');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId','GERAL','record',pg_temp.rec('proposta_prazo','Proponho prazo','req-00000002'))),'ACCESS_DENIED','client-only message type');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId','GERAL','record',pg_temp.rec('mensagem','','req-00000003'))),'INVALID_INPUT','empty message');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F1','record',pg_temp.rec('resposta_tecnica','Novo prazo','req-00000004','{"dueDate":"2026-02-30"}'))),'INVALID_INPUT','impossible date');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F1','record',pg_temp.rec('eficacia_confirmada','Curto','req-00000005','{"verificationMethod":"vistoria_in_loco"}'))),'INVALID_INPUT','effectiveness needs 40 characters');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F1','record',pg_temp.rec('vinculo_acao','Ligada à ação do plano','req-00000006','{"actionId":"acao-1"}'))),'INVALID_INPUT','action not in the synced plan');
INSERT INTO auditar_sst.device_records VALUES('11111111-1111-4111-8111-111111111111','action_plans','acao-1',false);
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F1','record',pg_temp.rec('vinculo_acao','Ligada à ação do plano','req-00000006','{"actionId":"acao-1"}'))),'OK','action of the synced plan');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F1','record',pg_temp.rec('solicitar_verificacao','Peço a verificação em campo','req-00000007'))),'OK','verification requested');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId','GERAL')),'INVALID_INPUT','post without record');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId','GERAL','record','"texto"'::jsonb)),'INVALID_INPUT','record not an object');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-b','topicId','GERAL','record',pg_temp.rec('mensagem','Olá B','req-00000008'))),'ACCESS_DENIED','post in a company the technician lacks');
UPDATE auditar_sst.findings SET status='archived' WHERE id=:'F3';
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F3','record',pg_temp.rec('mensagem','Sobre o quadro','req-00000009'))),'TOPIC_UNAVAILABLE','archived finding');
SELECT pg_temp.is(pg_temp.tr('topics','{"companyId":"qa-a"}'),'OK','topics after archive') AS r \gset
SELECT pg_temp.ok(NOT EXISTS(SELECT 1 FROM jsonb_array_elements(:'r'::jsonb->'topics') x WHERE x->>'id'=:'F3'),'archived finding leaves the topics');
SELECT pg_temp.ok((SELECT count(*) FROM auditar_sst.treatment_events WHERE request_id LIKE 'req-%')=4 AND (SELECT event->>'actionId' FROM auditar_sst.treatment_events WHERE request_id='req-00000006')='acao-1','only accepted sends stored');

-- The inbox follows the new messages: Auditar answered GERAL, F1 waits for verification.
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'OK','inbox after posts') AS r \gset
SELECT pg_temp.ok(pg_temp.thread(:'r'::jsonb,'GERAL')@>'{"status":"Aguardando cliente","lastRole":"tecnico","lastAuthor":"Técnico 2","events":2}','general now waits for the client');
SELECT pg_temp.ok(pg_temp.thread(:'r'::jsonb,:'F1')@>'{"status":"Aguardando verificação","actionId":"acao-1","overdue":true}','F1 waits for verification');
SELECT pg_temp.ok(:'r'::jsonb->'summary'='{"awaitingAuditar":0,"awaitingClient":1,"awaitingVerification":1,"overdue":1}'::jsonb,'summary after posts');
SELECT pg_temp.ok((SELECT array_agg(x->>'topicId') FROM jsonb_array_elements(:'r'::jsonb->'threads') x)=ARRAY[:'F1','GERAL',:'F2'],'newest first after posts');

-- A client proposal never replaces the Auditar deadline; a closed conversation is never overdue.
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.ok(auditar_sst.treatment_post('11111111-1111-4111-8111-111111111111',:'F1',jsonb_build_object('type','proposta_prazo','message','Proponho nova data',
 'dueDate',to_char(current_date+30,'YYYY-MM-DD'),'requestId','cli-00000001'))->>'ok'='true','client proposes a later date');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F2','record',pg_temp.rec('resposta_tecnica','Reabrir para conferir','req-0000000b',jsonb_build_object('dueDate',to_char(current_date-5,'YYYY-MM-DD'))))),'OK','deadline on F2');
SELECT pg_temp.is(pg_temp.tr('post',jsonb_build_object('companyId','qa-a','topicId',:'F2','record',pg_temp.rec('eficacia_confirmada','Corrimão conferido de novo em vistoria no local, sem pendências.','req-0000000c','{"verificationMethod":"vistoria_in_loco"}'))),'OK','F2 closed again');
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'OK','inbox after the client proposal') AS r \gset
SELECT pg_temp.ok(pg_temp.thread(:'r'::jsonb,:'F1')@>jsonb_build_object('status','Aguardando Auditar','dueDate',to_char(current_date-18,'YYYY-MM-DD'),'overdue',true),'Auditar deadline kept');
SELECT pg_temp.ok(pg_temp.thread(:'r'::jsonb,:'F2')@>jsonb_build_object('status','Concluída','dueDate',to_char(current_date-5,'YYYY-MM-DD'),'overdue',false),'closed is never overdue');

-- Inactive company: its conversations leave the inbox.
UPDATE auditar_sst.companies SET active=false WHERE legacy_id='qa-a';
SELECT pg_temp.is(pg_temp.tr('inbox','{}'),'OK','inbox with A inactive') AS r \gset
SELECT pg_temp.ok(jsonb_array_length(:'r'::jsonb->'threads')=0,'inactive company hidden');
SELECT pg_temp.is(pg_temp.tr('list',jsonb_build_object('companyId','qa-a','topicId','GERAL')),'ACCESS_DENIED','inactive company closed');
UPDATE auditar_sst.companies SET active=true WHERE legacy_id='qa-a';

SELECT 'treatment checks: all passed' AS result;
