-- Shadow copies of newly created external finding photos; original bytea stays authoritative.
CREATE TABLE auditar_sst.external_photo_objects_v1 (
 company_id uuid NOT NULL, finding_id uuid NOT NULL, asset_id uuid NOT NULL,
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 size_bytes integer NOT NULL CHECK(size_bytes BETWEEN 16 AND 524288),
 object_key text GENERATED ALWAYS AS ('companies/'||company_id::text||'/findings/'||finding_id::text||'/external-photos/'||asset_id::text||'/'||sha256||'.jpg') STORED,
 reserved_by uuid NOT NULL REFERENCES auditar_sst.identities(id), reserved_at timestamptz NOT NULL DEFAULT now(),
 verified_by uuid REFERENCES auditar_sst.identities(id), verified_at timestamptz,
 CHECK((verified_by IS NULL)=(verified_at IS NULL)),
 PRIMARY KEY(company_id,finding_id,asset_id), UNIQUE(object_key),
 FOREIGN KEY(company_id,finding_id,asset_id) REFERENCES auditar_sst.external_finding_photos_v1(company_id,finding_id,asset_id)
);
ALTER TABLE auditar_sst.external_photo_objects_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.external_photo_objects_v1 FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
CREATE FUNCTION auditar_sst.external_photo_object_v1(c uuid,fid uuid,aid uuid,mode text,h text DEFAULT NULL,n integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); src_hash text; src_size int; row_ auditar_sst.external_photo_objects_v1%ROWTYPE; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) OR c IS NULL OR fid IS NULL OR aid IS NULL OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761208,52);
  IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT p.sha256,octet_length(p.data) INTO src_hash,src_size
 FROM auditar_sst.external_finding_photos_v1 p JOIN auditar_sst.findings f ON f.company_id=p.company_id AND f.id=p.finding_id
 JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 JOIN auditar_sst.external_reports_v1 r ON r.company_id=i.company_id AND r.inspection_id=i.id AND r.id=p.report_id
 WHERE p.company_id=c AND p.finding_id=fid AND p.asset_id=aid AND p.created_at>=timestamptz '2026-12-08 16:16:39+00' AND f.status<>'archived' AND i.status='published' AND r.status='published';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible photo not found' USING ERRCODE='P0002'; END IF;
 IF mode<>'metadata' AND (h IS DISTINCT FROM src_hash OR n IS DISTINCT FROM src_size) THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO row_ FROM auditar_sst.external_photo_objects_v1 WHERE company_id=c AND finding_id=fid AND asset_id=aid;
 IF row_.asset_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM src_hash OR row_.size_bytes IS DISTINCT FROM src_size) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 IF mode='reserve' AND row_.asset_id IS NULL THEN
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.external_photo_objects_v1;
  IF total+n>536870912 OR company_total+n>52428800 THEN RAISE EXCEPTION 'photo quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.external_photo_objects_v1(company_id,finding_id,asset_id,sha256,size_bytes,reserved_by) VALUES(c,fid,aid,h,n,a) RETURNING * INTO row_;
 END IF;
 IF mode='record_verified' THEN
  IF row_.asset_id IS NULL THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;
  IF row_.verified_at IS NULL THEN
   UPDATE auditar_sst.external_photo_objects_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND finding_id=fid AND asset_id=aid RETURNING * INTO row_;
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'assetId',aid,'sha256',src_hash,'size',src_size,'objectKey','companies/'||c::text||'/findings/'||fid::text||'/external-photos/'||aid::text||'/'||src_hash||'.jpg','reserved',row_.asset_id IS NOT NULL,'verified',row_.verified_at IS NOT NULL);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.external_photo_object_v1(uuid,uuid,uuid,text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.external_photo_object_v1(uuid,uuid,uuid,text,text,integer) TO auditar_sst_api;
