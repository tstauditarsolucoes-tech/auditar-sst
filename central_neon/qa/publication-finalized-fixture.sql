\set ON_ERROR_STOP on
-- Disposable, synthetic PostgreSQL only. No production connections or records.
CREATE SCHEMA auditar_sst;
CREATE ROLE auditar_sst_api NOLOGIN;
CREATE TABLE auditar_sst.companies(id uuid PRIMARY KEY);
CREATE TABLE auditar_sst.device_records(company_id uuid NOT NULL,table_name text NOT NULL,record_id text NOT NULL,server_version bigint NOT NULL,payload jsonb NOT NULL,deleted boolean NOT NULL DEFAULT false,PRIMARY KEY(company_id,table_name,record_id));
CREATE TABLE auditar_sst.sync_operations(company_id uuid,actor_id uuid,operation_id uuid,request_hash text NOT NULL,response jsonb NOT NULL,PRIMARY KEY(company_id,actor_id,operation_id));
CREATE TABLE auditar_sst.inspections(id uuid DEFAULT gen_random_uuid() PRIMARY KEY,company_id uuid,legacy_id text,title text,site text,inspected_at timestamptz,author_id uuid,status text,UNIQUE(company_id,legacy_id));
CREATE TABLE auditar_sst.findings(company_id uuid,inspection_id uuid REFERENCES auditar_sst.inspections(id),legacy_id text,title text,description text,recommendation text,priority text,due_at timestamptz,PRIMARY KEY(company_id,inspection_id,legacy_id));
CREATE TABLE auditar_sst.audit_events(company_id uuid,actor_id uuid,event_type text,entity_type text,entity_id uuid,metadata jsonb);
CREATE FUNCTION auditar_sst.actor_id() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('qa.actor',true),'')::uuid $$;
CREATE FUNCTION auditar_sst.company_role(p uuid) RETURNS text LANGUAGE sql STABLE AS $$ SELECT CASE WHEN p='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'::uuid THEN 'technician' ELSE 'client' END $$;
CREATE FUNCTION auditar_sst.staff_access(a uuid,p uuid) RETURNS boolean LANGUAGE sql STABLE AS $$ SELECT a='cccccccc-cccc-4ccc-accc-cccccccccccc'::uuid AND p='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'::uuid $$;
INSERT INTO auditar_sst.companies VALUES ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb');
INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,server_version,payload) VALUES
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','inspections','draft',11,'{"status":"Em andamento"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','inspections','without-status',12,'{}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','inspections','final',13,'{"status":"Finalizada"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','non_conformities','nc1',14,'{"inspection_id":"final"}'),
 ('bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb','inspections','other-company',15,'{"status":"Finalizada"}');
-- Existing grant and signature produced by original deployment; seed with exact-shaped placeholder.
CREATE FUNCTION auditar_sst.publish_synced_inspection(p_company uuid,p_record text,p_version bigint,p_data jsonb,p_findings jsonb,p_operation uuid,p_hash text)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$ SELECT '{}'::jsonb $$;
REVOKE ALL ON FUNCTION auditar_sst.publish_synced_inspection(uuid,text,bigint,jsonb,jsonb,uuid,text) FROM PUBLIC;
GRANT USAGE ON SCHEMA auditar_sst TO auditar_sst_api;
GRANT EXECUTE ON FUNCTION auditar_sst.publish_synced_inspection(uuid,text,bigint,jsonb,jsonb,uuid,text) TO auditar_sst_api;
