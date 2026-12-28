-- Behaviour checks for 20261228-original-panel-management.sql (local Postgres 16).
CREATE FUNCTION pg_temp.expect(statement text, code text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE statement; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%) for %',code,SQLSTATE,SQLERRM,statement; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,statement;
END $$;
CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.mr(mode text, company uuid, payload jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.original_management_record_v1(mode,company,payload) $$;
CREATE FUNCTION pg_temp.as_(subject text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',subject,false) $$;

\set A '11111111-1111-4111-8111-111111111111'
\set B '22222222-2222-4222-8222-222222222222'
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set C1 'cccccccc-0000-4000-8000-0000000000c1'
\set C2 'cccccccc-0000-4000-8000-0000000000c2'
\set C3 'cccccccc-0000-4000-8000-0000000000c3'

-- Grants.
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.original_management_record_v1(text,uuid,jsonb)','EXECUTE')
 AND has_function_privilege('auditar_sst_api','auditar_sst.treatment_inbox_v1(uuid)','EXECUTE'),'api executes');
SELECT pg_temp.ok(NOT has_function_privilege('public','auditar_sst.original_management_record_v1(text,uuid,jsonb)','EXECUTE')
 AND NOT has_function_privilege('public','auditar_sst.treatment_inbox_v1(uuid)','EXECUTE'),'public cannot');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api','auditar_sst.original_management_records_v1','SELECT,INSERT,UPDATE,DELETE'),'table private');

-- Admin saves one record of each type; invalid payloads and clients are refused.
SELECT pg_temp.as_(:'ADM');
CREATE TEMP TABLE saved AS SELECT t, pg_temp.mr('save',:'A',jsonb_build_object('id','','type',t,'title','Registro '||t,'description','Detalhe','status','','priority','alta','dueDate','2027-01-15')) r
 FROM unnest(ARRAY['agenda','document','incident','request']) t;
SELECT pg_temp.ok((SELECT bool_and(r->>'ok'='true') AND count(*)=4 FROM saved),'four records saved');
SELECT pg_temp.ok((SELECT bool_and(status='aberto') FROM auditar_sst.original_management_records_v1),'empty status becomes aberto');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'A',jsonb_build_object('id','','type','outro','title','X','description','','status','','priority','','dueDate','')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'A',jsonb_build_object('id','','type','agenda','title','','description','','status','','priority','','dueDate','')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'A',jsonb_build_object('id','','type','agenda','title','Ok','description','','status','','priority','urgente','dueDate','')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'A',jsonb_build_object('id','','type','agenda','title','Ok','description','','status','','priority','','dueDate','2027-02-30')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,'33333333-3333-4333-8333-333333333333',jsonb_build_object('id','','type','agenda','title','Ok','description','','status','','priority','','dueDate','')),'P0002');
-- Edit keeps the type and the company.
SELECT pg_temp.ok((SELECT pg_temp.mr('save',:'A',jsonb_build_object('id',r->>'id','type','agenda','title','Reunião CIPA','description','Pauta','status','concluído','priority','','dueDate',''))->>'ok'='true' FROM saved WHERE t='agenda'),'edited');
SELECT pg_temp.ok((SELECT title='Reunião CIPA' AND status='concluído' AND due_date IS NULL AND priority='' FROM auditar_sst.original_management_records_v1 WHERE type='agenda'),'edit applied');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'A',jsonb_build_object('id',(SELECT r->>'id' FROM saved WHERE t='agenda'),'type','document','title','X','description','','status','','priority','','dueDate','')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'B',jsonb_build_object('id',(SELECT r->>'id' FROM saved WHERE t='agenda'),'type','agenda','title','X','description','','status','','priority','','dueDate','')),'P0002');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'A',jsonb_build_object('id','','type','agenda','title','Ok','description','','status','','priority','','dueDate','')),'42501');

-- A client sends a request only for its own company.
SELECT pg_temp.ok((SELECT pg_temp.mr('request',:'A',jsonb_build_object('title','Preciso de treinamento','description','NR-35 para 10 pessoas','priority','alta'))->>'ok'='true'),'request sent');
SELECT pg_temp.ok((SELECT type='request' AND status='aberto' AND priority='alta' AND created_by='00000000-0000-4000-8000-0000000000c1' FROM auditar_sst.original_management_records_v1 WHERE title='Preciso de treinamento'),'request stored');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('request',%L,%L)$$,:'B',jsonb_build_object('title','Outra','description','','priority','normal')),'42501');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('request',%L,%L)$$,:'A',jsonb_build_object('title','Outra','description','','priority','baixa')),'22023');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('request',%L,%L)$$,:'A',jsonb_build_object('title','Outra','description','','priority','normal')),'42501');

