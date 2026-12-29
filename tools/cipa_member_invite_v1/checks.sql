-- Behaviour checks for 20261228-cipa-member-invite.sql (local Postgres 16).
CREATE FUNCTION pg_temp.expect(statement text, code text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE statement; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%) for %',code,SQLSTATE,SQLERRM,statement; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,statement;
END $$;
CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.ci(mode text, company uuid, payload jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.cipa_member_invite_v1(mode,company,payload) $$;
CREATE FUNCTION pg_temp.as_(subject text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',subject,false) $$;
CREATE FUNCTION pg_temp.inv(email text, worker text, role text DEFAULT 'Titular', rep text DEFAULT 'Empregados', mandate text DEFAULT '5a000000-0000-4000-8000-000000000001') RETURNS jsonb LANGUAGE sql AS $$
 SELECT jsonb_build_object('mandateId',mandate,'email',email,'workerId',worker,'role',role,'representation',rep,'jobTitle','Operadora') $$;

\set A '11111111-1111-4111-8111-111111111111'
\set B '22222222-2222-4222-8222-222222222222'
\set MA '5a000000-0000-4000-8000-000000000001'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set C1 'cccccccc-0000-4000-8000-0000000000c1'
\set U1 'eeeeeeee-0000-4000-8000-000000000001'

-- Grants.
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)','EXECUTE'),'api executes');
SELECT pg_temp.ok(NOT has_function_privilege('public','auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)','EXECUTE'),'public cannot');
SELECT pg_temp.ok((SELECT prosecdef FROM pg_proc WHERE oid='auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)'::regprocedure),'security definer');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api','auditar_sst.cipa_member_invites_v1','SELECT,INSERT,UPDATE,DELETE'),'table private');

-- Only staff of the company invite: anonymous, clients and other companies are refused.
SELECT pg_temp.as_('');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1'))$$,:'A'),'42501');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1'))$$,:'A'),'42501');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('bruno@qa.test','w-b','Titular','Empregados','5b000000-0000-4000-8000-000000000001'))$$,:'B'),'42501');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('remove',%L,'{}')$$,:'A'),'22023');
-- A technician whose SST access is inactive keeps the membership row but cannot invite.
UPDATE auditar_sst.legacy_user_access SET legacy_active=false WHERE identity_id='00000000-0000-4000-8000-0000000000d1';
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1'))$$,:'A'),'42501');
UPDATE auditar_sst.legacy_user_access SET legacy_active=true WHERE identity_id='00000000-0000-4000-8000-0000000000d1';

-- Invalid invitations.
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('not-an-email','w-1'))$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1','Membro designado','Empregados'))$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1','Titular','Designado'))$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1','Rei'))$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1')||'{"x":1}')$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-1','Titular','Empregados','5a000000-0000-4000-8000-000000000002'))$$,:'A'),'42501');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-del'))$$,:'A'),'42501');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-404'))$$,:'A'),'42501');

-- A valid invitation; the same e-mail or worker cannot be invited twice; never an existing account.
CREATE TEMP TABLE i1 AS SELECT pg_temp.ci('save',:'A',pg_temp.inv(' Maria@QA.test ','w-1')) r;
SELECT pg_temp.ok((SELECT r->>'status'='pending' AND (r->>'id') ~ '^[0-9a-f-]{36}$' FROM i1),'invited');
SELECT pg_temp.ok((SELECT email='maria@qa.test' AND requested_by='00000000-0000-4000-8000-0000000000d1' FROM auditar_sst.cipa_member_invites_v1),'normalised e-mail and inviter');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-2'))$$,:'A'),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('outra@qa.test','w-1'))$$,:'A'),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('tec1@qa.test','w-2'))$$,:'A'),'23505');
-- A pending client invitation for the same e-mail wins: no member invitation over it.
SELECT pg_temp.as_(:'ADM');
SELECT auditar_sst.original_client_invite_v1('save',NULL,jsonb_build_object('email','cliente@qa.test','name','Cliente QA','companyId',:'A','active',true,
 'permissions',jsonb_build_object('indicadores',true,'naoConformidades',true,'acoesCorretivas',true,'relatorios',true,'enviarEvidencia',true,'tratativas',true)));
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('cliente@qa.test','w-2'))$$,:'A'),'23505');
-- ADM of the company can invite too.
SELECT pg_temp.as_(:'ADM');
CREATE TEMP TABLE i2 AS SELECT pg_temp.ci('save',:'A',pg_temp.inv('joao@qa.test','w-2','Membro designado','Designado')) r;
SELECT pg_temp.ok((SELECT r->>'status'='pending' FROM i2),'ADM invited');

-- List shows the worker's name, never another company's.
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok((SELECT jsonb_array_length(r->'invites')=2 AND (SELECT bool_or(x->>'workerName'='Maria Souza') FROM jsonb_array_elements(r->'invites') x)
 FROM (SELECT pg_temp.ci('list',:'A',jsonb_build_object('mandateId',:'MA')) r) q),'listed');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('list',%L,%L)$$,:'B',jsonb_build_object('mandateId','5b000000-0000-4000-8000-000000000001')),'42501');

