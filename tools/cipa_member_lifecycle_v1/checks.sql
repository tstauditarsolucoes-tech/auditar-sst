-- Behaviour checks for 20261229-cipa-member-access-lifecycle.sql (local Postgres 16).
-- Order: ../cipa_member_invite_v1/stub.sql, 20261228-cipa-member-invite.sql,
-- 20261229-cipa-member-access-lifecycle.sql, ../cipa_member_invite_v1/checks.sql
-- (the previous behaviour still holds), then this file.
\set ON_ERROR_STOP on
CREATE OR REPLACE FUNCTION pg_temp.expect(statement text, code text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE statement; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%) for %',code,SQLSTATE,SQLERRM,statement; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,statement;
END $$;
CREATE OR REPLACE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE OR REPLACE FUNCTION pg_temp.ci(mode text, company uuid, payload jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.cipa_member_invite_v1(mode,company,payload) $$;
CREATE OR REPLACE FUNCTION pg_temp.as_(subject text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',subject,false) $$;
CREATE OR REPLACE FUNCTION pg_temp.inv(email text, worker text, role text DEFAULT 'Titular', rep text DEFAULT 'Empregados', mandate text DEFAULT '5a000000-0000-4000-8000-000000000001') RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('mandateId',mandate,'email',email,'workerId',worker,'role',role,'representation',rep,'jobTitle','Operadora') $$;
CREATE OR REPLACE FUNCTION pg_temp.access(company uuid, mandate uuid, email text) RETURNS text LANGUAGE sql AS $$
 SELECT x->>'access' FROM jsonb_array_elements(auditar_sst.cipa_member_invite_v1('list',company,jsonb_build_object('mandateId',mandate))->'invites') x WHERE x->>'email'=email $$;

\set A '11111111-1111-4111-8111-111111111111'
\set B '22222222-2222-4222-8222-222222222222'
\set MA '5a000000-0000-4000-8000-000000000001'
\set MA2 '5a000000-0000-4000-8000-000000000003'
\set MB '5b000000-0000-4000-8000-000000000001'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set C1 'cccccccc-0000-4000-8000-0000000000c1'
\set U1 'eeeeeeee-0000-4000-8000-000000000001'
\set U3 'eeeeeeee-0000-4000-8000-000000000003'

-- Fixtures: the member scope every member function uses (same body as QA),
-- a minimal director invitation table and two more workers of company A.
CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_scope() RETURNS auditar_sst.cipa_member_links LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); m auditar_sst.cipa_member_links%ROWTYPE; n int; d date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 SELECT count(*) INTO n FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on;
 IF n<>1 THEN RAISE EXCEPTION 'member scope unavailable' USING ERRCODE='42501'; END IF;
 SELECT l.* INTO m FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on;
 RETURN m;
END $$;
CREATE TABLE IF NOT EXISTS auditar_sst.original_director_access_v1(email text NOT NULL,display_name text NOT NULL,scope jsonb NOT NULL,status text NOT NULL,created_by uuid NOT NULL,expires_at timestamptz NOT NULL);
INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,deleted,payload) VALUES
 (:'A','workers','w-4',false,'{"name":"Carla Dias"}'),(:'A','workers','w-5',false,'{"name":"Paulo Reis"}');

-- 1. The list shows the access of accepted members; nothing for pending ones.
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok(pg_temp.access(:'A',:'MA','maria@qa.test')='active','access listed');
SELECT pg_temp.ok(pg_temp.access(:'A',:'MA','ana@qa.test') IS NULL,'no access while pending');

