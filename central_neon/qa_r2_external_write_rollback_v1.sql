-- Validate original upload/publish procedures and R2 receipts, with no persistent fixtures.
DO $qa$
DECLARE c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); rid uuid:=gen_random_uuid(); fid uuid; aid uuid:=gen_random_uuid();
 sub text:='qa-r2-external-write-'||a; pdf bytea:=convert_to('%PDF-1.4 synthetic external write','UTF8'); jpg bytea:=decode('ffd8ff0000000000000000000000ffd9','hex'); hd text:=encode(sha256(pdf),'hex'); hj text:=encode(sha256(jpg),'hex'); p jsonb; q jsonb; review jsonb; m jsonb;
BEGIN
 BEGIN
  INSERT INTO auditar_sst.companies(id,name) VALUES(c,'QA R2 external write');
  INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES(a,sub,'QA synthetic');
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role) VALUES(c,a,'technician');
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(a,sub,'tecnico',true,false,jsonb_build_array(c),'{}');
  PERFORM set_config('auditar.subject',sub,true);
  GRANT EXECUTE ON FUNCTION auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer) TO auditar_sst_api;
  SET LOCAL ROLE auditar_sst_api;
  p:=jsonb_build_object('filename','qa.pdf','base64',replace(encode(pdf,'base64'),E'\n',''));
  FOR i IN 1..2 LOOP
   m:=auditar_sst.external_report_v1(c,rid,'upload',p);
   IF m->>'id' IS DISTINCT FROM rid::text OR m->>'sha256' IS DISTINCT FROM hd OR m->>'status' IS DISTINCT FROM 'draft' THEN RAISE EXCEPTION 'invalid original report acknowledgement'; END IF;
   PERFORM auditar_sst.r2_shadow_receipt_v1(c,'report',NULL,rid,NULL,NULL,'reserve',hd,octet_length(pdf));
  END LOOP;
  BEGIN PERFORM auditar_sst.external_report_v1(c,rid,'upload',p||jsonb_build_object('filename','other.pdf')); RAISE EXCEPTION 'changed report accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
  PERFORM auditar_sst.r2_shadow_receipt_v1(c,'report',NULL,rid,NULL,NULL,'record_verified',hd,octet_length(pdf));
  review:=jsonb_build_object('sha256',hd,'title','QA report','site','QA site','inspectedAt','2026-12-09T20:00:00-03:00','reviewedForPrivacy',true,'confirmed',true,'findings',jsonb_build_array(jsonb_build_object('title','QA finding','description','Synthetic only','recommendation','QA only','classification','medium','sourcePage',1)));
  m:=auditar_sst.external_report_v1(c,rid,'publish',review);
  IF m->>'status' IS DISTINCT FROM 'published' THEN RAISE EXCEPTION 'publication failed'; END IF;
  m:=auditar_sst.external_report_v1(c,rid,'upload',p);
  IF m->>'status' IS DISTINCT FROM 'published' OR m->>'sha256' IS DISTINCT FROM hd THEN RAISE EXCEPTION 'published retry failed'; END IF;
  m:=auditar_sst.r2_shadow_receipt_v1(c,'report',NULL,rid,NULL,NULL,'recover',NULL,NULL);
  IF m->>'verified' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'published receipt failed'; END IF;
  m:=auditar_sst.external_report_findings_v1(c,rid);
  fid:=(m->'items'->0->>'id')::uuid;
  IF fid IS NULL THEN RAISE EXCEPTION 'finding absent'; END IF;
  q:=jsonb_build_object('base64',replace(encode(jpg,'base64'),E'\n',''),'sourcePage',1,'confirmedSource',true,'reviewedForPrivacy',true);
  FOR i IN 1..2 LOOP
   m:=auditar_sst.external_finding_photo_v1(c,fid,aid,'upload',q);
   IF m->>'sha256' IS DISTINCT FROM hj OR m->>'shared' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'photo acknowledgement invalid'; END IF;
   PERFORM auditar_sst.r2_shadow_receipt_v1(c,'photo',NULL,aid,fid,NULL,'reserve',hj,octet_length(jpg));
  END LOOP;
  BEGIN PERFORM auditar_sst.external_finding_photo_v1(c,fid,aid,'upload',q||jsonb_build_object('sourcePage',2)); RAISE EXCEPTION 'changed photo accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
  PERFORM auditar_sst.r2_shadow_receipt_v1(c,'photo',NULL,aid,fid,NULL,'record_verified',hj,octet_length(jpg));
  m:=auditar_sst.r2_shadow_receipt_v1(c,'photo',NULL,aid,fid,NULL,'recover',NULL,NULL);
  IF m->>'verified' IS DISTINCT FROM 'true' OR m->>'sha256' IS DISTINCT FROM hj THEN RAISE EXCEPTION 'photo receipt invalid'; END IF;
  RESET ROLE;
  IF (SELECT count(*) FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c)<>2 OR (SELECT count(*) FROM auditar_sst.external_reports_v1 WHERE company_id=c)<>1 OR (SELECT count(*) FROM auditar_sst.external_finding_photos_v1 WHERE company_id=c)<>1 THEN RAISE EXCEPTION 'duplicate records or receipts'; END IF;
  RAISE EXCEPTION USING ERRCODE='ZQ005',MESSAGE='QA passed; rollback';
 EXCEPTION WHEN SQLSTATE 'ZQ005' THEN NULL; END;
 IF EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=a) OR EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c) OR has_function_privilege('auditar_sst_api','auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'rollback failed'; END IF;
END $qa$;
