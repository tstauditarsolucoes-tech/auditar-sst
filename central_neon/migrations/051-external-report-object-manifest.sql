-- Homologation only. Additive shadow manifest; does not migrate or remove existing bytes.
CREATE TABLE auditar_sst.external_report_objects_v1 (
 company_id uuid NOT NULL,
 report_id uuid NOT NULL,
 sha256 text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
 size_bytes integer NOT NULL CHECK (size_bytes BETWEEN 16 AND 2097152),
 object_key text GENERATED ALWAYS AS ('companies/'||company_id::text||'/external-reports/'||report_id::text||'/'||sha256||'.pdf') STORED,
 verified_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 verified_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,report_id),
 UNIQUE(object_key),
 FOREIGN KEY(company_id,report_id) REFERENCES auditar_sst.external_reports_v1(company_id,id)
);
ALTER TABLE auditar_sst.external_report_objects_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.external_report_objects_v1 FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
CREATE FUNCTION auditar_sst.external_report_object_v1(c uuid,rid uuid,mode text,h text DEFAULT NULL,n integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); source_hash text; source_size int; row_ auditar_sst.external_report_objects_v1%ROWTYPE;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) OR c IS NULL OR rid IS NULL OR mode IS NULL OR mode NOT IN ('metadata','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- Only newly uploaded drafts qualify for explicit shadow-copy QA. No automatic historical migration.
 SELECT r.sha256,octet_length(r.data) INTO source_hash,source_size FROM auditar_sst.external_reports_v1 r WHERE r.company_id=c AND r.id=rid AND r.status='draft' AND r.created_at >= timestamptz '2026-12-08 16:16:39+00';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible draft not found' USING ERRCODE='P0002'; END IF;
 IF mode='record_verified' THEN
  IF h IS DISTINCT FROM source_hash OR n IS DISTINCT FROM source_size THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.external_report_objects_v1(company_id,report_id,sha256,size_bytes,verified_by) VALUES(c,rid,h,n,a) ON CONFLICT(company_id,report_id) DO NOTHING;
 END IF;
 SELECT * INTO row_ FROM auditar_sst.external_report_objects_v1 WHERE company_id=c AND report_id=rid;
 IF row_.report_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM source_hash OR row_.size_bytes IS DISTINCT FROM source_size) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'reportId',rid,'sha256',source_hash,'size',source_size,'objectKey','companies/'||c::text||'/external-reports/'||rid::text||'/'||source_hash||'.pdf','verified',row_.report_id IS NOT NULL);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.external_report_object_v1(uuid,uuid,text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.external_report_object_v1(uuid,uuid,text,text,integer) TO auditar_sst_api;
