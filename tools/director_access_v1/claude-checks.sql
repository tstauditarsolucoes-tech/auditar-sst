\set ON_ERROR_STOP on
-- Extra negative cases added by Claude at integration (29/12/2026).
-- Run after stub.sql on a fresh disposable PostgreSQL 16 database.
\ir ../../central_neon/migrations/20261229-original-director-access.sql
-- Fixtures: company D outside the ADM scope with its own unit, and an e-mail
-- that already has an account.
INSERT INTO auditar_sst.business_groups(id,name,active) VALUES('dddddddd-dddd-4ddd-8ddd-dddddddddddd','QA D',true);
INSERT INTO auditar_sst.business_units(id,group_id,company_id,cnpj,name,active)
 VALUES('dddddddd-0000-4000-8000-000000000004','dddddddd-dddd-4ddd-8ddd-dddddddddddd','44444444-4444-4444-8444-444444444444','44444444444444','QA D',true);
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES('88888888-8888-4888-8888-888888888888','Conta existente','existente@example.invalid',true,false);
INSERT INTO auditar_sst.identities(auth_subject,display_name) VALUES('88888888-8888-4888-8888-888888888888','Conta existente');
SET ROLE auditar_sst_api;
DO $$
DECLARE s text;
BEGIN
 -- 1. Only a global ADM manages access: anonymous, client, technician and limited ADM are refused.
 FOREACH s IN ARRAY ARRAY['','qa-client','qa-tech','qa-admin-limited'] LOOP
  PERFORM set_config('auditar.subject',s,true);
  BEGIN PERFORM auditar_sst.original_director_v1('list','{}');RAISE EXCEPTION 'list allowed for %',s;EXCEPTION WHEN insufficient_privilege THEN NULL;END;
  BEGIN PERFORM auditar_sst.original_director_v1('save','{"email":"x1@example.invalid","name":"Diretor X","unitIds":["aaaaaaaa-0000-4000-8000-000000000001"]}');RAISE EXCEPTION 'save allowed for %',s;EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 END LOOP;
 PERFORM set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',true);
 -- 2. A unit of a company outside the ADM scope is refused.
 BEGIN PERFORM auditar_sst.original_director_v1('save','{"email":"x2@example.invalid","name":"Diretor X","unitIds":["dddddddd-0000-4000-8000-000000000004"]}');RAISE EXCEPTION 'out-of-scope unit granted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 -- 3. An e-mail that already has an account is refused.
 BEGIN PERFORM auditar_sst.original_director_v1('save','{"email":"existente@example.invalid","name":"Diretor X","unitIds":["aaaaaaaa-0000-4000-8000-000000000001"]}');RAISE EXCEPTION 'registered account invited';EXCEPTION WHEN unique_violation THEN NULL;END;
 -- Invitation used below: one linked unit of group A, one unlinked unit of group B.
 PERFORM auditar_sst.original_director_v1('save','{"email":"conflito@example.invalid","name":"Diretor C","unitIds":["aaaaaaaa-0000-4000-8000-000000000001","bbbbbbbb-0000-4000-8000-000000000003"]}');
