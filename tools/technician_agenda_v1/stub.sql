-- Test-only bed for the technician agenda checks (local Postgres 16).
-- Reuses the documents bed: ADM with every company, T1 in A and B, T2 in A,
-- T3 inactive, clients C1-C3; company C inactive and D with no members.
\ir ../technical_documents_v1/stub.sql
-- ADM2: an administrator limited to company A (no all-companies flag).
INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES
 ('00000000-0000-4000-8000-0000000000a2','aaaaaaaa-0000-4000-8000-0000000000a2','ADM Restrito');
INSERT INTO auditar_sst.legacy_user_access VALUES
 ('00000000-0000-4000-8000-0000000000a2','adm2','admin',true,false,'["qa-a"]','{}');
INSERT INTO auditar_sst.memberships VALUES
 ('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000a2','auditar_admin',true);
