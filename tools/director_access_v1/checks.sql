\set ON_ERROR_STOP on
\ir ../../central_neon/migrations/20261229-original-director-access.sql
SET ROLE auditar_sst_api;
SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false);
SELECT auditar_sst.original_director_v1('save','{"email":"diretor@example.invalid","name":"Diretor QA","unitIds":["aaaaaaaa-0000-4000-8000-000000000001"]}');
SELECT set_config('auditar.subject','',false);
DO $$BEGIN
 IF auditar_sst.original_director_v1('pending','{"email":"diretor@example.invalid"}')->>'available'<>'true' THEN RAISE EXCEPTION 'pending denied'; END IF;
 BEGIN PERFORM auditar_sst.original_director_v1('catalog','{}');RAISE EXCEPTION 'anonymous access';EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END$$;
RESET ROLE;
INSERT INTO neon_auth.session("userId","expiresAt") VALUES('99999999-9999-4999-8999-999999999999',now()+interval '1 hour');
SET ROLE auditar_sst_api;
SELECT set_config('auditar.subject','99999999-9999-4999-8999-999999999999',false);
DO $$BEGIN
 BEGIN PERFORM auditar_sst.original_director_v1('accept','{}');RAISE EXCEPTION 'open provider session accepted';EXCEPTION WHEN check_violation THEN NULL; END;
