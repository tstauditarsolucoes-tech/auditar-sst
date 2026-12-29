-- Test-only stand-ins for the Minha CIPA invitation checks (local Postgres 16).
\ir ../panel_management_v1/stub.sql
\ir ../../central_neon/migrations/20261228-original-client-invite.sql
-- Same columns, keys and constraints as the QA schema for what acceptance writes.
DROP TABLE auditar_sst.cipa_member_links;
CREATE TABLE auditar_sst.cipa_mandates_v1(company_id uuid NOT NULL, id uuid NOT NULL, establishment_key text NOT NULL DEFAULT 'matriz', title text NOT NULL,
 starts_on date NOT NULL, ends_on date NOT NULL, status text NOT NULL CHECK (status IN ('planned','active','ended')), election_id uuid, notes text NOT NULL DEFAULT '',
 revision bigint NOT NULL DEFAULT 1, updated_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(company_id,id));
CREATE TABLE auditar_sst.cipa_member_links(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 identity_id uuid NOT NULL REFERENCES auditar_sst.identities(id), mandate_id uuid NOT NULL, mandate_title text NOT NULL CHECK (length(mandate_title) BETWEEN 1 AND 200),
 cipa_role text NOT NULL CHECK (length(cipa_role) BETWEEN 1 AND 100), starts_on date NOT NULL, ends_on date NOT NULL, active boolean NOT NULL DEFAULT true,
 CHECK (ends_on>=starts_on), UNIQUE(company_id,mandate_id,id));
CREATE TABLE auditar_sst.cipa_member_profiles_v1(company_id uuid NOT NULL, mandate_id uuid NOT NULL, member_id uuid NOT NULL, worker_id text NOT NULL CHECK (length(worker_id) BETWEEN 1 AND 200),
 representation text NOT NULL CHECK (representation IN ('Empregador','Empregados','Designado')), job_title text NOT NULL DEFAULT '' CHECK (length(job_title)<=160),
 revision bigint NOT NULL CHECK (revision BETWEEN 1 AND 9007199254740991), confirmed_by uuid NOT NULL REFERENCES auditar_sst.identities(id), confirmed_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,mandate_id,member_id), FOREIGN KEY(company_id,mandate_id,member_id) REFERENCES auditar_sst.cipa_member_links(company_id,mandate_id,id));
CREATE TABLE auditar_sst.device_records(company_id uuid NOT NULL, table_name text NOT NULL, record_id text NOT NULL, deleted boolean NOT NULL DEFAULT false, payload jsonb,
 PRIMARY KEY(company_id,table_name,record_id));
CREATE TABLE auditar_sst.audit_events(id bigserial PRIMARY KEY, company_id uuid NOT NULL, actor_id uuid NOT NULL, event_type text NOT NULL, entity_type text NOT NULL,
 entity_id uuid NOT NULL, metadata jsonb NOT NULL DEFAULT '{}', created_at timestamptz NOT NULL DEFAULT now());
-- Technician T1 of company A; mandates and workers of A.
INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES('00000000-0000-4000-8000-0000000000d1','dddddddd-0000-4000-8000-0000000000d1','Técnico 1');
INSERT INTO auditar_sst.legacy_user_access VALUES('00000000-0000-4000-8000-0000000000d1','tec1','tecnico',true,false,'["qa-a"]','{}');
INSERT INTO auditar_sst.memberships VALUES('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000d1','technician',true);
INSERT INTO auditar_sst.cipa_mandates_v1(company_id,id,title,starts_on,ends_on,status,updated_by) VALUES
 ('11111111-1111-4111-8111-111111111111','5a000000-0000-4000-8000-000000000001','CIPA 2026/2027',current_date-30,current_date+300,'active','00000000-0000-4000-8000-0000000000d1'),
 ('11111111-1111-4111-8111-111111111111','5a000000-0000-4000-8000-000000000002','CIPA 2024/2025',current_date-700,current_date-335,'ended','00000000-0000-4000-8000-0000000000d1'),
 ('22222222-2222-4222-8222-222222222222','5b000000-0000-4000-8000-000000000001','CIPA B',current_date-30,current_date+300,'active','00000000-0000-4000-8000-0000000000aa');
INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,deleted,payload) VALUES
 ('11111111-1111-4111-8111-111111111111','workers','w-1',false,'{"name":"Maria Souza"}'),
 ('11111111-1111-4111-8111-111111111111','workers','w-2',false,'{"name":"João Lima"}'),
 ('11111111-1111-4111-8111-111111111111','workers','w-3',false,'{"name":"Ana Costa"}'),
 ('11111111-1111-4111-8111-111111111111','workers','w-del',true,NULL),
 ('22222222-2222-4222-8222-222222222222','workers','w-b',false,'{"name":"Bruno B"}');
-- T1's provider account is already linked to an identity.
INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES('dddddddd-0000-4000-8000-0000000000d1','Técnico 1','tec1@qa.test',true,false);
