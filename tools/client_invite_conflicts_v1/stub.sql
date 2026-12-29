-- Only on an EMPTY disposable PostgreSQL database, never on Neon QA/production.
\set ON_ERROR_STOP on
\ir ../cipa_member_invite_v1/stub.sql
\ir ../../central_neon/migrations/20261228-cipa-member-invite.sql
-- Minimal directory fixtures for the real director SAVE/PENDING/ACCEPT modes.
CREATE TABLE auditar_sst.business_groups(id uuid PRIMARY KEY,name text NOT NULL,active boolean NOT NULL);
CREATE TABLE auditar_sst.business_units(id uuid PRIMARY KEY,group_id uuid NOT NULL REFERENCES auditar_sst.business_groups(id),company_id uuid REFERENCES auditar_sst.companies(id),cnpj text NOT NULL,name text NOT NULL,active boolean NOT NULL,details jsonb NOT NULL DEFAULT '{}');
CREATE TABLE auditar_sst.original_panel_archive_v1(company_id uuid PRIMARY KEY,archived boolean NOT NULL);
INSERT INTO auditar_sst.business_groups VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Grupo QA',true);
INSERT INTO auditar_sst.business_units(id,group_id,company_id,cnpj,name,active) VALUES('aaaaaaaa-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','11111111111111','Unidade QA',true);
\ir ../../central_neon/migrations/20261229-original-director-access.sql
GRANT USAGE ON SCHEMA auditar_sst TO auditar_sst_api;
-- Test workers with no pre-existing active invitation.
INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,deleted,payload)
SELECT '11111111-1111-4111-8111-111111111111','workers','case-'||n,false,jsonb_build_object('name','Pessoa fictícia '||n) FROM generate_series(1,30)n;