END $$;
RESET ROLE;
-- 4. A pending client invitation for the same e-mail makes the director invitation unavailable.
INSERT INTO auditar_sst.original_client_invites_v1(email,status,expires_at) VALUES('conflito@example.invalid','pending',now()+interval '1 day');
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES('77777777-7777-4777-8777-777777777777','Diretor C','conflito@example.invalid',true,false);
INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES('qa-conflict','credential','77777777-7777-4777-8777-777777777777','synthetic-hash');
SET ROLE auditar_sst_api;
DO $$BEGIN
 PERFORM set_config('auditar.subject','',true);
 IF auditar_sst.original_director_v1('pending','{"email":"conflito@example.invalid"}')->>'available'<>'false' THEN RAISE EXCEPTION 'ambiguous invitation offered'; END IF;
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 BEGIN PERFORM auditar_sst.original_director_v1('accept','{}');RAISE EXCEPTION 'ambiguous invitation accepted';EXCEPTION WHEN unique_violation THEN NULL;END;
END$$;
RESET ROLE;
-- 4b. The same holds for a pending Minha CIPA invitation.
UPDATE auditar_sst.original_client_invites_v1 SET status='cancelled' WHERE email='conflito@example.invalid';
INSERT INTO auditar_sst.cipa_member_invites_v1(email,status,expires_at) VALUES('conflito@example.invalid','pending',now()+interval '1 day');
SET ROLE auditar_sst_api;
DO $$BEGIN
 PERFORM set_config('auditar.subject','',true);
 IF auditar_sst.original_director_v1('pending','{"email":"conflito@example.invalid"}')->>'available'<>'false' THEN RAISE EXCEPTION 'ambiguous CIPA invitation offered'; END IF;
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 BEGIN PERFORM auditar_sst.original_director_v1('accept','{}');RAISE EXCEPTION 'ambiguous CIPA invitation accepted';EXCEPTION WHEN unique_violation THEN NULL;END;
END$$;
RESET ROLE;
UPDATE auditar_sst.cipa_member_invites_v1 SET status='cancelled' WHERE email='conflito@example.invalid';
SET ROLE auditar_sst_api;
DO $$DECLARE i integer; BEGIN
 PERFORM set_config('auditar.subject','',true);
 IF auditar_sst.original_director_v1('pending','{"email":"conflito@example.invalid"}')->>'available'<>'true' THEN RAISE EXCEPTION 'invitation not offered'; END IF;
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 IF auditar_sst.original_director_v1('accept','{}')->>'accepted'<>'true' THEN RAISE EXCEPTION 'accept failed'; END IF;
 PERFORM set_config('auditar.subject','',true);
 IF auditar_sst.original_director_v1('pending','{"email":"conflito@example.invalid"}')->>'available'<>'false' THEN RAISE EXCEPTION 'accepted invitation offered again'; END IF;
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 -- 5. The e-mail typed at login must be the invited one.
 BEGIN PERFORM auditar_sst.original_director_v1('profile','{"email":"outro@example.invalid"}');RAISE EXCEPTION 'profile for another e-mail';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 IF auditar_sst.original_director_v1('profile','{"email":"conflito@example.invalid"}')->>'role'<>'grupo' THEN RAISE EXCEPTION 'profile denied'; END IF;
 -- 6. At most five open sessions.
 FOR i IN 1..5 LOOP PERFORM auditar_sst.original_director_v1('issue',jsonb_build_object('hash',repeat(i::text,64))); END LOOP;
 BEGIN PERFORM auditar_sst.original_director_v1('issue',jsonb_build_object('hash',repeat('6',64)));RAISE EXCEPTION 'sixth session';EXCEPTION WHEN program_limit_exceeded THEN NULL;END;
END$$;
RESET ROLE;
-- 7. Twelve-hour ceiling and idle expiry.
UPDATE auditar_sst.original_director_sessions_v1 SET created_at=now()-interval '13 hours',expires_at=now()+interval '10 minutes' WHERE token_hash=repeat('1',64);
UPDATE auditar_sst.original_director_sessions_v1 SET expires_at=now()-interval '1 second' WHERE token_hash=repeat('2',64);
SET ROLE auditar_sst_api;
DO $$BEGIN
 PERFORM set_config('auditar.subject','',true);
 IF auditar_sst.original_director_v1('resolve',jsonb_build_object('hash',repeat('1',64)))->>'ok'<>'false' THEN RAISE EXCEPTION '12h ceiling ignored'; END IF;
 IF auditar_sst.original_director_v1('resolve',jsonb_build_object('hash',repeat('2',64)))->>'ok'<>'false' THEN RAISE EXCEPTION 'idle session resolved'; END IF;
 IF auditar_sst.original_director_v1('resolve',jsonb_build_object('hash',repeat('3',64)))->>'subject'<>'77777777-7777-4777-8777-777777777777' THEN RAISE EXCEPTION 'valid session refused'; END IF;
