\set ON_ERROR_STOP on
\ir ../../central_neon/migrations/20261228-original-admin-published-media.sql
-- A global ADM with no membership in company D or membership requirement in this function.
DELETE FROM auditar_sst.memberships WHERE company_id='11111111-1111-4111-8111-111111111111';
SET ROLE auditar_sst_api;
SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false);
DO $$
DECLARE r jsonb; a uuid:='11111111-1111-4111-8111-111111111111'; b uuid:='22222222-2222-4222-8222-222222222222';
 i uuid:='01000000-0000-4000-8000-000000000001'; id_ uuid; sub text;
BEGIN
 r:=auditar_sst.original_admin_published_media_v1(a,NULL,'list','pdf',NULL);
 IF jsonb_array_length(r->'items')<>1 OR r->'items'->0->>'fileId'<>'02000000-0000-4000-8000-000000000001'
   OR r->'items'->0 ? 'base64' THEN RAISE EXCEPTION 'PDF list incorrect'; END IF;
 r:=auditar_sst.original_admin_published_media_v1(a,NULL,'list','photo',NULL);
 IF jsonb_array_length(r->'items')<>1 OR r->'items'->0->>'fileId'<>'02000000-0000-4000-8000-000000000002' THEN RAISE EXCEPTION 'photo list incorrect'; END IF;
 r:=auditar_sst.original_admin_published_media_v1(a,i,'file','pdf','02000000-0000-4000-8000-000000000001');
 IF jsonb_array_length(r->'items')<>1 THEN RAISE EXCEPTION 'exact file missing'; END IF;
 FOREACH id_ IN ARRAY ARRAY['02000000-0000-4000-8000-000000000003'::uuid,'02000000-0000-4000-8000-000000000004'::uuid,'02000000-0000-4000-8000-000000000005'::uuid,'02000000-0000-4000-8000-000000000006'::uuid,'02000000-0000-4000-8000-000000000007'::uuid,'02000000-0000-4000-8000-000000000008'::uuid] LOOP
  IF jsonb_array_length(auditar_sst.original_admin_published_media_v1(a,i,'file','pdf',id_)->'items')<>0 THEN RAISE EXCEPTION 'unavailable file returned'; END IF;
 END LOOP;
 IF jsonb_array_length(auditar_sst.original_admin_published_media_v1(b,i,'file','pdf','02000000-0000-4000-8000-000000000001')->'items')<>0 THEN RAISE EXCEPTION 'cross company file returned'; END IF;
 IF jsonb_array_length(auditar_sst.original_admin_published_media_v1(a,'01000000-0000-4000-8000-000000000002','file','pdf','02000000-0000-4000-8000-000000000007')->'items')<>0 THEN RAISE EXCEPTION 'draft file returned'; END IF;
 BEGIN PERFORM auditar_sst.original_admin_published_media_v1(a,NULL,'list','signature',NULL);RAISE EXCEPTION 'signature returned';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 FOREACH sub IN ARRAY ARRAY['qa-client','qa-tech','qa-admin-limited','nonexistent'] LOOP
  PERFORM set_config('auditar.subject',sub,false);
  BEGIN PERFORM auditar_sst.original_admin_published_media_v1(a,NULL,'list','pdf',NULL);RAISE EXCEPTION 'unauthorized role';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 END LOOP;
END $$;
RESET ROLE;
INSERT INTO auditar_sst.fixture_archived VALUES('11111111-1111-4111-8111-111111111111');
SET ROLE auditar_sst_api;
SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false);
DO $$BEGIN
 BEGIN PERFORM auditar_sst.original_admin_published_media_v1('11111111-1111-4111-8111-111111111111',NULL,'list','pdf',NULL);RAISE EXCEPTION 'archived data returned';EXCEPTION WHEN insufficient_privilege OR no_data_found THEN NULL;END;
END$$;
RESET ROLE;
DELETE FROM auditar_sst.fixture_archived;
DELETE FROM auditar_sst.portal_media_links_v1 WHERE asset_id='02000000-0000-4000-8000-000000000001';
SET ROLE auditar_sst_api;
DO $$BEGIN
 IF jsonb_array_length(auditar_sst.original_admin_published_media_v1('11111111-1111-4111-8111-111111111111',NULL,'list','pdf',NULL)->'items')<>0 THEN RAISE EXCEPTION 'unshared file returned'; END IF;
END$$;
RESET ROLE;
DO $$BEGIN
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid='auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)'::regprocedure AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'PUBLIC grant'; END IF;
END$$;
\ir ../../central_neon/migrations/20261228-original-admin-published-media-rollback.sql
DO $$BEGIN
 IF to_regprocedure('auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid)') IS NOT NULL THEN RAISE EXCEPTION 'rollback failed';END IF;
 IF (SELECT count(*) FROM auditar_sst.private_media_pilot_v1)<>8 THEN RAISE EXCEPTION 'rollback changed assets'; END IF;
END$$;
