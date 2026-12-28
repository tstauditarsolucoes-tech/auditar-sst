-- Behaviour checks for 20261228-original-client-invite.sql (local Postgres 16).
-- Run on a fresh database: stub.sql, the migration, then this file with ON_ERROR_STOP.
CREATE FUNCTION pg_temp.expect(statement text, code text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE statement; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%) for %',code,SQLSTATE,SQLERRM,statement; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,statement;
END $$;
CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.inv(mode text, id uuid, payload jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.original_client_invite_v1(mode,id,payload) $$;

\set perms '{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":false,"tratativas":false}'
\set client_sub 'cccccccc-0000-4000-8000-000000000001'

-- Grants: only the API role may run it; the table stays private.
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.original_client_invite_v1(text,uuid,jsonb)','EXECUTE'),'api executes');
SELECT pg_temp.ok(NOT has_function_privilege('public','auditar_sst.original_client_invite_v1(text,uuid,jsonb)','EXECUTE'),'public cannot execute');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api','auditar_sst.original_client_invites_v1','SELECT,INSERT,UPDATE,DELETE'),'table private to api');
SELECT pg_temp.ok((SELECT prosecdef FROM pg_proc WHERE oid='auditar_sst.original_client_invite_v1(text,uuid,jsonb)'::regprocedure),'security definer');

-- Admin modes require a global admin.
SELECT set_config('auditar.subject','',false);
SELECT pg_temp.expect($$SELECT pg_temp.inv('list',NULL,NULL)$$,'42501');
SELECT pg_temp.expect($$SELECT pg_temp.inv('bogus',NULL,NULL)$$,'22023');
SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false);

-- Invalid payloads.
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('save',NULL,%L)$$,jsonb_build_object('name','Cliente Um','email','Not An Email','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb)),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('save',NULL,%L)$$,jsonb_build_object('name','Cliente Um','email','um@cliente.com','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions','{"indicadores":true}'::jsonb)),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('save',NULL,%L)$$,jsonb_build_object('name','Cliente Um','email','um@cliente.com','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb,'password','x')),'22023');
-- Inactive company and a company outside the admin scope.
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('save',NULL,%L)$$,jsonb_build_object('name','Cliente Um','email','um@cliente.com','companyId','33333333-3333-4333-8333-333333333333','active',true,'permissions',:'perms'::jsonb)),'42501');
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('save',NULL,%L)$$,jsonb_build_object('name','Cliente Um','email','um@cliente.com','companyId','44444444-4444-4444-8444-444444444444','active',true,'permissions',:'perms'::jsonb)),'42501');