END$$;
RESET ROLE;
-- 8. A director who later receives a company role, or whose account is banned, loses access.
INSERT INTO auditar_sst.memberships SELECT '11111111-1111-4111-8111-111111111111',id,'client',true FROM auditar_sst.identities WHERE auth_subject='77777777-7777-4777-8777-777777777777';
SET ROLE auditar_sst_api;
DO $$BEGIN
 PERFORM set_config('auditar.subject','',true);
 IF auditar_sst.original_director_v1('resolve',jsonb_build_object('hash',repeat('3',64)))->>'ok'<>'false' THEN RAISE EXCEPTION 'director with membership resolved'; END IF;
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 BEGIN PERFORM auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('4',64)));RAISE EXCEPTION 'director with membership read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END$$;
RESET ROLE;
DELETE FROM auditar_sst.memberships WHERE identity_id=(SELECT id FROM auditar_sst.identities WHERE auth_subject='77777777-7777-4777-8777-777777777777');
UPDATE neon_auth."user" SET banned=true WHERE id='77777777-7777-4777-8777-777777777777';
SET ROLE auditar_sst_api;
DO $$BEGIN
 PERFORM set_config('auditar.subject','',true);
 IF auditar_sst.original_director_v1('resolve',jsonb_build_object('hash',repeat('3',64)))->>'ok'<>'false' THEN RAISE EXCEPTION 'banned account resolved'; END IF;
END$$;
RESET ROLE;
UPDATE neon_auth."user" SET banned=false WHERE id='77777777-7777-4777-8777-777777777777';
-- 9. The grant is pinned: a CNPJ change removes the unit; other groups and unlinked units stay closed.
UPDATE auditar_sst.business_units SET cnpj='99999999999999' WHERE id='aaaaaaaa-0000-4000-8000-000000000001';
SET ROLE auditar_sst_api;
DO $$DECLARE r jsonb; s jsonb:=jsonb_build_object('sessionHash',repeat('4',64)); BEGIN
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 r:=auditar_sst.original_director_v1('catalog',s);
 IF r->'units' @> '[{"id":"aaaaaaaa-0000-4000-8000-000000000001"}]' THEN RAISE EXCEPTION 'unit with new CNPJ still granted'; END IF;
 IF NOT r->'units' @> '[{"id":"bbbbbbbb-0000-4000-8000-000000000003"}]' THEN RAISE EXCEPTION 'unlinked unit missing'; END IF;
 BEGIN PERFORM auditar_sst.original_director_v1('unit','{"id":"aaaaaaaa-0000-4000-8000-000000000001"}'::jsonb||s);RAISE EXCEPTION 'unit read after CNPJ change';EXCEPTION WHEN no_data_found THEN NULL;END;
 IF auditar_sst.original_director_v1('unit','{"id":"bbbbbbbb-0000-4000-8000-000000000003"}'::jsonb||s)->>'linked'<>'false' THEN RAISE EXCEPTION 'unlinked unit returned data'; END IF;
 BEGIN PERFORM auditar_sst.original_director_v1('media_list','{"id":"bbbbbbbb-0000-4000-8000-000000000003","kind":"pdf"}'::jsonb||s);RAISE EXCEPTION 'media of unlinked unit';EXCEPTION WHEN no_data_found THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_director_v1('media_list','{"id":"bbbbbbbb-0000-4000-8000-000000000002","kind":"pdf"}'::jsonb||s);RAISE EXCEPTION 'media of ungranted unit';EXCEPTION WHEN no_data_found THEN NULL;END;
 r:=auditar_sst.original_director_v1('rollup','{"id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"}'::jsonb||s);
 IF jsonb_array_length(r->'units')<>1 OR r->'units'->0->>'unitId'<>'bbbbbbbb-0000-4000-8000-000000000003' THEN RAISE EXCEPTION 'rollup widened'; END IF;