-- Reading: each caller sees only companies it can open, grouped by module.
SELECT pg_temp.as_(:'C1');
CREATE TEMP TABLE seen AS SELECT pg_temp.mr('read_many',NULL,jsonb_build_array(:'A',:'B')) r;
SELECT pg_temp.ok((SELECT r->'records' ? :'A' AND NOT (r->'records' ? :'B') FROM seen),'client sees own company only');
SELECT pg_temp.ok((SELECT jsonb_array_length(r->'records'->:'A'->'agenda')=1 AND jsonb_array_length(r->'records'->:'A'->'documents')=1
 AND jsonb_array_length(r->'records'->:'A'->'incidents')=1 AND jsonb_array_length(r->'records'->:'A'->'requests')=2 FROM seen),'grouped by module');
SELECT pg_temp.ok((SELECT x->>'title'='Preciso de treinamento' AND x->>'priority'='alta' AND x->>'dueDate'='' AND x ? 'updatedAt' AND x ? 'id' FROM seen, jsonb_array_elements(r->'records'->:'A'->'requests') x WHERE x->>'title'='Preciso de treinamento'),'request shape');
SELECT pg_temp.ok((SELECT x->>'dueDate'='2027-01-15' FROM seen, jsonb_array_elements(r->'records'->:'A'->'documents') x),'due date as text');
SELECT pg_temp.as_(:'C3');
SELECT pg_temp.ok((SELECT NOT (r ? :'A') AND r->:'B'='{"agenda":[],"documents":[],"incidents":[],"requests":[]}'::jsonb FROM (SELECT pg_temp.mr('read_many',NULL,jsonb_build_array(:'A',:'B'))->'records' r) x),'company B client sees only B, empty');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.ok((SELECT pg_temp.mr('read_many',NULL,jsonb_build_array(:'A'))->'records' ? :'A'),'admin reads');
SELECT pg_temp.as_('');
SELECT pg_temp.expect($$SELECT pg_temp.mr('read_many',NULL,'[]')$$,'42501');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.expect($$SELECT pg_temp.mr('read_many',NULL,'["not-a-uuid"]')$$,'22023');
SELECT pg_temp.expect($$SELECT pg_temp.mr('bogus',NULL,NULL)$$,'22023');

-- Treatment inbox: GERAL awaits Auditar; finding 1 awaits the client and is overdue; finding 2 is closed.
SELECT pg_temp.as_(:'ADM');
CREATE TEMP TABLE inbox AS SELECT auditar_sst.treatment_inbox_v1(:'A') r;
SELECT pg_temp.ok((SELECT r->>'ok'='true' AND r->'summary'='{"awaitingAuditar":1,"awaitingClient":1,"overdue":1}'::jsonb FROM inbox),'admin summary');
SELECT pg_temp.ok((SELECT jsonb_array_length(r->'threads')=3 FROM inbox),'three threads with events');
SELECT pg_temp.ok((SELECT x->>'status'='Aguardando cliente • prazo vencido' AND x->>'title'='Extintor vencido' AND x->>'dueDate'=to_char(current_date-18,'YYYY-MM-DD')
 FROM inbox, jsonb_array_elements(r->'threads') x WHERE x->>'topicId'='f0000000-0000-4000-8000-000000000001'),'overdue thread');
SELECT pg_temp.ok((SELECT x->>'status'='Aguardando Auditar' AND x->>'title'='Comunicação geral' FROM inbox, jsonb_array_elements(r->'threads') x WHERE x->>'topicId'='GERAL'),'general thread');
SELECT pg_temp.ok((SELECT x->>'status'='Concluído' FROM inbox, jsonb_array_elements(r->'threads') x WHERE x->>'topicId'='f0000000-0000-4000-8000-000000000002'),'closed thread');
SELECT pg_temp.ok((SELECT (r->'threads'->0->>'topicId')='GERAL' FROM inbox),'most recent first');
-- A client without findings permission sees only the general conversation.
SELECT pg_temp.as_(:'C2');
SELECT pg_temp.ok((SELECT jsonb_array_length(r->'threads')=1 AND r->'summary'='{"awaitingAuditar":1,"awaitingClient":0,"overdue":0}'::jsonb FROM (SELECT auditar_sst.treatment_inbox_v1(:'A') r) x),'restricted client');
SELECT pg_temp.as_(:'C3');
SELECT pg_temp.expect(format($$SELECT auditar_sst.treatment_inbox_v1(%L)$$,:'A'),'42501');

SELECT 'panel management checks passed' AS result;
