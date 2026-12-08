-- Run only on isolated homologation. Every synthetic row is rolled back.
DO $qa$
DECLARE c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); other uuid:=gen_random_uuid();
 subject text:='qa-sync-'||a::text; row1 jsonb; result1 jsonb; result2 jsonb; hash1 text:=repeat('a',64);
BEGIN
 BEGIN
  INSERT INTO auditar_sst.companies(id,name) VALUES(c,'QA synthetic sync');
  INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES(a,subject,'QA synthetic');
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role) VALUES(c,a,'technician');
  PERFORM set_config('auditar.subject',subject,true);
  row1:=jsonb_build_array(jsonb_build_object('table','inspections','id','qa-record','companyId',c,'deleted',false,'baseServerVersion',0,'localVersion',1,'payload',jsonb_build_object('area','QA')));
  BEGIN
   PERFORM auditar_sst.device_sync_push(c,'qa-browser','web',op,hash1,row1);
   RAISE EXCEPTION 'Web gate allowed without approval';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO auditar_sst.web_sync_company_gate_v1(company_id,enabled) VALUES(c,true);
  result1:=auditar_sst.device_sync_push(c,'qa-browser','web',op,hash1,row1);
  IF result1->>'accepted'<>'1' OR result1->>'version'<>'1' THEN RAISE EXCEPTION 'Web first write failed'; END IF;
  result2:=auditar_sst.device_sync_push(c,'qa-browser','web',op,hash1,row1);
  IF result1 IS DISTINCT FROM result2 THEN RAISE EXCEPTION 'Replay changed result'; END IF;
  BEGIN
   PERFORM auditar_sst.device_sync_push(c,'qa-browser','web',op,repeat('b',64),row1);
   RAISE EXCEPTION 'Changed replay accepted';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  result2:=auditar_sst.device_sync_push(c,'qa-windows','windows',other,repeat('b',64),row1);
  IF result2->>'accepted'<>'0' OR jsonb_array_length(result2->'conflicts')<>1 THEN RAISE EXCEPTION 'Stale Windows edit not rejected'; END IF;
  row1:=jsonb_set(jsonb_set(row1,'{0,baseServerVersion}','1'),'{0,localVersion}','2');
  result2:=auditar_sst.device_sync_push(c,'qa-android','android',gen_random_uuid(),repeat('c',64),row1);
  IF result2->>'version'<>'2' OR result2->>'accepted'<>'1' THEN RAISE EXCEPTION 'Android update failed'; END IF;
  IF (SELECT count(*) FROM auditar_sst.device_records WHERE company_id=c)<>1 THEN RAISE EXCEPTION 'Duplicate business record'; END IF;
  IF (SELECT source_platform FROM auditar_sst.device_records WHERE company_id=c)<>'android' THEN RAISE EXCEPTION 'Source metadata mismatch'; END IF;
  -- Deliberate exception rolls back the inner transaction, even on success.
  RAISE EXCEPTION USING ERRCODE='ZQ001',MESSAGE='synthetic tests passed; rollback';
 EXCEPTION WHEN SQLSTATE 'ZQ001' THEN NULL; END;
 IF EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=a) OR EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c) OR EXISTS(SELECT 1 FROM auditar_sst.web_sync_company_gate_v1 WHERE company_id=c) THEN RAISE EXCEPTION 'Synthetic rollback failed'; END IF;
END $qa$;
