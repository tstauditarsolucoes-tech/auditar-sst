\set ON_ERROR_STOP on
-- Extends the disposable finalization fixture. Synthetic storage metadata only.
ALTER TABLE auditar_sst.inspections ADD UNIQUE(company_id,id);
CREATE TABLE auditar_sst.identities(id uuid PRIMARY KEY);
CREATE TABLE auditar_sst.legacy_user_access(identity_id uuid PRIMARY KEY,legacy_role text,legacy_active boolean,permissions jsonb);
INSERT INTO auditar_sst.identities VALUES ('cccccccc-cccc-4ccc-accc-cccccccccccc'),('dddddddd-dddd-4ddd-addd-dddddddddddd'),('eeeeeeee-eeee-4eee-aeee-eeeeeeeeeeee');
INSERT INTO auditar_sst.legacy_user_access VALUES
 ('cccccccc-cccc-4ccc-accc-cccccccccccc','tecnico',true,'{}'),
 ('dddddddd-dddd-4ddd-addd-dddddddddddd','cliente',true,'{"relatorios":true}'),
 ('eeeeeeee-eeee-4eee-aeee-eeeeeeeeeeee','cliente',true,'{"relatorios":true}');
CREATE OR REPLACE FUNCTION auditar_sst.company_role(p uuid) RETURNS text LANGUAGE sql STABLE AS $$
 SELECT CASE WHEN p='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa' AND auditar_sst.actor_id()='cccccccc-cccc-4ccc-accc-cccccccccccc' THEN 'technician'
 WHEN p='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa' AND auditar_sst.actor_id()='dddddddd-dddd-4ddd-addd-dddddddddddd' THEN 'client'
 WHEN p='bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb' AND auditar_sst.actor_id()='eeeeeeee-eeee-4eee-aeee-eeeeeeeeeeee' THEN 'client' ELSE NULL END
$$;
CREATE FUNCTION auditar_sst.can_view_inspection(c uuid,i uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT auditar_sst.company_role(c) IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published') $$;
INSERT INTO auditar_sst.inspections(id,company_id,legacy_id,title,status) VALUES
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','final','QA final','published'),
 ('22222222-2222-4222-8222-222222222222','aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','draft','QA draft','published'),
 ('33333333-3333-4333-8333-333333333333','bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb','other-company','QA other','published');