-- 2. Revoke: only staff of the company, only an active member of that mandate.
SELECT id AS maria FROM auditar_sst.cipa_member_invites_v1 WHERE email='maria@qa.test' AND status='accepted' \gset
SELECT pg_temp.as_(:'U1');
SELECT pg_temp.ok((auditar_sst.cipa_member_scope()).id=:'maria'::uuid,'member area open before');
SELECT pg_temp.as_('');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA','id',:'maria')),'42501');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA','id',:'maria')),'42501');
SELECT pg_temp.as_(:'U1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA','id',:'maria')),'42501');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'B',jsonb_build_object('mandateId',:'MB','id',:'maria')),'42501');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA','id',:'maria','x',1)),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('id',:'maria')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId','5a000000-0000-4000-8000-000000000002','id',:'maria')),'23505');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'B',jsonb_build_object('mandateId',:'MA','id',:'maria')),'23505');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok(pg_temp.ci('revoke',:'A',jsonb_build_object('mandateId',:'MA','id',:'maria'))=jsonb_build_object('ok',true,'id',:'maria','status','revoked'),'revoked');
SELECT pg_temp.ok((SELECT NOT active FROM auditar_sst.cipa_member_links WHERE id=:'maria'),'link inactive');
SELECT pg_temp.ok((SELECT count(*)=1 FROM auditar_sst.audit_events WHERE event_type='cipa_member_access_revoked' AND entity_id=:'maria'
 AND actor_id='00000000-0000-4000-8000-0000000000d1' AND company_id=:'A'),'revocation audited');
SELECT pg_temp.ok(pg_temp.access(:'A',:'MA','maria@qa.test')='revoked','listed as revoked');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA','id',:'maria')),'23505');
-- The member area closes at once (every member function goes through the scope).
SELECT pg_temp.as_(:'U1');
SELECT pg_temp.expect('SELECT auditar_sst.cipa_member_scope()','42501');
-- A pending invitation is not a member: cancel it, never revoke it.
SELECT pg_temp.as_(:'T1');
SELECT id AS ana_old FROM auditar_sst.cipa_member_invites_v1 WHERE email='ana@qa.test' \gset
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA','id',:'ana_old')),'23505');

-- 3. An expired invitation no longer blocks a new one; its history stays.
CREATE TEMP TABLE i4 AS SELECT pg_temp.ci('save',:'A',pg_temp.inv('ana@qa.test','w-3')) r;
SELECT pg_temp.ok((SELECT r->>'status'='pending' FROM i4),'invited again after expiry');
SELECT pg_temp.ok((SELECT status='cancelled' FROM auditar_sst.cipa_member_invites_v1 WHERE id=:'ana_old'),'expired invitation closed, kept');
SELECT pg_temp.ok((SELECT count(*)=2 FROM auditar_sst.cipa_member_invites_v1 WHERE email='ana@qa.test'),'both rows kept');
-- A valid pending invitation still blocks the same e-mail and the same worker.
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('ana@qa.test','w-4'))$$,:'A'),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('outra2@qa.test','w-3'))$$,:'A'),'23505');
SELECT pg_temp.as_(:'U3');
SELECT pg_temp.ok((SELECT pg_temp.ci('accept',NULL,NULL)->>'accepted'='true'),'accepted after the new invitation');

-- 4. Pending client or director invitations for the e-mail block; expired ones do not.
SELECT pg_temp.as_(:'T1');
INSERT INTO auditar_sst.original_director_access_v1(email,display_name,scope,status,created_by,expires_at) VALUES('dir@qa.test','Diretor QA','["u"]','pending','00000000-0000-4000-8000-0000000000d1',now()+interval '1 day'),('dirold@qa.test','Diretor QA','["u"]','pending','00000000-0000-4000-8000-0000000000d1',now()-interval '1 day');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('dir@qa.test','w-2'))$$,:'A'),'23505');
SELECT pg_temp.ok((SELECT pg_temp.ci('save',:'A',pg_temp.inv('dirold@qa.test','w-2'))->>'status'='pending'),'expired director invitation does not block');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('cliente@qa.test','w-4'))$$,:'A'),'23505');
UPDATE auditar_sst.original_client_invites_v1 SET expires_at=now()-interval '1 minute' WHERE email='cliente@qa.test';
SELECT pg_temp.ok((SELECT pg_temp.ci('save',:'A',pg_temp.inv('cliente@qa.test','w-4'))->>'status'='pending'),'expired client invitation does not block');

