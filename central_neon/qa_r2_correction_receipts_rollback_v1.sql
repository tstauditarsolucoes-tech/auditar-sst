-- Validate correction photos through original database procedures; rollback every fixture and grant.
DO $qa$
DECLARE c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); i uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); cid uuid;
 sa text:='qa-r2-correction-staff-'||a; sb text:='qa-r2-correction-client-'||b;
 bef bytea:=decode('ffd8ff0000000000000000000000ffd9','hex'); aft bytea:=decode('ffd8ff0100000000000000000000ffd9','hex'); h1 text:=encode(sha256(bef),'hex'); h2 text:=encode(sha256(aft),'hex'); p jsonb; m jsonb; k text; h text; n int;
BEGIN
 IF current_setting('neon.branch_id',true) IS DISTINCT FROM 'br-still-shape-bekdrile' THEN RAISE EXCEPTION 'isolated QA branch required'; END IF;
 BEGIN
  INSERT INTO auditar_sst.companies(id,name) VALUES(c,'QA R2 correction rollback');
  INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES(a,sa,'QA synthetic staff'),(b,sb,'QA synthetic client');
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role) VALUES(c,a,'technician'),(c,b,'client');
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(a,sa,'tecnico',true,false,jsonb_build_array(c),'{}'),(b,sb,'cliente',true,false,jsonb_build_array(c),'{"naoConformidades":true,"enviarEvidencia":true}');
  INSERT INTO auditar_sst.inspections(company_id,id,title,inspected_at,author_id,status) VALUES(c,i,'QA synthetic inspection',now(),a,'published');
  INSERT INTO auditar_sst.findings(company_id,id,inspection_id,title,description,priority) VALUES(c,f,i,'QA synthetic finding','QA only','medium');
  GRANT EXECUTE ON FUNCTION auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer) TO auditar_sst_api;
  SET LOCAL ROLE auditar_sst_api;
  PERFORM set_config('auditar.subject',sb,true);
  p:=jsonb_build_object('operationId',op,'description','QA correction','before',replace(encode(bef,'base64'),E'\n',''),'after',replace(encode(aft,'base64'),E'\n',''),'confirmed',true,'reviewedForPrivacy',true);
  m:=auditar_sst.finding_correction_evidence_v1(c,f,'submit',p);
  cid:=(m->>'correctionId')::uuid;
  IF cid IS NULL OR m->>'submissionStatus' IS DISTINCT FROM 'submitted' THEN RAISE EXCEPTION 'original submit failed'; END IF;
  m:=auditar_sst.finding_correction_evidence_v1(c,f,'submit',p);
  IF m->>'correctionId' IS DISTINCT FROM cid::text THEN RAISE EXCEPTION 'duplicate correction'; END IF;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,'before','metadata',NULL,NULL); RAISE EXCEPTION 'client R2 metadata exposed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('auditar.subject',sa,true);
  FOREACH k IN ARRAY ARRAY['before','after'] LOOP
   h:=CASE WHEN k='before' THEN h1 ELSE h2 END;
   n:=CASE WHEN k='before' THEN octet_length(bef) ELSE octet_length(aft) END;
   m:=auditar_sst.finding_correction_evidence_v1(c,f,'photo',jsonb_build_object('correctionId',cid,'kind',k));
   IF m->>'sha256' IS DISTINCT FROM h THEN RAISE EXCEPTION 'original photo mismatch'; END IF;
   BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,k,'recover',NULL,NULL); RAISE EXCEPTION 'unverified correction accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
   FOR j IN 1..2 LOOP
    PERFORM auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,k,'reserve',h,n);
   END LOOP;
   PERFORM auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,k,'record_verified',h,n);
   m:=auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,k,'recover',NULL,NULL);
   IF m->>'verified' IS DISTINCT FROM 'true' OR m->>'sha256' IS DISTINCT FROM h OR m->>'kind' IS DISTINCT FROM k OR m->>'mime' IS DISTINCT FROM 'image/jpeg' THEN RAISE EXCEPTION 'correction receipt mismatch'; END IF;
  END LOOP;
  m:=auditar_sst.review_correction(c,cid,'approved','QA only',gen_random_uuid(),h1);
  IF m->>'finding_status' IS DISTINCT FROM 'resolved' THEN RAISE EXCEPTION 'original review failed'; END IF;
  m:=auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,'after','recover',NULL,NULL);
  IF m->>'verified' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'approved recovery failed'; END IF;
  PERFORM set_config('auditar.subject',sb,true);
  m:=auditar_sst.finding_correction_evidence_v1(c,f,'photo',jsonb_build_object('correctionId',cid,'kind','after'));
  IF m->>'sha256' IS DISTINCT FROM h2 THEN RAISE EXCEPTION 'original client read changed'; END IF;
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,'after','recover',NULL,NULL); RAISE EXCEPTION 'client R2 access accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  IF (SELECT count(*) FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c)<>2 OR (SELECT count(*) FROM auditar_sst.corrections WHERE company_id=c)<>1 THEN RAISE EXCEPTION 'duplicate receipts/corrections'; END IF;
  UPDATE auditar_sst.findings SET status='archived' WHERE company_id=c AND id=f;
  SET LOCAL ROLE auditar_sst_api;
  PERFORM set_config('auditar.subject',sa,true);
  BEGIN PERFORM auditar_sst.r2_shadow_receipt_v1(c,'correction',NULL,cid,f,'after','recover',NULL,NULL); RAISE EXCEPTION 'archived correction accepted'; EXCEPTION WHEN no_data_found THEN NULL; END;
  RESET ROLE;
  RAISE EXCEPTION USING ERRCODE='ZQ006',MESSAGE='QA passed; rollback';
 EXCEPTION WHEN SQLSTATE 'ZQ006' THEN NULL; END;
 IF EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN (a,b)) OR EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c) OR has_function_privilege('auditar_sst_api','auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer)','EXECUTE') THEN RAISE EXCEPTION 'rollback failed'; END IF;
END $qa$;
