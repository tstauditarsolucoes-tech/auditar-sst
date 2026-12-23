\set ON_ERROR_STOP on
BEGIN;
SET LOCAL qa.actor='cccccccc-cccc-4ccc-accc-cccccccccccc';
SET LOCAL ROLE auditar_sst_api;
DO $test$
DECLARE c uuid:='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'; other uuid:='bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb';
 op uuid:='eeeeeeee-eeee-4eee-aeee-eeeeeeeeeeee'; h text:=repeat('c',64);
 p jsonb; d jsonb; f jsonb; edited jsonb; item text;
BEGIN
 p:=auditar_sst.original_publication_projection_v1(c,'final',13);
 d:=p->'request'->'inspection'; f:=p->'request'->'findings';
 IF p->>'published' IS DISTINCT FROM 'false' OR p->>'companyId' IS DISTINCT FROM c::text OR p::text LIKE '%PRIVATE_QA_SENTINEL%' THEN RAISE EXCEPTION 'preview leaked or misrepresented source'; END IF;
 IF d IS DISTINCT FROM '{"title":"Vistoria QA","site":"Setor QA","inspectedAt":"2026-12-23T12:00:00.123Z"}'::jsonb THEN RAISE EXCEPTION 'inspection projection mismatch'; END IF;
 IF jsonb_array_length(f)<>3 OR f->0 IS DISTINCT FROM '{"recordId":"nc1","serverVersion":14,"title":"Proteção de máquinas","description":"Proteção ausente","recommendation":"Instalar proteção","priority":"critical","dueAt":"2026-12-27T03:00:00.000Z"}'::jsonb THEN RAISE EXCEPTION 'finding projection mismatch'; END IF;
 IF p->'findingStatuses' IS DISTINCT FROM '{"nc1":"open","nc2":"resolved","nc3":"awaiting_validation"}'::jsonb THEN RAISE EXCEPTION 'original statuses lost'; END IF;
 BEGIN
  PERFORM auditar_sst.original_publication_projection_v1(other,'final',13);
  RAISE EXCEPTION 'cross-company preview accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM auditar_sst.original_publication_projection_v1(c,'draft',11);
  RAISE EXCEPTION 'draft preview accepted';
 EXCEPTION WHEN check_violation THEN IF SQLERRM<>'inspection not finalized' THEN RAISE; END IF; END;
 FOREACH item IN ARRAY ARRAY['title','site','inspectedAt'] LOOP
  BEGIN
   PERFORM auditar_sst.publish_synced_inspection(c,'final',13,jsonb_set(d,ARRAY[item],to_jsonb('invented'::text)),f,op,h);
   RAISE EXCEPTION 'changed inspection accepted: %',item;
  EXCEPTION WHEN check_violation THEN IF SQLERRM<>'publication source changed' THEN RAISE; END IF; END;
 END LOOP;
 FOREACH item IN ARRAY ARRAY['title','description','recommendation','priority','dueAt','serverVersion'] LOOP
  BEGIN
   edited:=jsonb_set(f,ARRAY['0',item],CASE item WHEN 'serverVersion' THEN '99'::jsonb ELSE to_jsonb('invented'::text) END);
   PERFORM auditar_sst.publish_synced_inspection(c,'final',13,d,edited,op,h);
   RAISE EXCEPTION 'changed finding accepted: %',item;
  EXCEPTION WHEN check_violation THEN IF SQLERRM<>'publication source changed' THEN RAISE; END IF; END;
 END LOOP;
 BEGIN
  PERFORM auditar_sst.publish_synced_inspection(c,'final',13,d,f-0,op,h);
  RAISE EXCEPTION 'incomplete publication accepted';
 EXCEPTION WHEN check_violation THEN IF SQLERRM<>'publication source changed' THEN RAISE; END IF; END;
 BEGIN
  PERFORM auditar_sst.publish_synced_inspection(c,'final',13,d||'{"private":"PRIVATE_QA_SENTINEL"}',f,op,h);
  RAISE EXCEPTION 'extra field accepted';
 EXCEPTION WHEN check_violation THEN IF SQLERRM<>'publication source changed' THEN RAISE; END IF; END;
 PERFORM set_config('qa.preview',p::text,true);