-- 5. Acceptance refuses an e-mail that meanwhile got a client or director invitation.
CREATE TEMP TABLE i5 AS SELECT pg_temp.ci('save',:'A',pg_temp.inv('amb@qa.test','w-5')) r;
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES('eeeeeeee-0000-4000-8000-000000000005','Paulo','amb@qa.test',true,false);
INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES('a5','credential','eeeeeeee-0000-4000-8000-000000000005','hash');
INSERT INTO auditar_sst.original_director_access_v1(email,display_name,scope,status,created_by,expires_at) VALUES('amb@qa.test','Diretor QA','["u"]','pending','00000000-0000-4000-8000-0000000000d1',now()+interval '1 day');
SELECT pg_temp.as_('eeeeeeee-0000-4000-8000-000000000005');
SELECT pg_temp.expect($$SELECT pg_temp.ci('accept',NULL,NULL)$$,'23505');
DELETE FROM auditar_sst.original_director_access_v1 WHERE email='amb@qa.test';
INSERT INTO auditar_sst.original_client_invites_v1(email,display_name,company_id,permissions,requested_by)
 VALUES('amb@qa.test','Paulo Reis',:'A','{}','00000000-0000-4000-8000-0000000000aa');
SELECT pg_temp.expect($$SELECT pg_temp.ci('accept',NULL,NULL)$$,'23505');
UPDATE auditar_sst.original_client_invites_v1 SET status='cancelled' WHERE email='amb@qa.test';
SELECT pg_temp.ok((SELECT pg_temp.ci('accept',NULL,NULL)->>'accepted'='true'),'accepted once alone');

-- 6. Renewal: a former member of this company, same worker, joins the current
-- mandate without a new first access; the previous link ends the day before.
INSERT INTO auditar_sst.cipa_mandates_v1(company_id,id,title,starts_on,ends_on,status,updated_by) VALUES
 (:'A',:'MA2','CIPA 2027/2028',(now() AT TIME ZONE 'America/Fortaleza')::date-1,(now() AT TIME ZONE 'America/Fortaleza')::date+364,'active','00000000-0000-4000-8000-0000000000d1');
SELECT pg_temp.as_(:'T1');
CREATE TEMP TABLE rn AS SELECT pg_temp.ci('save',:'A',pg_temp.inv('ana@qa.test','w-3','Suplente','Empregados',:'MA2')) r;
SELECT pg_temp.ok((SELECT r->>'status'='accepted' AND r->>'renewed'='true' AND r->>'name'='Ana Costa' FROM rn),'renewed');
SELECT pg_temp.ok((SELECT l.active AND l.mandate_id=:'MA2' AND l.cipa_role='Suplente' AND l.mandate_title='CIPA 2027/2028'
 FROM auditar_sst.cipa_member_links l WHERE l.id=(SELECT (r->>'id')::uuid FROM rn)),'new link');
SELECT pg_temp.ok((SELECT p.worker_id='w-3' AND p.representation='Empregados' AND p.confirmed_by='00000000-0000-4000-8000-0000000000d1'
 FROM auditar_sst.cipa_member_profiles_v1 p WHERE p.member_id=(SELECT (r->>'id')::uuid FROM rn)),'new profile');
SELECT pg_temp.ok((SELECT status='accepted' AND identity_id IS NOT NULL AND accepted_at IS NOT NULL FROM auditar_sst.cipa_member_invites_v1 WHERE id=(SELECT (r->>'id')::uuid FROM rn)),'renewal recorded as accepted');
SELECT pg_temp.ok((SELECT l.ends_on=(SELECT starts_on-1 FROM auditar_sst.cipa_mandates_v1 WHERE company_id=:'A' AND id=:'MA2')
 FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id WHERE i.auth_subject=:'U3' AND l.mandate_id=:'MA'),'previous link ends the day before');