END$$;
RESET ROLE;
DELETE FROM neon_auth.session;
SET ROLE auditar_sst_api;
SELECT auditar_sst.original_director_v1('accept','{}');
DO $$DECLARE r jsonb; h text:=repeat('a',64); BEGIN
 BEGIN PERFORM auditar_sst.original_director_v1('catalog','{}');RAISE EXCEPTION 'read without bearer';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM auditar_sst.original_director_v1('issue',jsonb_build_object('hash',h));
 BEGIN PERFORM auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('b',64)));RAISE EXCEPTION 'wrong bearer';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 r:=auditar_sst.original_director_v1('catalog','{}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)));
 IF jsonb_array_length(r->'groups')<>1 OR jsonb_array_length(r->'units')<>1 OR r->'units'->0->>'id'<>'aaaaaaaa-0000-4000-8000-000000000001' THEN RAISE EXCEPTION 'scope widened';END IF;
 IF jsonb_array_length(r->'visits')<>1 OR r->'visits'->0->>'id'<>'04000000-0000-4000-8000-000000000001' OR r->'visits'->0 ? 'secret' OR r->'visits'->0->>'hasPdf'<>'true' THEN RAISE EXCEPTION 'manual scope leaked';END IF;
 IF jsonb_array_length(r->'actions')<>2 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'actions') x WHERE x->>'id'='04000000-0000-4000-8000-000000000004' AND x->>'hasPhoto'='true') OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'actions') x WHERE x->>'id'='04000000-0000-4000-8000-000000000005' AND x->>'hasPhoto'='false') THEN RAISE EXCEPTION 'manual evidence visibility';END IF;
 r:=auditar_sst.original_director_v1('manual_file',jsonb_build_object('sessionHash',h,'kind','evidence','id','aaaaaaaa-0000-4000-8000-000000000001','recordId','04000000-0000-4000-8000-000000000004'));
 IF r->>'mediaId'<>'05000000-0000-4000-8000-000000000004' THEN RAISE EXCEPTION 'approved evidence unavailable';END IF;
 BEGIN PERFORM auditar_sst.original_director_v1('manual_file',jsonb_build_object('sessionHash',h,'kind','evidence','id','aaaaaaaa-0000-4000-8000-000000000001','recordId','04000000-0000-4000-8000-000000000005'));RAISE EXCEPTION 'pending evidence leaked';EXCEPTION WHEN no_data_found THEN NULL;END;
 r:=auditar_sst.original_director_v1('manual_file',jsonb_build_object('sessionHash',h,'kind','report','id','aaaaaaaa-0000-4000-8000-000000000001','recordId','04000000-0000-4000-8000-000000000001'));
 IF r->>'mediaId'<>'05000000-0000-4000-8000-000000000001' THEN RAISE EXCEPTION 'published manual media unavailable';END IF;
 BEGIN PERFORM auditar_sst.original_director_v1('manual_file',jsonb_build_object('sessionHash',h,'kind','report','id','aaaaaaaa-0000-4000-8000-000000000001','recordId','04000000-0000-4000-8000-000000000002'));RAISE EXCEPTION 'draft media';EXCEPTION WHEN no_data_found THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_director_v1('manual_file',jsonb_build_object('sessionHash',h,'kind','report','id','aaaaaaaa-0000-4000-8000-000000000001','recordId','04000000-0000-4000-8000-000000000003'));RAISE EXCEPTION 'other manual media';EXCEPTION WHEN no_data_found THEN NULL;END;
 r:=auditar_sst.original_director_v1('unit','{"id":"aaaaaaaa-0000-4000-8000-000000000001"}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)));
 IF jsonb_array_length(r->'companies'->0->'inspections')<>1 OR jsonb_array_length(r->'companies'->0->'nonConformities')<>1 THEN RAISE EXCEPTION 'draft leaked';END IF;
 BEGIN PERFORM auditar_sst.original_director_v1('unit','{"id":"bbbbbbbb-0000-4000-8000-000000000002"}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)));RAISE EXCEPTION 'cross unit';EXCEPTION WHEN no_data_found THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_director_v1('rollup','{"id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)));RAISE EXCEPTION 'cross group';EXCEPTION WHEN no_data_found THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_director_v1('list','{}');RAISE EXCEPTION 'director admin action';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 r:=auditar_sst.original_director_v1('media_list','{"id":"aaaaaaaa-0000-4000-8000-000000000001","kind":"pdf"}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)));
 IF jsonb_array_length(r->'items')<>1 OR r->'items'->0->>'fileId'<>'02000000-0000-4000-8000-000000000001' OR r->'items'->0 ? 'base64' THEN RAISE EXCEPTION 'bad media list';END IF;
 r:=auditar_sst.original_director_v1('media_file','{"id":"aaaaaaaa-0000-4000-8000-000000000001","kind":"pdf","inspectionId":"01000000-0000-4000-8000-000000000001","fileId":"02000000-0000-4000-8000-000000000003"}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)));
 IF jsonb_array_length(r->'items')<>0 THEN RAISE EXCEPTION 'unshared asset';END IF;

 IF auditar_sst.original_director_v1('resolve',jsonb_build_object('hash',h))->>'subject'<>'99999999-9999-4999-8999-999999999999' THEN RAISE EXCEPTION 'invalid session';END IF;
END$$;
RESET ROLE;
DO $$BEGIN
 IF EXISTS(SELECT 1 FROM auditar_sst.identities i JOIN auditar_sst.memberships m ON m.identity_id=i.id WHERE i.auth_subject='99999999-9999-4999-8999-999999999999')
 OR EXISTS(SELECT 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id WHERE i.auth_subject='99999999-9999-4999-8999-999999999999') THEN RAISE EXCEPTION 'legacy role granted';END IF;
 IF has_table_privilege('auditar_sst_api','auditar_sst.original_director_access_v1','SELECT') OR has_table_privilege('auditar_sst_api','auditar_sst.original_director_sessions_v1','SELECT') THEN RAISE EXCEPTION 'private table exposed'; END IF;
END$$;
INSERT INTO auditar_sst.original_panel_archive_v1 VALUES('11111111-1111-4111-8111-111111111111',true);
SET ROLE auditar_sst_api;
DO $$BEGIN
 IF jsonb_array_length(auditar_sst.original_director_v1('catalog','{}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)))->'units')<>0 THEN RAISE EXCEPTION 'archived leaked';END IF;
END$$;
RESET ROLE;
DELETE FROM auditar_sst.original_panel_archive_v1;
UPDATE auditar_sst.business_units SET company_id='22222222-2222-4222-8222-222222222222' WHERE id='aaaaaaaa-0000-4000-8000-000000000001';
SET ROLE auditar_sst_api;
DO $$BEGIN
 IF jsonb_array_length(auditar_sst.original_director_v1('catalog','{}'::jsonb||jsonb_build_object('sessionHash',repeat('a',64)))->'units')<>0 THEN RAISE EXCEPTION 'relinked unit inherited';END IF;
END$$;
RESET ROLE;
UPDATE auditar_sst.business_units SET company_id='11111111-1111-4111-8111-111111111111' WHERE id='aaaaaaaa-0000-4000-8000-000000000001';
SET ROLE auditar_sst_api;
SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false);
DO $$DECLARE r jsonb; h text:=repeat('a',64); BEGIN
 r:=auditar_sst.original_director_v1('list','{}');
 PERFORM auditar_sst.original_director_v1('cancel',jsonb_build_object('id',r->'items'->0->>'id'));
 IF auditar_sst.original_director_v1('resolve',jsonb_build_object('hash',h))->>'ok'<>'false' THEN RAISE EXCEPTION 'revoked bearer resolved';END IF;
END$$;
SELECT set_config('auditar.subject','99999999-9999-4999-8999-999999999999',false);
DO $$BEGIN
 BEGIN PERFORM auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('a',64)));RAISE EXCEPTION 'revoked read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END$$;
RESET ROLE;
\ir ../../central_neon/migrations/20261229-original-director-access-rollback.sql
DO $$BEGIN
 IF to_regprocedure('auditar_sst.original_director_v1(text,jsonb)') IS NOT NULL OR (SELECT count(*) FROM auditar_sst.original_director_access_v1)<>1 THEN RAISE EXCEPTION 'unsafe rollback';END IF;
END$$;

\ir ../../central_neon/migrations/20261229-original-director-access.sql
DO $$BEGIN
 IF to_regprocedure('auditar_sst.original_director_v1(text,jsonb)') IS NULL OR (SELECT count(*) FROM auditar_sst.original_director_sessions_v1)<>0 THEN RAISE EXCEPTION 'unsafe reapply';END IF;
END$$;
