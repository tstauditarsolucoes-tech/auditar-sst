\set ON_ERROR_STOP on
BEGIN;
SET LOCAL qa.actor='cccccccc-cccc-4ccc-accc-cccccccccccc';
SET LOCAL ROLE auditar_sst_api;
DO $test$
DECLARE
 c uuid:='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
 other uuid:='bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb';
 op uuid:='dddddddd-dddd-4ddd-addd-dddddddddddd';
 body jsonb:='{"title":"Checklist QA","site":"Setor QA","inspectedAt":"2026-12-23T09:00:00-03:00"}';
 finding jsonb:='[{"recordId":"nc1","serverVersion":14,"title":"QA","description":"Adequar proteção","recommendation":"","priority":"high"}]';
 h text:=repeat('a',64);
 r jsonb; original jsonb; rec text;
BEGIN
 -- Draft and missing status cannot be exposed to the client.
 FOREACH rec IN ARRAY ARRAY['draft','without-status'] LOOP
  BEGIN
   PERFORM auditar_sst.publish_synced_inspection(c,rec,CASE rec WHEN 'draft' THEN 11 ELSE 12 END,body,'[]',op,h);
   RAISE EXCEPTION 'draft unexpectedly published: %',rec;
  EXCEPTION WHEN check_violation THEN
   IF SQLERRM<>'inspection not finalized' THEN RAISE; END IF;
  END;
 END LOOP;
 -- Existing tenant boundaries remain authoritative.
 BEGIN
  PERFORM auditar_sst.publish_synced_inspection(other,'other-company',15,body,'[]',op,h);
  RAISE EXCEPTION 'cross-company request unexpectedly published';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 -- Concurrent edits remain protected by the original version and completeness checks.
 BEGIN
  PERFORM auditar_sst.publish_synced_inspection(c,'final',12,body,finding,op,h);
  RAISE EXCEPTION 'stale inspection unexpectedly published';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM<>'source version conflict' THEN RAISE; END IF;
 END;
 BEGIN
  PERFORM auditar_sst.publish_synced_inspection(c,'final',13,body,'[]',op,h);
  RAISE EXCEPTION 'incomplete finding list unexpectedly published';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM<>'incomplete finding selection' THEN RAISE; END IF;
 END;
 original:=auditar_sst.publish_synced_inspection(c,'final',13,body,finding,op,h);
 IF original->>'status' IS DISTINCT FROM 'published' OR original->>'findings' IS DISTINCT FROM '1' THEN
  RAISE EXCEPTION 'finalized source did not publish';
 END IF;
 r:=auditar_sst.publish_synced_inspection(c,'final',13,body,finding,op,h);
 IF r IS DISTINCT FROM original THEN RAISE EXCEPTION 'retry changed publication'; END IF;
 BEGIN
  PERFORM auditar_sst.publish_synced_inspection(c,'final',13,body,finding,op,repeat('b',64));
  RAISE EXCEPTION 'operation hash mismatch accepted';
 EXCEPTION WHEN unique_violation THEN
  IF SQLERRM<>'operation conflict' THEN RAISE; END IF;
 END;
END
$test$;
RESET ROLE;
DO $test$
BEGIN
 IF (SELECT count(*) FROM auditar_sst.inspections)<>1 OR (SELECT count(*) FROM auditar_sst.findings)<>1 OR
    (SELECT count(*) FROM auditar_sst.audit_events)<>1 OR (SELECT count(*) FROM auditar_sst.sync_operations)<>1
 THEN RAISE EXCEPTION 'failed publications leaked rows or idempotency failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE legacy_id='final' AND status='published') THEN RAISE EXCEPTION 'unexpected client-visible source'; END IF;
 IF has_table_privilege('auditar_sst_api','auditar_sst.device_records','SELECT') OR
    has_table_privilege('auditar_sst_api','auditar_sst.inspections','INSERT')
 THEN RAISE EXCEPTION 'API got direct table access'; END IF;
END
$test$;
ROLLBACK;
