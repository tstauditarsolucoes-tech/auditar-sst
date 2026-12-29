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

-- Exercise the real previously integrated manual schema, not a simplified replica.
\ir ../../central_neon/migrations/20261228-original-group-manual.sql
INSERT INTO auditar_sst.original_group_manual_records_v1(id,group_id,unit_id,scope_company_id,scope_cnpj,kind,payload,status,created_by,published_at)
VALUES
 ('04000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','11111111111111','visit','{"type":"Publicada","date":"2026-12-29","secret":"not projected"}','published','00000000-0000-4000-8000-0000000000aa',now()),
 ('04000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','11111111111111','visit','{"type":"Rascunho"}','draft','00000000-0000-4000-8000-0000000000aa',NULL),
 ('04000000-0000-4000-8000-000000000003','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbbb-0000-4000-8000-000000000002','22222222-2222-4222-8222-222222222222','22222222222222','visit','{"type":"Outra unidade"}','published','00000000-0000-4000-8000-0000000000aa',now());
INSERT INTO auditar_sst.original_group_manual_media_v1(id,record_id,group_id,unit_id,kind,filename,mime,size_bytes,sha256,object_key,reserved_by,verified_at)
VALUES('05000000-0000-4000-8000-000000000001','04000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','report','qa.pdf','application/pdf',32,repeat('d',64),
 'groups/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/units/aaaaaaaa-0000-4000-8000-000000000001/manual/04000000-0000-4000-8000-000000000001/report/'||repeat('d',64)||'.pdf','00000000-0000-4000-8000-0000000000aa',now());
UPDATE auditar_sst.original_group_manual_records_v1 SET current_media_id='05000000-0000-4000-8000-000000000001' WHERE id='04000000-0000-4000-8000-000000000001';
-- Only approved, verified current evidence for a visible record is readable.
INSERT INTO auditar_sst.original_group_manual_records_v1(id,group_id,unit_id,scope_company_id,scope_cnpj,kind,payload,status,evidence_status,created_by)
VALUES
 ('04000000-0000-4000-8000-000000000004','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','11111111111111','action','{"title":"Aprovada"}','concluida','approved','00000000-0000-4000-8000-0000000000aa'),
 ('04000000-0000-4000-8000-000000000005','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','11111111111111','action','{"title":"Pendente"}','aguardando_verificacao','pending','00000000-0000-4000-8000-0000000000aa');
INSERT INTO auditar_sst.original_group_manual_media_v1(id,record_id,group_id,unit_id,kind,filename,mime,size_bytes,sha256,object_key,reserved_by,verified_at,review_status)
SELECT media_id::uuid,rec_id::uuid,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','evidence','qa.jpg','image/jpeg',32,repeat(ch,64),
 'groups/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/units/aaaaaaaa-0000-4000-8000-000000000001/manual/'||rec_id||'/evidence/'||repeat(ch,64)||'.jpg','00000000-0000-4000-8000-0000000000aa',now(),review
FROM (VALUES ('05000000-0000-4000-8000-000000000004','04000000-0000-4000-8000-000000000004','e','approved'),('05000000-0000-4000-8000-000000000005','04000000-0000-4000-8000-000000000005','f',NULL)) AS v(media_id,rec_id,ch,review);
UPDATE auditar_sst.original_group_manual_records_v1 r SET current_media_id=m.id FROM auditar_sst.original_group_manual_media_v1 m WHERE r.id=m.record_id AND r.kind='action';
