-- Disposable local PostgreSQL service only. No real account, data or endpoint.
CREATE ROLE auditar_sst_api NOLOGIN;
CREATE SCHEMA auditar_sst;
GRANT USAGE ON SCHEMA auditar_sst TO auditar_sst_api;

CREATE TABLE auditar_sst.companies (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), legacy_id text UNIQUE NOT NULL, name text NOT NULL
);
CREATE TABLE auditar_sst.original_company_enrollment_v1 (
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies, enrolled_by uuid NOT NULL
);
CREATE TABLE auditar_sst.web_sync_company_gate_v1 (
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies, enabled boolean NOT NULL DEFAULT false
);
REVOKE ALL ON ALL TABLES IN SCHEMA auditar_sst FROM PUBLIC, auditar_sst_api;

-- Minimal fixture of the original contracts, not a replacement for the
-- production schema. Production v3 itself remains unchanged.
CREATE FUNCTION auditar_sst.require_global_admin() RETURNS uuid
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
BEGIN
 IF current_setting('qa.actor',true) IS DISTINCT FROM 'admin' THEN
  RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
 END IF;
 RETURN 'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'::uuid;
END $f$;
CREATE FUNCTION auditar_sst.original_company_create_v3(
 p_legacy_id text,p_name text,p_cnpj text,p_city text,p_uf text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE actor uuid:=auditar_sst.require_global_admin(); target uuid; created boolean;
BEGIN
 SELECT id INTO target FROM auditar_sst.companies WHERE legacy_id=p_legacy_id;
 created:=NOT FOUND;
 IF created THEN
  INSERT INTO auditar_sst.companies(legacy_id,name) VALUES(p_legacy_id,p_name) RETURNING id INTO target;
  INSERT INTO auditar_sst.original_company_enrollment_v1 VALUES(target,actor);
 ELSIF NOT EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 WHERE company_id=target) THEN
  RAISE EXCEPTION 'not enrolled' USING ERRCODE='42501';
 END IF;
 RETURN jsonb_build_object('ok',true,'created',created,'company',jsonb_build_object('id',target,'legacyId',p_legacy_id,'name',p_name));
END $f$;
REVOKE ALL ON FUNCTION auditar_sst.require_global_admin() FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.original_company_create_v3(text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_company_create_v3(text,text,text,text,text) TO auditar_sst_api;
