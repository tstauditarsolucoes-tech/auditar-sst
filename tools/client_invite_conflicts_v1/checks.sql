-- Run after stub.sql in a disposable DB. No external calls.
\set ON_ERROR_STOP on
\ir ../../central_neon/migrations/20261229-client-invite-conflicts.sql
\ir ../../central_neon/migrations/20261229-client-invite-conflicts.sql
CREATE FUNCTION pg_temp.ok(v boolean,label text) RETURNS void LANGUAGE plpgsql AS $$BEGIN IF v IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END$$;
CREATE FUNCTION pg_temp.expect(q text,code text) RETURNS void LANGUAGE plpgsql AS $$BEGIN
 BEGIN EXECUTE q; EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got %: %',code,SQLSTATE,SQLERRM; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,q;
END$$;
CREATE FUNCTION pg_temp.as_(who text) RETURNS void LANGUAGE sql AS $$SELECT set_config('auditar.subject',CASE who WHEN 'adm' THEN 'aaaaaaaa-0000-4000-8000-000000000001' WHEN 'tech' THEN 'dddddddd-0000-4000-8000-0000000000d1' WHEN 'provider' THEN 'eeeeeeee-0000-4000-8000-000000000099' ELSE '' END,false)$$;
CREATE FUNCTION pg_temp.cl(e text,old_id uuid DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$SELECT auditar_sst.original_client_invite_v1('save',old_id,jsonb_build_object('email',e,'name','Cliente fictício','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions','{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":false,"tratativas":false}'::jsonb))$$;
CREATE FUNCTION pg_temp.ci(e text,w text) RETURNS jsonb LANGUAGE sql AS $$SELECT auditar_sst.cipa_member_invite_v1('save','11111111-1111-4111-8111-111111111111',jsonb_build_object('mandateId','5a000000-0000-4000-8000-000000000001','email',e,'workerId',w,'role','Titular','representation','Empregados','jobTitle',''))$$;
CREATE FUNCTION pg_temp.di(e text) RETURNS jsonb LANGUAGE sql AS $$SELECT auditar_sst.original_director_v1('save',jsonb_build_object('email',e,'name','Diretor fictício','unitIds',jsonb_build_array('aaaaaaaa-0000-4000-8000-000000000001')))$$;
-- Verify ACL and original readiness invariants: not added any schema object.
SELECT pg_temp.ok((SELECT count(*)=1 FROM pg_proc WHERE oid='auditar_sst.original_client_invite_v1(text,uuid,jsonb)'::regprocedure AND prosecdef AND has_function_privilege('auditar_sst_api',oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE')),'original function grants');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api','auditar_sst.original_client_invites_v1','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('auditar_sst_api','auditar_sst.cipa_member_invites_v1','SELECT,INSERT,UPDATE,DELETE'),'private tables');
SELECT pg_temp.as_('tech');
SELECT pg_temp.expect($$SELECT pg_temp.cl('unauthorized@example.invalid')$$,'42501');

-- Actual existing CIPA/director save creates the competing live invitation.
SELECT pg_temp.as_('tech');
SELECT pg_temp.ci('ci-first@example.invalid','case-1');
SELECT pg_temp.as_('adm');
SELECT pg_temp.expect($$SELECT pg_temp.cl('ci-first@example.invalid')$$,'23505');
SELECT pg_temp.di('di-first@example.invalid');
SELECT pg_temp.expect($$SELECT pg_temp.cl('di-first@example.invalid')$$,'23505');
SELECT pg_temp.ok((SELECT count(*)=1 FROM auditar_sst.cipa_member_invites_v1 WHERE status='pending'),'first CIPA preserved');
SELECT pg_temp.ok((SELECT count(*)=1 FROM auditar_sst.original_director_access_v1 WHERE status='pending'),'first director preserved');
SELECT pg_temp.ok((SELECT count(*)=0 FROM auditar_sst.original_client_invites_v1),'no client created on conflict');
-- A nonconflicting client invite works.
SELECT pg_temp.cl('cl-first@example.invalid');

-- Editing a still-live client invite keeps its UUID; conflict on EDIT is closed.
SELECT pg_temp.as_('adm');
CREATE TEMP TABLE live_client AS SELECT (pg_temp.cl('client-edit@example.invalid')->>'id')::uuid id;
SELECT pg_temp.ok((SELECT (pg_temp.cl('client-edit@example.invalid',id)->>'id')::uuid=id FROM live_client),'live client update preserves id');
SELECT pg_temp.expect(format($$SELECT pg_temp.cl('di-first@example.invalid',%L)$$,(SELECT id FROM live_client)),'23505');

-- An expired client invitation can be replaced, without rewriting its history.
CREATE TEMP TABLE old_client AS SELECT (pg_temp.cl('client-expired@example.invalid')->>'id')::uuid id;
UPDATE auditar_sst.original_client_invites_v1 SET expires_at=now()-interval '1 second' WHERE id=(SELECT id FROM old_client);
CREATE TEMP TABLE client_snapshot AS SELECT id,email,display_name,company_id,permissions,requested_by,created_at,expires_at FROM auditar_sst.original_client_invites_v1 WHERE id=(SELECT id FROM old_client);
CREATE TEMP TABLE new_client AS SELECT (pg_temp.cl('client-expired@example.invalid')->>'id')::uuid id;
SELECT pg_temp.ok((SELECT a.id<>b.id FROM old_client a,new_client b),'new client invitation id');
SELECT pg_temp.ok((SELECT status='cancelled' AND to_jsonb(s)=to_jsonb(c)-ARRAY['active','status','updated_at','identity_id','accepted_at'] FROM client_snapshot s JOIN auditar_sst.original_client_invites_v1 c USING(id)),'old client metadata retained');
SELECT pg_temp.ok((SELECT status='pending' AND expires_at>now() FROM auditar_sst.original_client_invites_v1 WHERE id=(SELECT id FROM new_client)),'new client pending');

-- Explicit expired ID follows the same rule, not in-place renewal.
CREATE TEMP TABLE old_edit AS SELECT (pg_temp.cl('expired-edit@example.invalid')->>'id')::uuid id;
UPDATE auditar_sst.original_client_invites_v1 SET expires_at=now()-interval '1 second' WHERE id=(SELECT id FROM old_edit);
SELECT pg_temp.ok((SELECT (pg_temp.cl('expired-edit@example.invalid',id)->>'id')::uuid<>id FROM old_edit),'expired explicit ID replaced');
SELECT pg_temp.ok((SELECT status='cancelled' AND expires_at<=now() FROM auditar_sst.original_client_invites_v1 WHERE id=(SELECT id FROM old_edit)),'old edited client kept');

-- An expired competing CIPA/director invite cannot block a NEW client.
-- Their original rows are left unchanged; Claude owns their lifecycle.
SELECT pg_temp.as_('adm');
SELECT pg_temp.di('expired-director-client@example.invalid');
UPDATE auditar_sst.original_director_access_v1 SET expires_at=now()-interval '1 day' WHERE email='expired-director-client@example.invalid';
SELECT pg_temp.cl('expired-director-client@example.invalid');
SELECT pg_temp.as_('tech');
SELECT pg_temp.ci('expired-cipa-client@example.invalid','case-9');
UPDATE auditar_sst.cipa_member_invites_v1 SET expires_at=now()-interval '1 day' WHERE email='expired-cipa-client@example.invalid';
SELECT pg_temp.as_('adm');
SELECT pg_temp.cl('expired-cipa-client@example.invalid');
SELECT pg_temp.ok((SELECT status='pending' AND expires_at<=now() FROM auditar_sst.cipa_member_invites_v1 WHERE email='expired-cipa-client@example.invalid'),'CIPA expired history untouched');
SELECT pg_temp.ok((SELECT status='pending' AND expires_at<=now() FROM auditar_sst.original_director_access_v1 WHERE email='expired-director-client@example.invalid'),'director expired history untouched');

-- Legacy ambiguous rows may predate the migration: no first access or acceptance.
-- Create only synthetic fixtures as owner to simulate the old database.
SELECT pg_temp.cl('ambiguous@example.invalid');
INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,requested_by)
VALUES('11111111-1111-4111-8111-111111111111','5a000000-0000-4000-8000-000000000001','ambiguous@example.invalid','case-10','Titular','Empregados','00000000-0000-4000-8000-0000000000d1');
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES('eeeeeeee-0000-4000-8000-000000000099','Pessoa fictícia','ambiguous@example.invalid',true,false);
INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES('qa-ambiguous','credential','eeeeeeee-0000-4000-8000-000000000099','synthetic-non-secret');
SELECT pg_temp.as_('anon');
SELECT pg_temp.ok(auditar_sst.original_client_invite_v1('pending',NULL,'{"email":"ambiguous@example.invalid"}')->>'available'='false','ambiguous client not exposed');
SELECT pg_temp.as_('provider');
SELECT pg_temp.expect($$SELECT auditar_sst.original_client_invite_v1('accept',NULL,NULL)$$,'23505');
SELECT pg_temp.ok(NOT EXISTS(SELECT 1 FROM auditar_sst.identities WHERE auth_subject='eeeeeeee-0000-4000-8000-000000000099'),'ambiguous acceptance grants no identity');
-- After administrator cancels one category, the other can be accepted.
SELECT pg_temp.as_('tech');
SELECT auditar_sst.cipa_member_invite_v1('cancel','11111111-1111-4111-8111-111111111111',jsonb_build_object('id',(SELECT id FROM auditar_sst.cipa_member_invites_v1 WHERE email='ambiguous@example.invalid')));
SELECT pg_temp.as_('provider');
SELECT pg_temp.ok(auditar_sst.original_client_invite_v1('accept',NULL,NULL)->>'accepted'='true','unambiguous acceptance works');
SELECT pg_temp.as_('adm');
SELECT pg_temp.expect($$SELECT pg_temp.cl('ambiguous@example.invalid')$$,'23505');

-- Preserve existing accepted/history rows on rollback and reapply.
CREATE TEMP TABLE before_rollback AS SELECT (SELECT count(*) FROM auditar_sst.original_client_invites_v1) cl,(SELECT count(*) FROM auditar_sst.cipa_member_invites_v1) ci,(SELECT count(*) FROM auditar_sst.original_director_access_v1) di;
\ir ../../central_neon/migrations/20261229-client-invite-conflicts-rollback.sql
SELECT pg_temp.ok((SELECT md5(prosrc)='95caaaf962d07091ab28a9ad32bc6004' FROM pg_proc WHERE oid='auditar_sst.original_client_invite_v1(text,uuid,jsonb)'::regprocedure),'client exact rollback');
SELECT pg_temp.ok((SELECT md5(prosrc)='2431089be05ea6cad23be3a8644b5e01' FROM pg_proc WHERE oid='auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)'::regprocedure),'CIPA exact rollback');
\ir ../../central_neon/migrations/20261229-client-invite-conflicts.sql
SELECT pg_temp.ok((SELECT cl=(SELECT count(*) FROM auditar_sst.original_client_invites_v1) AND ci=(SELECT count(*) FROM auditar_sst.cipa_member_invites_v1) AND di=(SELECT count(*) FROM auditar_sst.original_director_access_v1) FROM before_rollback),'rollback retained history');
SELECT pg_temp.ok((SELECT md5(prosrc)='b769c9bedc3b59e3cc1a51a945f2665b' FROM pg_proc WHERE oid='auditar_sst.original_client_invite_v1(text,uuid,jsonb)'::regprocedure),'client exact reapplied');
SELECT pg_temp.ok((SELECT md5(prosrc)='2431089be05ea6cad23be3a8644b5e01' FROM pg_proc WHERE oid='auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)'::regprocedure),'CIPA untouched');
