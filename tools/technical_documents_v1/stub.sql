-- Test-only stand-ins for the technical documents checks (local Postgres 16).
-- Reuses the real authority functions copied in the earlier stubs.
\ir ../panel_management_v1/stub.sql
-- Technicians: T1 in companies A and B (legacy id with characters the app
-- replaces by '_'), T2 in company A only. Company qa-d has no membership.
INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES
 ('00000000-0000-4000-8000-0000000000d1','dddddddd-0000-4000-8000-0000000000d1','Técnico 1'),
 ('00000000-0000-4000-8000-0000000000d2','dddddddd-0000-4000-8000-0000000000d2','Técnico 2'),
 ('00000000-0000-4000-8000-0000000000d3','dddddddd-0000-4000-8000-0000000000d3','Técnico inativo');
INSERT INTO auditar_sst.legacy_user_access VALUES
 ('00000000-0000-4000-8000-0000000000d1','tec.1@qa','tecnico',true,false,'["qa-a","qa-b"]','{}'),
 ('00000000-0000-4000-8000-0000000000d2','tec2','tecnico',true,false,'["qa-a"]','{}'),
 ('00000000-0000-4000-8000-0000000000d3','tec3','tecnico',false,false,'["qa-a"]','{}');
INSERT INTO auditar_sst.memberships VALUES
 ('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000d1','technician',true),
 ('22222222-2222-4222-8222-222222222222','00000000-0000-4000-8000-0000000000d1','technician',true),
 ('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000d2','technician',true),
 ('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000d3','technician',true);
