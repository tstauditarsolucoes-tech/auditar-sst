-- Homologation only; reserve budget before uploading, never remove historical files.
CREATE TABLE auditar_sst.external_report_object_reservations_v1 (
 company_id uuid NOT NULL,
 report_id uuid NOT NULL,
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 size_bytes integer NOT NULL CHECK(size_bytes BETWEEN 16 AND 2097152),
 reserved_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 reserved_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,report_id),
 FOREIGN KEY(company_id,report_id) REFERENCES auditar_sst.external_reports_v1(company_id,id)
);
ALTER TABLE auditar_sst.external_report_object_reservations_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.external_report_object_reservations_v1 FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
CREATE FUNCTION auditar_sst.reserve_external_report_object_v1(c uuid,rid uuid,h text,n integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); old auditar_sst.external_report_object_reservations_v1%ROWTYPE; source jsonb; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) OR c IS NULL OR rid IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- Global serialized reservation, including pending/orphan candidates.
 PERFORM pg_advisory_xact_lock(20761208,52);
 source:=auditar_sst.external_report_object_v1(c,rid,'metadata',NULL,NULL);
 IF h IS NULL OR h IS DISTINCT FROM source->>'sha256' OR n IS NULL OR n IS DISTINCT FROM (source->>'size')::integer THEN RAISE EXCEPTION 'reservation mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO old FROM auditar_sst.external_report_object_reservations_v1 WHERE company_id=c AND report_id=rid;
 IF old.report_id IS NOT NULL THEN
  IF old.sha256 IS DISTINCT FROM h OR old.size_bytes IS DISTINCT FROM n THEN RAISE EXCEPTION 'reservation conflict' USING ERRCODE='23514'; END IF;
 ELSE
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.external_report_object_reservations_v1;
  IF total+n>1073741824 OR company_total+n>104857600 THEN RAISE EXCEPTION 'storage quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.external_report_object_reservations_v1(company_id,report_id,sha256,size_bytes,reserved_by) VALUES(c,rid,h,n,a);
 END IF;
 RETURN jsonb_build_object('ok',true,'reserved',true,'companyId',c,'reportId',rid,'sha256',h,'size',n);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.reserve_external_report_object_v1(uuid,uuid,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.reserve_external_report_object_v1(uuid,uuid,text,integer) TO auditar_sst_api;
