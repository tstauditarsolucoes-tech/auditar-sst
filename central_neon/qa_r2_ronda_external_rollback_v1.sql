-- Ronda and external recovery, fixtures and temporary privileges rolled back.
DO $qa$
DECLARE c uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); r uuid:=gen_random_uuid(); asset uuid:=gen_random_uuid(); stale uuid:=gen_random_uuid(); report uuid:=gen_random_uuid(); inspection uuid:=gen_random_uuid(); finding uuid:=gen_random_uuid(); photo uuid:=gen_random_uuid();
 subject text:='qa-r2-ronda-'||a; rec text:='ronda-'||r;
 png bytea:=decode('89504e470d0a1a0a010203','hex'); jpg bytea:=decode('ffd8ff0000000000000000000000ffd9','hex'); pdf bytea:=convert_to('%PDF-1.4 synthetic report QA','UTF8');
 hp text:=encode(sha256(png),'hex'); hj text:=encode(sha256(jpg),'hex'); hd text:=encode(sha256(pdf),'hex'); m jsonb; manifest jsonb;
BEGIN
 BEGIN
  INSERT INTO auditar_sst.companies(id,name) VALUES(c,'QA R2 Ronda external'),(other,'QA R2 foreign');
  INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES(a,subject,'QA synthetic');
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role) VALUES(c,a,'technician');
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(a,subject,'tecnico',true,false,jsonb_build_array(c),'{}');
  PERFORM set_config('auditar.subject',subject,true);
  manifest:=jsonb_build_array(jsonb_build_object('slot',1,'assetId',asset,'mime','image/png','sha256',hp,'size',octet_length(png)),jsonb_build_object('slot',2,'assetId',stale,'mime','image/png','sha256',hp,'size',octet_length(png)));
  INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,server_version,deleted,payload,source_device,source_platform,updated_by)
  VALUES(c,'sst_records',r::text,1,false,jsonb_build_object('company_id',c,'type','OBSERVACAO_SEGURANCA','payload',jsonb_build_object('roundType','RONDA_EXPRESSA','roundId','qa-round','photoAssets',manifest)::text),'qa-device','android',a);
  IF auditar_sst.ronda_photo_put_v1(c,rec,asset,'image/png',hp,png)<>'created' THEN RAISE EXCEPTION 'Ronda fixture failed'; END IF;
  INSERT INTO auditar_sst.ronda_private_media_v1(company_id,record_id,asset_id,mime,checksum,data,created_by,created_at) VALUES(c,rec,stale,'image/png',hp,png,a,timestamptz '2026-12-01 00:00:00+00');
  INSERT INTO auditar_sst.external_reports_v1(company_id,id,filename,sha256,data,created_by) VALUES(c,report,'qa.pdf',hd,pdf,a);
  INSERT INTO auditar_sst.inspections(company_id,id,title,inspected_at,author_id,status) VALUES(c,inspection,'QA inspection',now(),a,'published');
  INSERT INTO auditar_sst.findings(company_id,id,inspection_id,title,description,priority) VALUES(c,finding,inspection,'QA finding','QA synthetic','medium');
  -- Grant only in this reverted subtransaction, then execute as the actual restricted API role.
  GRANT EXECUTE ON FUNCTION auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer) TO auditar_sst_api;
  SET LOCAL ROLE auditar_sst_api;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'ronda',rec,asset,NULL,'photo','recover',NULL,NULL); RAISE EXCEPTION 'unverified Ronda accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'ronda',rec,stale,NULL,'photo','metadata',NULL,NULL); RAISE EXCEPTION 'historical Ronda accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(other,'ronda',rec,asset,NULL,'photo','metadata',NULL,NULL); RAISE EXCEPTION 'foreign Ronda accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  FOR i IN 1..2 LOOP
   m:=auditar_sst.r2_shadow_receipt_v1(c,'ronda',rec,asset,NULL,'photo','reserve',hp,octet_length(png));
   IF m->>'reserved' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Ronda reserve failed'; END IF;
  END LOOP;
  PERFORM auditar_sst.r2_shadow_receipt_v1(c,'ronda',rec,asset,NULL,'photo','record_verified',hp,octet_length(png));
  m:=auditar_sst.r2_shadow_receipt_v1(c,'ronda',rec,asset,NULL,'photo','recover',NULL,NULL);
  IF m->>'verified' IS DISTINCT FROM 'true' OR m->>'objectKey' IS DISTINCT FROM 'companies/'||c::text||'/ronda/'||rec||'/photo/'||asset::text||'/'||hp THEN RAISE EXCEPTION 'Ronda recovery mismatch'; END IF;
  PERFORM auditar_sst.r2_shadow_receipt_v1(c,'report',NULL,report,NULL,NULL,'reserve',hd,octet_length(pdf));
  PERFORM auditar_sst.r2_shadow_receipt_v1(c,'report',NULL,report,NULL,NULL,'record_verified',hd,octet_length(pdf));
  RESET ROLE;
  UPDATE auditar_sst.external_reports_v1 SET status='published',inspection_id=inspection,review='{}',published_by=a,published_at=now() WHERE company_id=c AND id=report;
  INSERT INTO auditar_sst.external_finding_photos_v1(company_id,finding_id,report_id,asset_id,source_page,data,sha256,created_by) VALUES(c,finding,report,photo,1,jpg,hj,a);
  SET LOCAL ROLE auditar_sst_api;
  m:=auditar_sst.r2_shadow_receipt_v1(c,'report',NULL,report,NULL,NULL,'recover',NULL,NULL);
  IF m->>'verified' IS DISTINCT FROM 'true' OR m->>'sha256' IS DISTINCT FROM hd THEN RAISE EXCEPTION 'published PDF recovery failed'; END IF;
  PERFORM auditar_sst.r2_shadow_receipt_v1(c,'photo',NULL,photo,finding,NULL,'reserve',hj,octet_length(jpg));
  PERFORM auditar_sst.r2_shadow_receipt_v1(c,'photo',NULL,photo,finding,NULL,'record_verified',hj,octet_length(jpg));
  m:=auditar_sst.r2_shadow_receipt_v1(c,'photo',NULL,photo,finding,NULL,'recover',NULL,NULL);
  IF m->>'verified' IS DISTINCT FROM 'true' OR m->>'sha256' IS DISTINCT FROM hj THEN RAISE EXCEPTION 'external photo recovery failed'; END IF;
  RESET ROLE;
  IF (SELECT count(*) FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c)<>3 THEN RAISE EXCEPTION 'duplicate receipts'; END IF;
  UPDATE auditar_sst.device_records SET deleted=true,payload=NULL WHERE company_id=c AND record_id=r::text;
  SET LOCAL ROLE auditar_sst_api;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'ronda',rec,asset,NULL,'photo','recover',NULL,NULL); RAISE EXCEPTION 'deleted Ronda accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  UPDATE auditar_sst.memberships SET active=false WHERE company_id=c AND identity_id=a;
  SET LOCAL ROLE auditar_sst_api;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'report',NULL,report,NULL,NULL,'recover',NULL,NULL); RAISE EXCEPTION 'revoked report accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'photo',NULL,photo,finding,NULL,'recover',NULL,NULL); RAISE EXCEPTION 'revoked photo accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  RAISE EXCEPTION USING ERRCODE='ZQ004',MESSAGE='QA passed; rollback';
 EXCEPTION WHEN SQLSTATE 'ZQ004' THEN NULL; END;
 IF EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id IN(c,other)) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=a) OR EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c) OR has_function_privilege('auditar_sst_api','auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'rollback failed'; END IF;
END $qa$;
