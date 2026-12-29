-- Claude's review checks for the client invitation conflict migration.
-- Run after stub.sql (and, for the QA state, after the 20261229 CIPA lifecycle
-- migration) in a disposable local PostgreSQL database. No external calls.
\set ON_ERROR_STOP on
\ir ../../central_neon/migrations/20261229-client-invite-conflicts.sql
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set A '11111111-1111-4111-8111-111111111111'
\set D '44444444-4444-4444-8444-444444444444'
CREATE FUNCTION pg_temp.ok(v boolean,label text) RETURNS void LANGUAGE plpgsql AS $$BEGIN IF v IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END$$;
CREATE FUNCTION pg_temp.expect(q text,code text) RETURNS void LANGUAGE plpgsql AS $$BEGIN
 BEGIN EXECUTE q; EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got %: %',code,SQLSTATE,SQLERRM; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,q;
END$$;
CREATE FUNCTION pg_temp.as_(s text) RETURNS void LANGUAGE sql AS $$SELECT set_config('auditar.subject',s,false)$$;
CREATE FUNCTION pg_temp.cl(e text,company uuid DEFAULT '11111111-1111-4111-8111-111111111111',old_id uuid DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
 SELECT auditar_sst.original_client_invite_v1('save',old_id,jsonb_build_object('email',e,'name','Cliente fictício','companyId',company,'active',true,
  'permissions','{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":false,"tratativas":false}'::jsonb))$$;
CREATE FUNCTION pg_temp.pending(e text) RETURNS text LANGUAGE sql AS $$SELECT auditar_sst.original_client_invite_v1('pending',NULL,jsonb_build_object('email',e))->>'available'$$;
-- Raw rows stand for invitations made earlier by the CIPA or director functions.
CREATE FUNCTION pg_temp.ci_raw(e text,w text,exp timestamptz) RETURNS void LANGUAGE sql AS $$
 INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,requested_by,expires_at)
 VALUES('11111111-1111-4111-8111-111111111111','5a000000-0000-4000-8000-000000000001',e,w,'Titular','Empregados','00000000-0000-4000-8000-0000000000d1',exp)$$;
CREATE FUNCTION pg_temp.di_raw(e text,exp timestamptz) RETURNS void LANGUAGE sql AS $$
 INSERT INTO auditar_sst.original_director_access_v1(email,display_name,scope,status,created_by,expires_at)
 VALUES(e,'Diretor fictício','["u"]','pending','00000000-0000-4000-8000-0000000000aa',exp)$$;