END$$;
RESET ROLE;
UPDATE auditar_sst.business_units SET cnpj='11111111111111' WHERE id='aaaaaaaa-0000-4000-8000-000000000001';
UPDATE auditar_sst.business_groups SET active=false WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
SET ROLE auditar_sst_api;
DO $$BEGIN
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 IF auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('4',64)))->'units' @> '[{"id":"aaaaaaaa-0000-4000-8000-000000000001"}]' THEN RAISE EXCEPTION 'unit of inactive group granted'; END IF;
END$$;
RESET ROLE;
UPDATE auditar_sst.business_groups SET active=true WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
-- 11. Every read needs the caller's own live session: one older than 12 h,
-- an expired one, or another director's session is refused.
SET ROLE auditar_sst_api;
DO $$BEGIN
 PERFORM set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',true);
 PERFORM auditar_sst.original_director_v1('save','{"email":"diretor@example.invalid","name":"Diretor Dois","unitIds":["aaaaaaaa-0000-4000-8000-000000000001"]}');
 PERFORM set_config('auditar.subject','99999999-9999-4999-8999-999999999999',true);
 PERFORM auditar_sst.original_director_v1('accept','{}');
 PERFORM auditar_sst.original_director_v1('issue',jsonb_build_object('hash',repeat('c',64)));
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 BEGIN PERFORM auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('c',64)));RAISE EXCEPTION 'another director session accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('1',64)));RAISE EXCEPTION 'session older than 12 h read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('2',64)));RAISE EXCEPTION 'expired session read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 IF jsonb_typeof(auditar_sst.original_director_v1('catalog',jsonb_build_object('sessionHash',repeat('4',64)))->'units')<>'array' THEN RAISE EXCEPTION 'own live session refused'; END IF;
END$$;
RESET ROLE;
-- 12. A draft visit that already has a verified PDF (uploaded, not yet
-- published) is neither listed nor readable; the published one still is.
INSERT INTO auditar_sst.original_group_manual_media_v1(id,record_id,group_id,unit_id,kind,filename,mime,size_bytes,sha256,object_key,reserved_by,verified_at)
VALUES('05000000-0000-4000-8000-000000000002','04000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','report','rascunho.pdf','application/pdf',32,repeat('9',64),
 'groups/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/units/aaaaaaaa-0000-4000-8000-000000000001/manual/04000000-0000-4000-8000-000000000002/report/'||repeat('9',64)||'.pdf','00000000-0000-4000-8000-0000000000aa',now());
UPDATE auditar_sst.original_group_manual_records_v1 SET current_media_id='05000000-0000-4000-8000-000000000002' WHERE id='04000000-0000-4000-8000-000000000002';
SET ROLE auditar_sst_api;
DO $$DECLARE s jsonb:=jsonb_build_object('sessionHash',repeat('4',64)); BEGIN
 PERFORM set_config('auditar.subject','77777777-7777-4777-8777-777777777777',true);
 BEGIN PERFORM auditar_sst.original_director_v1('manual_file',s||'{"kind":"report","id":"aaaaaaaa-0000-4000-8000-000000000001","recordId":"04000000-0000-4000-8000-000000000002"}');RAISE EXCEPTION 'draft report with verified file readable';EXCEPTION WHEN no_data_found THEN NULL;END;
 IF auditar_sst.original_director_v1('manual_file',s||'{"kind":"report","id":"aaaaaaaa-0000-4000-8000-000000000001","recordId":"04000000-0000-4000-8000-000000000001"}')->>'mediaId'<>'05000000-0000-4000-8000-000000000001' THEN RAISE EXCEPTION 'published report refused'; END IF;
 IF auditar_sst.original_director_v1('catalog',s)->'visits' @> '[{"id":"04000000-0000-4000-8000-000000000002"}]' THEN RAISE EXCEPTION 'draft visit listed'; END IF;
END$$;
RESET ROLE;
-- 10. Grants: only the API executes the function; nobody reads the tables directly.
DO $$BEGIN
 IF has_function_privilege('public','auditar_sst.original_director_v1(text,jsonb)','EXECUTE') OR NOT has_function_privilege('auditar_sst_api','auditar_sst.original_director_v1(text,jsonb)','EXECUTE')
  OR NOT (SELECT prosecdef FROM pg_proc WHERE oid='auditar_sst.original_director_v1(text,jsonb)'::regprocedure)
  OR has_table_privilege('auditar_sst_api','auditar_sst.original_director_access_v1','SELECT,INSERT,UPDATE,DELETE')
  OR has_table_privilege('auditar_sst_api','auditar_sst.original_director_sessions_v1','SELECT,INSERT,UPDATE,DELETE')
  OR has_table_privilege('public','auditar_sst.original_director_access_v1','SELECT,INSERT,UPDATE,DELETE')
 THEN RAISE EXCEPTION 'grants not private'; END IF;
END$$;
SELECT 'claude-checks ok' AS result;
