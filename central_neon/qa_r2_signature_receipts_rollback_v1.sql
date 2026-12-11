-- Synthetic fixtures are reverted in a PL/pgSQL subtransaction.
DO $qa$
DECLARE c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); asset uuid:=gen_random_uuid(); stale uuid:=gen_random_uuid(); second uuid:=gen_random_uuid();
 r text:='qa-inspection-'||gen_random_uuid(); subject text:='qa-r2-signature-'||a;
 b bytea:=decode('89504e470d0a1a0a010203','hex'); h text:=encode(sha256(b),'hex'); n integer:=octet_length(b); m jsonb; k text;
BEGIN
 BEGIN
  INSERT INTO auditar_sst.companies(id,name) VALUES(c,'QA synthetic R2'),(other,'QA foreign company');
  INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES(a,subject,'QA synthetic');
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role) VALUES(c,a,'technician');
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(a,subject,'tecnico',true,false,jsonb_build_array(c),'{}');
  PERFORM set_config('auditar.subject',subject,true);
  INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,server_version,deleted,payload,source_device,source_platform,updated_by)
  VALUES(c,'inspections',r,1,false,'{}','qa-device','android',a);
  IF auditar_sst.private_media_put_v1(c,r,'signature',asset,'image/png',h,b)<>'created' OR auditar_sst.private_media_put_v1(c,r,'signature',second,'image/png',h,b)<>'created' THEN RAISE EXCEPTION 'fixture rejected'; END IF;
  INSERT INTO auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id,mime,checksum,data,created_by,created_at)
  VALUES(c,r,'signature',stale,'image/png',h,b,a,timestamptz '2026-12-01 00:00:00+00');
  m:=auditar_sst.r2_shadow_receipt_v1(c,'internal',r,asset,NULL,'signature','metadata',NULL,NULL);
  k:='companies/'||c::text||'/inspections/'||r||'/signature/'||asset::text||'/'||h;
  IF m->>'objectKey' IS DISTINCT FROM k OR m->>'provider' IS DISTINCT FROM 'cloudflare-r2' OR m->>'reserved' IS DISTINCT FROM 'false' OR m->>'verified' IS DISTINCT FROM 'false' OR m->>'mime' IS DISTINCT FROM 'image/png' THEN RAISE EXCEPTION 'metadata mismatch'; END IF;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'internal',r,asset,NULL,'signature','record_verified',h,n); RAISE EXCEPTION 'verified without reservation'; EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'internal',r,stale,NULL,'signature','metadata',NULL,NULL); RAISE EXCEPTION 'historical source accepted'; EXCEPTION WHEN no_data_found THEN NULL; END;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(other,'internal',r,asset,NULL,'signature','metadata',NULL,NULL); RAISE EXCEPTION 'foreign company accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'internal',r,asset,NULL,'signature','reserve',repeat('0',64),n); RAISE EXCEPTION 'incorrect checksum accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
  FOR i IN 1..2 LOOP
   m:=auditar_sst.r2_shadow_receipt_v1(c,'internal',r,asset,NULL,'signature','reserve',h,n);
   IF m->>'reserved' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'reservation failed'; END IF;
  END LOOP;
  m:=auditar_sst.r2_shadow_receipt_v1(c,'internal',r,asset,NULL,'signature','record_verified',h,n);
  IF m->>'verified' IS DISTINCT FROM 'true' OR (SELECT count(*) FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c)<>1 THEN RAISE EXCEPTION 'verification or duplicate failure'; END IF;
  INSERT INTO auditar_sst.r2_shadow_receipts_v1(company_id,object_key,sha256,size_bytes,reserved_by)
  SELECT c,'qa-quota-'||i,h,CASE WHEN i=10 THEN 3145728-n ELSE 3145728 END,a FROM generate_series(1,10) i;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'internal',r,second,NULL,'signature','reserve',h,n); RAISE EXCEPTION 'quota bypass'; EXCEPTION WHEN SQLSTATE '54000' THEN NULL; END;
  m:=auditar_sst.r2_shadow_receipt_v1(c,'internal',r,asset,NULL,'signature','reserve',h,n);
  IF m->>'verified' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'retry failed at quota'; END IF;
  UPDATE auditar_sst.memberships SET active=false WHERE company_id=c AND identity_id=a;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'internal',r,asset,NULL,'signature','metadata',NULL,NULL); RAISE EXCEPTION 'revoked user accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RAISE EXCEPTION USING ERRCODE='ZQ003',MESSAGE='synthetic R2 checks passed; rollback';
 EXCEPTION WHEN SQLSTATE 'ZQ003' THEN NULL; END;
 IF EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id IN(c,other)) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=a) OR EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c) THEN RAISE EXCEPTION 'rollback failed'; END IF;
END $qa$;