CREATE FUNCTION pg_temp.provider(id uuid,e text) RETURNS void LANGUAGE sql AS $$
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(id,'Pessoa fictícia',e,true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES('qa-'||id,'credential',id,'synthetic-non-secret')$$;

-- 1. A live director invitation hides the client invitation and blocks its acceptance.
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.cl('dir-amb@example.invalid');
SELECT pg_temp.di_raw('dir-amb@example.invalid',now()+interval '1 day');
SELECT pg_temp.as_('');
SELECT pg_temp.ok(pg_temp.pending('dir-amb@example.invalid')='false','director pending hides client');
SELECT pg_temp.provider('eeeeeeee-0000-4000-8000-0000000000a1','dir-amb@example.invalid');
SELECT pg_temp.as_('eeeeeeee-0000-4000-8000-0000000000a1');
SELECT pg_temp.expect($$SELECT auditar_sst.original_client_invite_v1('accept',NULL,NULL)$$,'23505');
SELECT pg_temp.ok(NOT EXISTS(SELECT 1 FROM auditar_sst.identities WHERE auth_subject='eeeeeeee-0000-4000-8000-0000000000a1'),'no identity on director ambiguity');

-- 2. Expired CIPA or director invitations neither hide nor block it.
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.cl('exp-ci@example.invalid');
SELECT pg_temp.ci_raw('exp-ci@example.invalid','w-1',now()-interval '1 day');
SELECT pg_temp.cl('exp-di@example.invalid');
SELECT pg_temp.di_raw('exp-di@example.invalid',now()-interval '1 day');
SELECT pg_temp.as_('');
SELECT pg_temp.ok(pg_temp.pending('exp-ci@example.invalid')='true','expired CIPA does not hide client');
SELECT pg_temp.ok(pg_temp.pending('exp-di@example.invalid')='true','expired director does not hide client');
SELECT pg_temp.provider('eeeeeeee-0000-4000-8000-0000000000a2','exp-ci@example.invalid');
SELECT pg_temp.as_('eeeeeeee-0000-4000-8000-0000000000a2');
SELECT pg_temp.ok(auditar_sst.original_client_invite_v1('accept',NULL,NULL)->>'accepted'='true','expired CIPA does not block acceptance');
SELECT pg_temp.provider('eeeeeeee-0000-4000-8000-0000000000a3','exp-di@example.invalid');
SELECT pg_temp.as_('eeeeeeee-0000-4000-8000-0000000000a3');
SELECT pg_temp.ok(auditar_sst.original_client_invite_v1('accept',NULL,NULL)->>'accepted'='true','expired director does not block acceptance');

-- 3. An invitation in a company outside the administrator's scope is never moved
--    or replaced through its ID; only an expired one is closed as history.
INSERT INTO auditar_sst.original_client_invites_v1(email,display_name,company_id,permissions,requested_by)
VALUES('fora@example.invalid','Cliente D',:'D','{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":false,"tratativas":false}','00000000-0000-4000-8000-0000000000aa');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.expect($$SELECT pg_temp.cl('fora@example.invalid')$$,'42501');
UPDATE auditar_sst.original_client_invites_v1 SET expires_at=now()-interval '1 minute' WHERE email='fora@example.invalid';
SELECT pg_temp.expect(format($$SELECT pg_temp.cl('fora@example.invalid','11111111-1111-4111-8111-111111111111',%L)$$,
 (SELECT id FROM auditar_sst.original_client_invites_v1 WHERE email='fora@example.invalid')),'42501');
SELECT pg_temp.ok((SELECT count(*)=1 AND bool_and(status='pending' AND company_id=:'D') FROM auditar_sst.original_client_invites_v1 WHERE email='fora@example.invalid'),'outside invitation untouched');
CREATE TEMP TABLE fora_new AS SELECT pg_temp.cl('fora@example.invalid') r;
SELECT pg_temp.ok((SELECT (r->>'companyId')::uuid=:'A' FROM fora_new)
 AND (SELECT count(*)=1 FROM auditar_sst.original_client_invites_v1 WHERE email='fora@example.invalid' AND company_id=:'D' AND status='cancelled'),'expired outside invitation closed as history');

-- 4. Editing a live invitation keeps it pending and with its ID, with or without the ID.
SELECT pg_temp.as_(:'ADM');
CREATE TEMP TABLE live5 AS SELECT (pg_temp.cl('live5@example.invalid')->>'id')::uuid id;
SELECT pg_temp.cl('live5@example.invalid');
SELECT pg_temp.cl('live5@example.invalid','11111111-1111-4111-8111-111111111111',(SELECT id FROM live5));
SELECT pg_temp.ok((SELECT count(*)=1 AND bool_and(status='pending' AND expires_at>now() AND id=(SELECT id FROM live5))
 FROM auditar_sst.original_client_invites_v1 WHERE email='live5@example.invalid'),'live invitation stays pending after edits');

-- 5. An expired invitation edited through its ID under another e-mail is closed and replaced.
CREATE TEMP TABLE old6 AS SELECT (pg_temp.cl('old6@example.invalid')->>'id')::uuid id;
UPDATE auditar_sst.original_client_invites_v1 SET expires_at=now()-interval '1 minute' WHERE id=(SELECT id FROM old6);
CREATE TEMP TABLE new6 AS SELECT (pg_temp.cl('new6@example.invalid','11111111-1111-4111-8111-111111111111',(SELECT id FROM old6))->>'id')::uuid id;
SELECT pg_temp.ok((SELECT status='cancelled' AND email='old6@example.invalid' FROM auditar_sst.original_client_invites_v1 WHERE id=(SELECT id FROM old6))
 AND (SELECT n.id<>o.id FROM new6 n,old6 o)
 AND (SELECT status='pending' AND email='new6@example.invalid' FROM auditar_sst.original_client_invites_v1 WHERE id=(SELECT id FROM new6)),'expired ID under a new e-mail closed and replaced');

-- 6. Minha CIPA side with the new client function: a client invitation made by
--    the new save blocks a CIPA invitation for the same e-mail.
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.cl('cl-ci@example.invalid');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT auditar_sst.cipa_member_invite_v1('save',%L,%L::jsonb)$$,:'A',
 jsonb_build_object('mandateId','5a000000-0000-4000-8000-000000000001','email','cl-ci@example.invalid','workerId','w-2','role','Titular','representation','Empregados','jobTitle','')),'23505');
SELECT pg_temp.ok(NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 WHERE email='cl-ci@example.invalid'),'no CIPA invitation created');
\echo claude-checks PASS