SELECT pg_temp.ok((SELECT count(*)=1 FROM auditar_sst.identities WHERE auth_subject=:'U3'),'same account, no new identity');
SELECT pg_temp.ok((SELECT count(*)=1 FROM auditar_sst.audit_events WHERE event_type='cipa_member_access_granted' AND metadata->>'renewal'='true'),'renewal audited');
SELECT pg_temp.ok(pg_temp.access(:'A',:'MA','ana@qa.test')='ended' AND pg_temp.access(:'A',:'MA2','ana@qa.test')='active','list shows ended and active');
SELECT pg_temp.as_(:'U3');
SELECT pg_temp.ok((auditar_sst.cipa_member_scope()).mandate_id=:'MA2'::uuid,'member area on the new mandate');
-- Refusals: the same mandate twice, another worker, another company, an account
-- that is not a CIPA member, a blocked account.
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('ana@qa.test','w-3','Titular','Empregados',%L))$$,:'A',:'MA2'),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-4','Titular','Empregados',%L))$$,:'A',:'MA2'),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('tec1@qa.test','w-1','Titular','Empregados',%L))$$,:'A',:'MA2'),'23505');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('ana@qa.test','w-b','Titular','Empregados',%L))$$,:'B',:'MB'),'23505');
-- The same worker code in another company is another person.
INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,deleted,payload) VALUES(:'B','workers','w-3',false,'{"name":"Homônima B"}');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('ana@qa.test','w-3','Titular','Empregados',%L))$$,:'B',:'MB'),'23505');
SELECT pg_temp.as_(:'T1');
UPDATE neon_auth."user" SET banned=true WHERE id=:'U1';
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1','Titular','Empregados',%L))$$,:'A',:'MA2'),'23505');
UPDATE neon_auth."user" SET banned=false WHERE id=:'U1';
-- A member whose access was ended can be reconducted by the technician.
CREATE TEMP TABLE rn2 AS SELECT pg_temp.ci('save',:'A',pg_temp.inv('maria@qa.test','w-1','Titular','Empregados',:'MA2')) r;
SELECT pg_temp.ok((SELECT r->>'renewed'='true' FROM rn2),'reconducted after revocation');
SELECT pg_temp.as_(:'U1');
SELECT pg_temp.ok((auditar_sst.cipa_member_scope()).mandate_id=:'MA2'::uuid,'reconducted member area');
-- A member account that meanwhile got an SST or client role is not reconducted.
INSERT INTO auditar_sst.memberships SELECT :'A',i.id,'client',true FROM auditar_sst.identities i WHERE i.auth_subject='eeeeeeee-0000-4000-8000-000000000005';
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('amb@qa.test','w-5','Titular','Empregados',%L))$$,:'A',:'MA2'),'23505');
DELETE FROM auditar_sst.memberships WHERE identity_id=(SELECT id FROM auditar_sst.identities WHERE auth_subject='eeeeeeee-0000-4000-8000-000000000005');
-- Never on top of a current link in another company (the member area would close).
INSERT INTO auditar_sst.cipa_member_links(company_id,identity_id,mandate_id,mandate_title,cipa_role,starts_on,ends_on,active)
 SELECT :'B',i.id,:'MB','CIPA B','Titular',current_date-30,current_date+300,true FROM auditar_sst.identities i WHERE i.auth_subject='eeeeeeee-0000-4000-8000-000000000005';
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('amb@qa.test','w-5','Titular','Empregados',%L))$$,:'A',:'MA2'),'23505');

-- The same worker code in another company is another person, even when the
-- account has no current link anywhere.
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok(pg_temp.ci('revoke',:'A',jsonb_build_object('mandateId',:'MA2','id',(SELECT r->>'id' FROM rn2)))->>'status'='revoked','revoked again');
INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,deleted,payload) VALUES(:'B','workers','w-1',false,'{"name":"Homônima B 2"}');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1','Titular','Empregados',%L))$$,:'B',:'MB'),'23505');

