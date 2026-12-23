\set ON_ERROR_STOP on
BEGIN;
SET LOCAL qa.actor='cccccccc-cccc-4ccc-accc-cccccccccccc';
SET LOCAL ROLE auditar_sst_api;
DO $test$
DECLARE c uuid:='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'; other uuid:='bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb';
 i uuid:='11111111-1111-4111-8111-111111111111'; draft uuid:='22222222-2222-4222-8222-222222222222';
 p uuid:='44444444-4444-4444-8444-444444444444'; f uuid:='55555555-5555-4555-8555-555555555555';
 ph text:=encode(sha256(convert_to('%PDF-1.4 QA synthetic report','UTF8')),'hex');
 fh text:=encode(sha256(decode('ffd8ffe00102ffd9','hex')),'hex');
 r jsonb;
BEGIN
 IF jsonb_array_length(auditar_sst.portal_media_v1(c,i,'list')->'items')<>0 THEN RAISE EXCEPTION 'not private by default'; END IF;
 r:=auditar_sst.original_publication_media_v1(c,NULL,'final',NULL,NULL,'list',NULL);
 IF r->>'inspectionId' IS DISTINCT FROM i::text OR jsonb_array_length(r->'items')<>0 THEN RAISE EXCEPTION 'initial staff list wrong'; END IF;
 r:=auditar_sst.original_publication_media_v1(c,NULL,'absent',NULL,NULL,'list',NULL);
 IF r->>'inspectionId' IS NOT NULL OR jsonb_array_length(r->'items')<>0 THEN RAISE EXCEPTION 'absent list wrong'; END IF;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(other,NULL,'final',NULL,NULL,'list',NULL);
  RAISE EXCEPTION 'cross-company list accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(other,i,'final','pdf',p,'share',ph);
  RAISE EXCEPTION 'cross-company share accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(c,draft,'draft','pdf','77777777-7777-4777-8777-777777777777','share',ph);
  RAISE EXCEPTION 'non-finalized share accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(c,i,'draft','pdf',p,'share',ph);
  RAISE EXCEPTION 'wrong source accepted';
 EXCEPTION WHEN no_data_found THEN NULL; END;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(c,i,'final','signature','66666666-6666-4666-8666-666666666666','share',ph);
  RAISE EXCEPTION 'raw signature accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(c,i,'final','pdf','88888888-8888-4888-8888-888888888888','share',ph);
  RAISE EXCEPTION 'missing verified receipt accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(c,i,'final','pdf',p,'share',repeat('0',64));
  RAISE EXCEPTION 'wrong checksum accepted';
 EXCEPTION WHEN check_violation THEN NULL; END;
 r:=auditar_sst.original_publication_media_v1(c,i,'final','pdf',p,'share',ph);
 IF r->>'shared' IS DISTINCT FROM 'true' OR r->>'changed' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'pdf share failed'; END IF;
 r:=auditar_sst.original_publication_media_v1(c,i,'final','pdf',p,'share',ph);
 IF r->>'changed' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'duplicate link'; END IF;
 r:=auditar_sst.original_publication_media_v1(c,i,'final','photo',f,'share',fh);
 IF r->>'shared' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'photo share failed'; END IF;
 r:=auditar_sst.original_publication_media_v1(c,NULL,'final',NULL,NULL,'list',NULL);
 IF jsonb_array_length(r->'items')<>2 OR r->>'inspectionId' IS DISTINCT FROM i::text OR EXISTS(SELECT 1 FROM jsonb_array_elements(r->'items') x WHERE x->>'sharedAt' IS NULL OR x?'base64' OR x?'privatePath') THEN RAISE EXCEPTION 'staff list after share wrong'; END IF;
 PERFORM set_config('qa.actor','dddddddd-dddd-4ddd-addd-dddddddddddd',true);
 IF jsonb_array_length(auditar_sst.portal_media_v1(c,i,'list')->'items')<>2 THEN RAISE EXCEPTION 'client list missing'; END IF;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(c,NULL,'final',NULL,NULL,'list',NULL);
  RAISE EXCEPTION 'client staff list accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 r:=auditar_sst.portal_media_v1(c,i,'get','pdf',p);
 IF decode(r->>'base64','base64') IS DISTINCT FROM convert_to('%PDF-1.4 QA synthetic report','UTF8') THEN RAISE EXCEPTION 'pdf bytes changed'; END IF;
 r:=auditar_sst.portal_media_v1(c,i,'get','photo',f);
 IF decode(r->>'base64','base64') IS DISTINCT FROM decode('ffd8ffe00102ffd9','hex') THEN RAISE EXCEPTION 'photo bytes changed'; END IF;
 BEGIN
  PERFORM auditar_sst.original_publication_media_v1(c,i,'final','pdf',p,'unshare',NULL);
  RAISE EXCEPTION 'client writes accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('qa.actor','eeeeeeee-eeee-4eee-aeee-eeeeeeeeeeee',true);
 BEGIN
  PERFORM auditar_sst.portal_media_v1(c,i,'get','pdf',p);
  RAISE EXCEPTION 'cross-company download accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('qa.actor','cccccccc-cccc-4ccc-accc-cccccccccccc',true);
 r:=auditar_sst.original_publication_media_v1(c,i,'final','pdf',p,'unshare',NULL);
 IF r->>'shared' IS DISTINCT FROM 'false' OR r->>'changed' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'unshare failed'; END IF;
 r:=auditar_sst.original_publication_media_v1(c,NULL,'final',NULL,NULL,'list',NULL);
 IF jsonb_array_length(r->'items')<>1 OR r->'items'->0->>'assetId' IS DISTINCT FROM f::text THEN RAISE EXCEPTION 'staff list after withdrawal wrong'; END IF;
 PERFORM set_config('qa.actor','dddddddd-dddd-4ddd-addd-dddddddddddd',true);
 BEGIN
  PERFORM auditar_sst.portal_media_v1(c,i,'get','pdf',p);
  RAISE EXCEPTION 'revoked PDF visible';
 EXCEPTION WHEN no_data_found THEN NULL; END;
END $test$;
RESET ROLE;
DO $test$
BEGIN
 IF (SELECT count(*) FROM auditar_sst.portal_media_links_v1)<>1 OR (SELECT count(*) FROM auditar_sst.audit_events)<>3 THEN RAISE EXCEPTION 'unexpected link or audit count'; END IF;
 IF has_table_privilege('auditar_sst_api','auditar_sst.portal_media_links_v1','SELECT,INSERT,UPDATE,DELETE') OR has_function_privilege('public','auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text)','EXECUTE') THEN RAISE EXCEPTION 'excess privileges'; END IF;
END $test$;
ROLLBACK;
