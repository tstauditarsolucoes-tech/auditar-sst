-- Test-only local Postgres 16. No customer data or external services.
\ir ../client_invite_v1/stub.sql
CREATE TABLE auditar_sst.business_groups(id uuid PRIMARY KEY,name text NOT NULL,active boolean NOT NULL DEFAULT true);
CREATE TABLE auditar_sst.business_units(id uuid PRIMARY KEY,group_id uuid NOT NULL REFERENCES auditar_sst.business_groups(id),company_id uuid REFERENCES auditar_sst.companies(id),cnpj text NOT NULL,n text NOT NULL,active boolean NOT NULL DEFAULT true);
CREATE TABLE auditar_sst.fixture_archived(company_id uuid PRIMARY KEY);
CREATE FUNCTION auditar_sst.panel_session_v1() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $$ SELECT coalesce((SELECT jsonb_build_object('ok',true,'role',l.legacy_role,'globalAdmin',l.legacy_role='admin' AND l.all_companies) FROM auditar_sst.legacy_user_access l WHERE identity_id=auditar_sst.actor_id() AND l.legacy_active),'{"ok":false}') $$;
CREATE FUNCTION auditar_sst.original_visible_catalog_v1(c uuid,full_data boolean) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $$ DECLARE out_ jsonb; BEGIN
 PERFORM auditar_sst.require_global_admin();
 IF c IS NOT NULL THEN
  SELECT jsonb_build_object('ok',true,'company',jsonb_build_object('id',x.id)) INTO out_ FROM auditar_sst.companies x WHERE x.id=c AND x.active AND NOT EXISTS(SELECT 1 FROM auditar_sst.fixture_archived z WHERE z.company_id=x.id);
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 ELSE
  SELECT jsonb_build_object('ok',true,'companies',coalesce(jsonb_agg(jsonb_build_object('id',x.id)),'[]'::jsonb)) INTO out_ FROM auditar_sst.companies x WHERE x.active AND NOT EXISTS(SELECT 1 FROM auditar_sst.fixture_archived z WHERE z.company_id=x.id);
 END IF;
 RETURN out_;
END $$;
INSERT INTO auditar_sst.business_groups VALUES('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','QA A',true),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','QA B',true);
INSERT INTO auditar_sst.business_units VALUES
 ('aaaaaaaa-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','11111111111111','QA A',true),
 ('bbbbbbbb-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','22222222222222','QA B',true),
 ('bbbbbbbb-0000-4000-8000-000000000003','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',NULL,'33333333333333','QA unlinked',true);
INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES
 ('cccccccc-0000-4000-8000-000000000001','qa-client','Cliente QA'),
 ('cccccccc-0000-4000-8000-000000000002','qa-tech','Técnico QA'),
 ('cccccccc-0000-4000-8000-000000000003','qa-admin-limited','ADM local QA');
INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES
 ('cccccccc-0000-4000-8000-000000000001','client','cliente',true,false,'[]','{}'),
 ('cccccccc-0000-4000-8000-000000000002','tech','tecnico',true,true,'[]','{}'),
 ('cccccccc-0000-4000-8000-000000000003','limited','admin',true,false,'[]','{}');