-- A valid invitation; saving the same e-mail again updates the same invitation.
CREATE TEMP TABLE saved AS SELECT pg_temp.inv('save',NULL,jsonb_build_object('name','Cliente Um','email','um@cliente.com','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb)) r;
SELECT pg_temp.ok((SELECT r->>'status'='pending' AND r->>'email'='um@cliente.com' FROM saved),'invitation saved');
SELECT pg_temp.ok((SELECT (pg_temp.inv('save',NULL,jsonb_build_object('name','Cliente Um Gerente','email','um@cliente.com','companyId','22222222-2222-4222-8222-222222222222','active',true,'permissions',:'perms'::jsonb))->>'id')=(SELECT r->>'id' FROM saved)),'same e-mail updates the invitation');
SELECT pg_temp.ok((SELECT count(*)=1 AND bool_and(company_id='22222222-2222-4222-8222-222222222222' AND display_name='Cliente Um Gerente') FROM auditar_sst.original_client_invites_v1),'one pending invitation with the new data');
SELECT pg_temp.ok((SELECT jsonb_array_length(pg_temp.inv('list',NULL,NULL)->'invites')=1),'list shows the pending invitation');

-- Server lookup: no actor needed; no provider account yet.
SELECT set_config('auditar.subject','',false);
SELECT pg_temp.ok((SELECT r->>'available'='true' AND r->'subject'='null'::jsonb AND r->>'name'='Cliente Um Gerente' FROM (SELECT pg_temp.inv('pending',NULL,'{"email":"um@cliente.com"}') r) x),'lookup finds the invitation');
SELECT pg_temp.ok((SELECT pg_temp.inv('pending',NULL,'{"email":"outro@cliente.com"}')->>'available'='false'),'other e-mail has nothing');
SELECT pg_temp.expect($$SELECT pg_temp.inv('pending',NULL,'{"email":"UM@cliente.com"}')$$,'22023');

-- Provider account created by sign-up, not yet verified.
INSERT INTO neon_auth."user"(id,email,"emailVerified") VALUES(:'client_sub','um@cliente.com',false);
INSERT INTO neon_auth.account("userId","providerId",password) VALUES(:'client_sub','credential','hash');
INSERT INTO neon_auth.session("userId","expiresAt") VALUES(:'client_sub',now()+interval '1 day');
SELECT pg_temp.ok((SELECT pg_temp.inv('pending',NULL,'{"email":"um@cliente.com"}')->>'subject'=:'client_sub'),'lookup returns the provider subject');
SELECT set_config('auditar.subject',:'client_sub',false);
SELECT pg_temp.expect($$SELECT pg_temp.inv('accept',NULL,NULL)$$,'23514');
UPDATE neon_auth."user" SET "emailVerified"=true;
-- A session opened before the password reset blocks acceptance.
SELECT pg_temp.expect($$SELECT pg_temp.inv('accept',NULL,NULL)$$,'23514');
DELETE FROM neon_auth.session;
-- Client cannot use the admin modes.
SELECT pg_temp.expect($$SELECT pg_temp.inv('list',NULL,NULL)$$,'42501');

-- Acceptance creates the client identity, permissions and membership.
SELECT pg_temp.ok((SELECT r->>'accepted'='true' FROM (SELECT pg_temp.inv('accept',NULL,NULL) r) x),'accepted');
SELECT pg_temp.ok((SELECT i.active AND i.display_name='Cliente Um Gerente' AND l.legacy_role='cliente' AND l.legacy_active AND NOT l.all_companies
 AND l.company_ids='["qa-b"]' AND l.permissions=:'perms'::jsonb AND l.legacy_user_id ~ '^cli_[0-9a-f]{32}$'
 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id WHERE i.auth_subject=:'client_sub'),'identity created');
SELECT pg_temp.ok((SELECT count(*)=1 AND bool_and(m.role='client' AND m.active AND m.company_id='22222222-2222-4222-8222-222222222222')
 FROM auditar_sst.memberships m JOIN auditar_sst.identities i ON i.id=m.identity_id WHERE i.auth_subject=:'client_sub'),'client membership');
SELECT pg_temp.ok((SELECT status='accepted' AND identity_id IS NOT NULL AND accepted_at IS NOT NULL FROM auditar_sst.original_client_invites_v1),'invitation closed');
SELECT pg_temp.expect($$SELECT pg_temp.inv('accept',NULL,NULL)$$,'23505');
SELECT set_config('auditar.subject','',false);
SELECT pg_temp.ok((SELECT pg_temp.inv('pending',NULL,'{"email":"um@cliente.com"}')->>'available'='false'),'no second first access');

-- Admin: same e-mail cannot be invited again; edit the client; list is empty.
SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false);
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('save',NULL,%L)$$,jsonb_build_object('name','Cliente Um','email','um@cliente.com','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb)),'23505');
SELECT pg_temp.ok((SELECT jsonb_array_length(pg_temp.inv('list',NULL,NULL)->'invites')=0),'no pending invitations');
CREATE TEMP TABLE client AS SELECT id FROM auditar_sst.identities WHERE auth_subject=:'client_sub';
SELECT pg_temp.ok((SELECT pg_temp.inv('edit_user',(SELECT id FROM client),jsonb_build_object('name','Cliente Renomeado','companyId','22222222-2222-4222-8222-222222222222','active',false,'permissions',jsonb_set(:'perms'::jsonb,'{tratativas}','true')))->>'ok'='true'),'client edited');
SELECT pg_temp.ok((SELECT NOT i.active AND i.display_name='Cliente Renomeado' AND (l.permissions->>'tratativas')::boolean FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id WHERE i.id=(SELECT id FROM client)),'edit applied');
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('edit_user',%L,%L)$$,(SELECT id FROM client),jsonb_build_object('name','Cliente Renomeado','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb)),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('edit_user',%L,%L)$$,'00000000-0000-4000-8000-0000000000aa',jsonb_build_object('name','ADM','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb)),'22023');

-- Cancel, and an expired invitation is not usable.
CREATE TEMP TABLE second AS SELECT (pg_temp.inv('save',NULL,jsonb_build_object('name','Cliente Dois','email','dois@cliente.com','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb))->>'id')::uuid id;
SELECT pg_temp.ok((SELECT pg_temp.inv('cancel',(SELECT id FROM second),NULL)->>'status'='cancelled'),'cancelled');
SELECT pg_temp.expect(format($$SELECT pg_temp.inv('cancel',%L,NULL)$$,(SELECT id FROM second)),'23505');
SELECT pg_temp.inv('save',NULL,jsonb_build_object('name','Cliente Tres','email','tres@cliente.com','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb));
UPDATE auditar_sst.original_client_invites_v1 SET expires_at=now()-interval '1 minute' WHERE email='tres@cliente.com';
SELECT pg_temp.ok((SELECT (x->>'expired')::boolean FROM jsonb_array_elements(pg_temp.inv('list',NULL,NULL)->'invites') x WHERE x->>'email'='tres@cliente.com'),'expired flagged');
SELECT set_config('auditar.subject','',false);
SELECT pg_temp.ok((SELECT pg_temp.inv('pending',NULL,'{"email":"tres@cliente.com"}')->>'available'='false'),'expired not available');
-- Saving again renews it.
SELECT set_config('auditar.subject','aaaaaaaa-0000-4000-8000-000000000001',false);
SELECT pg_temp.inv('save',NULL,jsonb_build_object('name','Cliente Tres','email','tres@cliente.com','companyId','11111111-1111-4111-8111-111111111111','active',true,'permissions',:'perms'::jsonb));
SELECT set_config('auditar.subject','',false);
SELECT pg_temp.ok((SELECT pg_temp.inv('pending',NULL,'{"email":"tres@cliente.com"}')->>'available'='true'),'renewed');

SELECT 'client invite checks passed' AS result;