-- Lookup by e-mail (first access, no actor): available while no account exists.
SELECT pg_temp.as_('');
SELECT pg_temp.ok((SELECT pg_temp.ci('pending',NULL,'{"email":"maria@qa.test"}'))=jsonb_build_object('ok',true,'available',true,'name','Maria Souza','subject',NULL::text),'available without account');
SELECT pg_temp.ok((SELECT (pg_temp.ci('pending',NULL,'{"email":"ninguem@qa.test"}'))->>'available'='false'),'unknown e-mail');
SELECT pg_temp.expect($$SELECT pg_temp.ci('pending',NULL,'{"email":"Maria@QA.test"}')$$,'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('pending',%L,'{"email":"maria@qa.test"}')$$,:'A'),'22023');
-- The first access creates the provider account (not yet verified).
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(:'U1','Maria Souza','maria@qa.test',false,false);
SELECT pg_temp.ok((SELECT (pg_temp.ci('pending',NULL,'{"email":"maria@qa.test"}'))->>'subject'=:'U1'),'subject after sign-up');

-- Acceptance: verified e-mail, a password and no session opened before the reset.
SELECT pg_temp.as_(:'U1');
SELECT pg_temp.expect($$SELECT pg_temp.ci('accept',NULL,NULL)$$,'23514');
INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES(:'U1','credential',:'U1','hash');
-- With a password but an unverified e-mail: still refused.
SELECT pg_temp.expect($$SELECT pg_temp.ci('accept',NULL,NULL)$$,'23514');
UPDATE neon_auth."user" SET "emailVerified"=true WHERE id=:'U1';
INSERT INTO neon_auth.session("expiresAt",token,"userId") VALUES(now()+interval '1 hour','t',:'U1');
SELECT pg_temp.expect($$SELECT pg_temp.ci('accept',NULL,NULL)$$,'23514');
UPDATE neon_auth.session SET "expiresAt"=now()-interval '1 minute' WHERE "userId"=:'U1';
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('accept',%L,NULL)$$,:'A'),'22023');
CREATE TEMP TABLE acc AS SELECT pg_temp.ci('accept',NULL,NULL) r;
SELECT pg_temp.ok((SELECT r=jsonb_build_object('ok',true,'accepted',true,'name','Maria Souza') FROM acc),'accepted');
SELECT pg_temp.ok((SELECT i.display_name='Maria Souza' AND i.active FROM auditar_sst.identities i WHERE i.auth_subject=:'U1'),'identity from the worker name');
SELECT pg_temp.ok((SELECT l.id=(SELECT (r->>'id')::uuid FROM i1) AND l.cipa_role='Titular' AND l.mandate_title='CIPA 2026/2027' AND l.active
 FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id WHERE i.auth_subject=:'U1'),'member link');
SELECT pg_temp.ok((SELECT p.worker_id='w-1' AND p.representation='Empregados' AND p.job_title='Operadora' AND p.revision=1 AND p.confirmed_by='00000000-0000-4000-8000-0000000000d1'
 FROM auditar_sst.cipa_member_profiles_v1 p WHERE p.member_id=(SELECT (r->>'id')::uuid FROM i1)),'member profile');
SELECT pg_temp.ok((SELECT count(*)=1 FROM auditar_sst.audit_events WHERE event_type='cipa_member_access_granted'),'audited');
SELECT pg_temp.ok(NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.identities i ON i.id=m.identity_id WHERE i.auth_subject=:'U1')
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l JOIN auditar_sst.identities i ON i.id=l.identity_id WHERE i.auth_subject=:'U1'),'no SST or client access');
SELECT pg_temp.ok((SELECT status='accepted' FROM auditar_sst.cipa_member_invites_v1 WHERE email='maria@qa.test'),'invitation closed');
SELECT pg_temp.expect($$SELECT pg_temp.ci('accept',NULL,NULL)$$,'23505');
SELECT pg_temp.as_('');
SELECT pg_temp.ok((SELECT (pg_temp.ci('pending',NULL,'{"email":"maria@qa.test"}'))->>'available'='false'),'no second first access');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('save',%L,pg_temp.inv('maria@qa.test','w-3'))$$,:'A'),'23505');

-- Cancel: only pending invitations of this company.
SELECT pg_temp.ok((SELECT (pg_temp.ci('cancel',:'A',jsonb_build_object('id',(SELECT r->>'id' FROM i2))))->>'status'='cancelled'),'cancelled');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('cancel',%L,%L)$$,:'A',jsonb_build_object('id',(SELECT r->>'id' FROM i2))),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ci('cancel',%L,%L)$$,:'A',jsonb_build_object('id',(SELECT r->>'id' FROM i1))),'23505');
SELECT pg_temp.as_('');
SELECT pg_temp.ok((SELECT (pg_temp.ci('pending',NULL,'{"email":"joao@qa.test"}'))->>'available'='false'),'cancelled is unavailable');

-- An expired invitation can no longer be accepted.
SELECT pg_temp.as_(:'T1');
CREATE TEMP TABLE i3 AS SELECT pg_temp.ci('save',:'A',pg_temp.inv('ana@qa.test','w-3')) r;
UPDATE auditar_sst.cipa_member_invites_v1 SET expires_at=now()-interval '1 minute' WHERE email='ana@qa.test';
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES('eeeeeeee-0000-4000-8000-000000000003','Ana','ana@qa.test',true,false);
INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES('a3','credential','eeeeeeee-0000-4000-8000-000000000003','hash');
SELECT pg_temp.as_('eeeeeeee-0000-4000-8000-000000000003');
SELECT pg_temp.expect($$SELECT pg_temp.ci('accept',NULL,NULL)$$,'23505');