-- 8. The member links follow a saved mandate (the server calls sync right after
-- saving it): shorter period, extension in force, ended mandate.
SELECT pg_temp.as_('');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('sync',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA2')),'42501');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('sync',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA2','x',1)),'22023');
SELECT pg_temp.ok(pg_temp.ci('sync',:'A',jsonb_build_object('mandateId','5a000000-0000-4000-8000-0000000000ff'))->>'ok'='true','unknown mandate is a no-op');
UPDATE auditar_sst.cipa_mandates_v1 SET ends_on=(now() AT TIME ZONE 'America/Fortaleza')::date+100 WHERE company_id=:'A' AND id=:'MA2';
SELECT pg_temp.ci('sync',:'A',jsonb_build_object('mandateId',:'MA2'));
SELECT pg_temp.ok((SELECT l.ends_on=(now() AT TIME ZONE 'America/Fortaleza')::date+100 FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id
 WHERE i.auth_subject=:'U3' AND l.mandate_id=:'MA2'),'link shrinks with the mandate');
UPDATE auditar_sst.cipa_mandates_v1 SET ends_on=(now() AT TIME ZONE 'America/Fortaleza')::date+400 WHERE company_id=:'A' AND id=:'MA2';
SELECT pg_temp.ci('sync',:'A',jsonb_build_object('mandateId',:'MA2'));
SELECT pg_temp.ok((SELECT l.ends_on=(now() AT TIME ZONE 'America/Fortaleza')::date+400 AND l.active FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id
 WHERE i.auth_subject=:'U3' AND l.mandate_id=:'MA2'),'link follows the extension');
SELECT pg_temp.ok(pg_temp.access(:'A',:'MA2','maria@qa.test')='revoked','revoked link stays closed');
-- A link followed by a later link of the same person (renewal) is never extended.
UPDATE auditar_sst.cipa_mandates_v1 SET ends_on=(now() AT TIME ZONE 'America/Fortaleza')::date+400 WHERE company_id=:'A' AND id=:'MA';
SELECT pg_temp.ci('sync',:'A',jsonb_build_object('mandateId',:'MA'));
SELECT pg_temp.ok((SELECT l.ends_on=(SELECT starts_on-1 FROM auditar_sst.cipa_mandates_v1 WHERE company_id=:'A' AND id=:'MA2')
 FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id WHERE i.auth_subject=:'U3' AND l.mandate_id=:'MA'),'superseded link not extended');
-- An ended mandate closes the remaining links now.
UPDATE auditar_sst.cipa_mandates_v1 SET status='ended',ends_on=(now() AT TIME ZONE 'America/Fortaleza')::date WHERE company_id=:'A' AND id=:'MA2';
SELECT pg_temp.ci('sync',:'A',jsonb_build_object('mandateId',:'MA2'));
SELECT pg_temp.ok(pg_temp.access(:'A',:'MA2','ana@qa.test')='ended','ended mandate closes the link');
SELECT pg_temp.as_(:'U3');
SELECT pg_temp.expect('SELECT auditar_sst.cipa_member_scope()','42501');

-- 7. Rollback restores the previous function and keeps every record; reapply works.
\ir ../../central_neon/migrations/20261229-cipa-member-access-lifecycle-rollback.sql
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('revoke',%L,%L)$$,:'A',jsonb_build_object('mandateId',:'MA2','id',(SELECT r->>'id' FROM rn))),'22023');
SELECT pg_temp.ok((SELECT count(*)>=1 FROM auditar_sst.cipa_member_links WHERE NOT active) AND (SELECT count(*)=2 FROM auditar_sst.cipa_member_links WHERE mandate_id=:'MA2'),'records kept');
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)','EXECUTE')
 AND NOT has_function_privilege('public','auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)','EXECUTE'),'grants after rollback');
\ir ../../central_neon/migrations/20261229-cipa-member-access-lifecycle.sql
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)','EXECUTE')
 AND NOT has_function_privilege('public','auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)','EXECUTE')
 AND (SELECT prosecdef FROM pg_proc WHERE oid='auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)'::regprocedure),'grants after reapply');
SELECT pg_temp.ok(pg_temp.access(:'A',:'MA2','ana@qa.test')='ended' AND pg_temp.access(:'A',:'MA2','maria@qa.test')='revoked','reapplied');
SELECT 'lifecycle checks ok' AS result;