END $test$;
RESET ROLE;
DO $test$
BEGIN
 IF EXISTS(SELECT 1 FROM auditar_sst.inspections) OR EXISTS(SELECT 1 FROM auditar_sst.findings) OR EXISTS(SELECT 1 FROM auditar_sst.audit_events) THEN RAISE EXCEPTION 'preview or rejected publication wrote records'; END IF;
END $test$;
-- Change a related action after the frozen preview without changing the NC
-- or inspection version. Publication must recompute the current deadline.
UPDATE auditar_sst.device_records SET payload=jsonb_set(payload,'{due_date}','"2026-12-26T00:00:00.000"'),server_version=26
WHERE company_id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa' AND table_name='action_plans' AND record_id='p2';
SET LOCAL ROLE auditar_sst_api;
DO $test$
DECLARE c uuid:='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'; op uuid:='eeeeeeee-eeee-4eee-aeee-eeeeeeeeeeee';
 h text:=repeat('c',64); old jsonb:=current_setting('qa.preview')::jsonb; p jsonb; r jsonb; r2 jsonb;
BEGIN
 BEGIN
  PERFORM auditar_sst.publish_synced_inspection(c,'final',13,old->'request'->'inspection',old->'request'->'findings',op,h);
  RAISE EXCEPTION 'stale action deadline accepted';
 EXCEPTION WHEN check_violation THEN IF SQLERRM<>'publication source changed' THEN RAISE; END IF; END;
 p:=auditar_sst.original_publication_projection_v1(c,'final',13);
 IF p->'request'->'findings'->0->>'dueAt' IS DISTINCT FROM '2026-12-26T03:00:00.000Z' THEN RAISE EXCEPTION 'updated deadline not projected'; END IF;
 r:=auditar_sst.publish_synced_inspection(c,'final',13,p->'request'->'inspection',p->'request'->'findings',op,h);
 IF r->>'status' IS DISTINCT FROM 'published' OR r->>'findings' IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'publication failed'; END IF;
 r2:=auditar_sst.publish_synced_inspection(c,'final',13,p->'request'->'inspection',p->'request'->'findings',op,h);
 IF r2 IS DISTINCT FROM r THEN RAISE EXCEPTION 'retry changed result'; END IF;
 BEGIN
  PERFORM auditar_sst.original_publication_projection_v1(c,'final',13);
  RAISE EXCEPTION 'already published preview accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
END $test$;
RESET ROLE;
DO $test$
BEGIN
 IF (SELECT count(*) FROM auditar_sst.inspections)<>1 OR (SELECT count(*) FROM auditar_sst.findings)<>3 OR (SELECT count(*) FROM auditar_sst.audit_events)<>1 OR (SELECT count(*) FROM auditar_sst.sync_operations)<>1 THEN RAISE EXCEPTION 'publication was not atomic/idempotent'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.findings WHERE legacy_id='nc1' AND priority='critical' AND status='open' AND due_at='2026-12-26T03:00:00Z'::timestamptz) OR
    NOT EXISTS(SELECT 1 FROM auditar_sst.findings WHERE legacy_id='nc2' AND status='resolved') OR
    NOT EXISTS(SELECT 1 FROM auditar_sst.findings WHERE legacy_id='nc3' AND status='awaiting_validation')
 THEN RAISE EXCEPTION 'source status or deadline lost'; END IF;
 IF has_table_privilege('auditar_sst_api','auditar_sst.device_records','SELECT') OR has_table_privilege('auditar_sst_api','auditar_sst.findings','INSERT') OR has_function_privilege('auditar_sst_api','auditar_sst.original_publication_time_v1(text)','EXECUTE') THEN RAISE EXCEPTION 'unexpected API privileges'; END IF;
END $test$;
ROLLBACK;
