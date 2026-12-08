-- Homologation only: additive private storage reservations for new internal inspections and correction evidence.
CREATE TABLE auditar_sst.internal_media_objects_v1 (
 company_id uuid NOT NULL, record_id text NOT NULL, kind text NOT NULL CHECK(kind IN ('photo','pdf')), asset_id uuid NOT NULL,
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'), mime text NOT NULL CHECK((kind='photo' AND mime IN ('image/jpeg','image/png','image/webp')) OR (kind='pdf' AND mime='application/pdf')),
 size_bytes integer NOT NULL CHECK(size_bytes BETWEEN 1 AND 3145728),
 reserved_by uuid NOT NULL REFERENCES auditar_sst.identities(id), reserved_at timestamptz NOT NULL DEFAULT now(),
 verified_by uuid REFERENCES auditar_sst.identities(id), verified_at timestamptz,
 CHECK((verified_by IS NULL)=(verified_at IS NULL)),
 PRIMARY KEY(company_id,record_id,kind,asset_id),
 FOREIGN KEY(company_id,record_id,kind,asset_id) REFERENCES auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id)
);
ALTER TABLE auditar_sst.internal_media_objects_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.internal_media_objects_v1 FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
CREATE TABLE auditar_sst.correction_media_objects_v1 (
 company_id uuid NOT NULL, correction_id uuid NOT NULL, kind text NOT NULL CHECK(kind IN ('before','after')),
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'), size_bytes integer NOT NULL CHECK(size_bytes BETWEEN 16 AND 524288),
 reserved_by uuid NOT NULL REFERENCES auditar_sst.identities(id), reserved_at timestamptz NOT NULL DEFAULT now(),
 verified_by uuid REFERENCES auditar_sst.identities(id), verified_at timestamptz,
 CHECK((verified_by IS NULL)=(verified_at IS NULL)),
 PRIMARY KEY(company_id,correction_id,kind),
 FOREIGN KEY(company_id,correction_id,kind) REFERENCES auditar_sst.finding_correction_photos_v1(company_id,correction_id,kind)
);
ALTER TABLE auditar_sst.correction_media_objects_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.correction_media_objects_v1 FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
CREATE FUNCTION auditar_sst.internal_media_object_v1(c uuid,r text,k text,aid uuid,mode text,h text DEFAULT NULL,n integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.private_media_pilot_v1%ROWTYPE; row_ auditar_sst.internal_media_objects_v1%ROWTYPE; sz integer; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) OR r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR k IS NULL OR k NOT IN ('photo','pdf') OR aid IS NULL OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761208,52);
  IF NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO src FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND created_at>=timestamptz '2026-12-08 16:16:39+00';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible media not found' USING ERRCODE='P0002'; END IF;
 sz:=octet_length(src.data);
 IF mode<>'metadata' AND (h IS DISTINCT FROM src.checksum OR n IS DISTINCT FROM sz) THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO row_ FROM auditar_sst.internal_media_objects_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid;
 IF row_.asset_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM src.checksum OR row_.size_bytes IS DISTINCT FROM sz OR row_.mime IS DISTINCT FROM src.mime) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 IF mode='reserve' AND row_.asset_id IS NULL THEN
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.internal_media_objects_v1;
  IF total+n>536870912 OR company_total+n>31457280 THEN RAISE EXCEPTION 'media quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.internal_media_objects_v1(company_id,record_id,kind,asset_id,sha256,mime,size_bytes,reserved_by) VALUES(c,r,k,aid,h,src.mime,n,a) RETURNING * INTO row_;
 END IF;
 IF mode='record_verified' THEN
  IF row_.asset_id IS NULL THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;
  IF row_.verified_at IS NULL THEN UPDATE auditar_sst.internal_media_objects_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid RETURNING * INTO row_; END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'sha256',src.checksum,'mime',src.mime,'size',sz,'objectKey','companies/'||c::text||'/inspections/'||r||'/'||k||'/'||aid::text||'/'||src.checksum,'reserved',row_.asset_id IS NOT NULL,'verified',row_.verified_at IS NOT NULL);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.internal_media_object_v1(uuid,text,text,uuid,text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.internal_media_object_v1(uuid,text,text,uuid,text,text,integer) TO auditar_sst_api;
CREATE FUNCTION auditar_sst.correction_media_object_v1(c uuid,fid uuid,cid uuid,k text,mode text,h text DEFAULT NULL,n integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.finding_correction_photos_v1%ROWTYPE; row_ auditar_sst.correction_media_objects_v1%ROWTYPE; sz integer; total bigint; company_total bigint;
BEGIN
 -- Copy is staff-only; original client submission and technical review remain unchanged.
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR fid IS NULL OR cid IS NULL OR k IS NULL OR k NOT IN ('before','after') OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761208,52);
  IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT z.* INTO src FROM auditar_sst.finding_correction_photos_v1 z JOIN auditar_sst.corrections x ON x.company_id=z.company_id AND x.id=z.correction_id
 JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE z.company_id=c AND z.correction_id=cid AND z.kind=k AND x.finding_id=fid AND f.status<>'archived' AND i.status='published' AND z.created_at>=timestamptz '2026-12-08 16:16:39+00';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible correction photo not found' USING ERRCODE='P0002'; END IF;
 sz:=octet_length(src.data);
 IF mode<>'metadata' AND (h IS DISTINCT FROM src.sha256 OR n IS DISTINCT FROM sz) THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO row_ FROM auditar_sst.correction_media_objects_v1 WHERE company_id=c AND correction_id=cid AND kind=k;
 IF row_.correction_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM src.sha256 OR row_.size_bytes IS DISTINCT FROM sz) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 IF mode='reserve' AND row_.correction_id IS NULL THEN
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.correction_media_objects_v1;
  IF total+n>536870912 OR company_total+n>52428800 THEN RAISE EXCEPTION 'correction quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.correction_media_objects_v1(company_id,correction_id,kind,sha256,size_bytes,reserved_by) VALUES(c,cid,k,h,n,a) RETURNING * INTO row_;
 END IF;
 IF mode='record_verified' THEN
  IF row_.correction_id IS NULL THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;
  IF row_.verified_at IS NULL THEN UPDATE auditar_sst.correction_media_objects_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND correction_id=cid AND kind=k RETURNING * INTO row_; END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'correctionId',cid,'kind',k,'sha256',src.sha256,'mime','image/jpeg','size',sz,'objectKey','companies/'||c::text||'/findings/'||fid::text||'/corrections/'||cid::text||'/'||k||'/'||src.sha256||'.jpg','reserved',row_.correction_id IS NOT NULL,'verified',row_.verified_at IS NOT NULL);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.correction_media_object_v1(uuid,uuid,uuid,text,text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.correction_media_object_v1(uuid,uuid,uuid,text,text,text,integer) TO auditar_sst_api;
