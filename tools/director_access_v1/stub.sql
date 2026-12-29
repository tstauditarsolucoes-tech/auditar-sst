-- Only run on an empty disposable PostgreSQL 16 database.
\set ON_ERROR_STOP on
\ir ../admin_published_media_v1/stub.sql
-- The base stub calls the unit name column n; the real column is name.
ALTER TABLE auditar_sst.business_units RENAME COLUMN n TO name;
ALTER TABLE auditar_sst.business_units ADD COLUMN details jsonb NOT NULL DEFAULT '{}',ADD COLUMN show_cipa boolean DEFAULT false;
ALTER TABLE auditar_sst.companies ADD COLUMN cnpj text,ADD COLUMN city text,ADD COLUMN uf text;
ALTER TABLE auditar_sst.inspections ADD COLUMN site text,ADD COLUMN updated_at timestamptz DEFAULT now();
CREATE TABLE auditar_sst.original_panel_archive_v1(company_id uuid PRIMARY KEY,archived boolean NOT NULL);
CREATE TABLE auditar_sst.findings(company_id uuid,id uuid PRIMARY KEY,inspection_id uuid,title text,description text,recommendation text,priority text,status text,due_at timestamptz,updated_at timestamptz DEFAULT now());
CREATE TABLE auditar_sst.original_client_invites_v1(email text,status text,expires_at timestamptz);
CREATE TABLE auditar_sst.cipa_member_invites_v1(email text,status text,expires_at timestamptz);
CREATE FUNCTION auditar_sst.staff_access(a uuid,c uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=c AND m.identity_id=a AND m.active AND m.role='auditar_admin') $$;
INSERT INTO auditar_sst.findings(company_id,id,inspection_id,title,description,recommendation,priority,status,due_at) VALUES
 ('11111111-1111-4111-8111-111111111111','03000000-0000-4000-8000-000000000001','01000000-0000-4000-8000-000000000001','Achado A','Teste','Corrigir','high','open',now()-interval '1 day'),
 ('11111111-1111-4111-8111-111111111111','03000000-0000-4000-8000-000000000002','01000000-0000-4000-8000-000000000002','Rascunho','Teste','Não publicar','high','open',now()),
 ('22222222-2222-4222-8222-222222222222','03000000-0000-4000-8000-000000000003','01000000-0000-4000-8000-000000000003','Achado B','Teste','Corrigir','high','open',now());
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES('99999999-9999-4999-8999-999999999999','Diretor QA','diretor@example.invalid',true,false);
INSERT INTO neon_auth.account("accountId","providerId","userId",password) VALUES('qa-director','credential','99999999-9999-4999-8999-999999999999','synthetic-hash');
