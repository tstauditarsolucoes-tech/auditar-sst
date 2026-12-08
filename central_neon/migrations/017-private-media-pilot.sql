-- Auditar SST: restricted PostgreSQL media storage for homologation only.
-- No public URLs; no direct grants to the API role. 30 MiB/company pilot quota.
CREATE TABLE IF NOT EXISTS auditar_sst.private_media_pilot_v1 (
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 record_id text NOT NULL CHECK(record_id ~ '^[A-Za-z0-9_-]{1,120}$'),
 kind text NOT NULL CHECK(kind IN ('photo','signature','pdf')),
 asset_id uuid NOT NULL,
 mime text NOT NULL CHECK((kind='pdf' AND mime='application/pdf') OR
  (kind='signature' AND mime IN ('image/png','image/jpeg')) OR
  (kind='photo' AND mime IN ('image/png','image/jpeg','image/webp'))),
 checksum text NOT NULL CHECK(checksum ~ '^[0-9a-f]{64}$'),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 1 AND 3145728),
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,record_id,kind,asset_id),
 CHECK(checksum=encode(sha256(data),'hex'))
);
ALTER TABLE auditar_sst.private_media_pilot_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.private_media_pilot_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.private_media_allowed_v1(c uuid,r text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO pg_catalog,auditar_sst
AS $$
 SELECT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l
  WHERE l.identity_id=auditar_sst.actor_id() AND l.legacy_active AND l.legacy_role IN ('admin','tecnico'))
 AND EXISTS(SELECT 1 FROM auditar_sst.device_records d
  WHERE d.company_id=c AND d.table_name='inspections' AND d.record_id=r AND NOT d.deleted)
$$;
CREATE OR REPLACE FUNCTION auditar_sst.private_media_put_v1(c uuid,r text,k text,a uuid,m text,h text,b bytea)
 RETURNS text LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO pg_catalog,auditar_sst
AS $$
DECLARE used_bytes bigint;
BEGIN
 IF NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF a IS NULL OR r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR k IS NULL OR k NOT IN ('photo','signature','pdf')
  OR m IS NULL OR h IS NULL OR b IS NULL OR octet_length(b) NOT BETWEEN 1 AND 3145728
  OR h<>encode(sha256(b),'hex') THEN RAISE EXCEPTION 'invalid media' USING ERRCODE='22023'; END IF;
 -- Serialize quota and immutable insertion by company, recheck after lock.
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=r AND p.kind=k AND p.asset_id=a) THEN RETURN 'exists'; END IF;
 SELECT coalesce(sum(octet_length(p.data)),0) INTO used_bytes FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c;
 IF used_bytes+octet_length(b)>31457280 THEN RAISE EXCEPTION 'pilot quota exceeded' USING ERRCODE='54000'; END IF;
 INSERT INTO auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id,mime,checksum,data,created_by)
 VALUES(c,r,k,a,m,h,b,auditar_sst.actor_id());
 RETURN 'created';
END $$;
CREATE OR REPLACE FUNCTION auditar_sst.private_media_get_v1(c uuid,r text,k text,a uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO pg_catalog,auditar_sst
AS $$
DECLARE result jsonb;
BEGIN
 IF NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('meta',jsonb_build_object('companyId',p.company_id,'recordId',p.record_id,
  'kind',p.kind,'assetId',p.asset_id,'mime',p.mime,'size',octet_length(p.data),'sha256',p.checksum),
  'base64',encode(p.data,'base64')) INTO result
 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=r AND p.kind=k AND p.asset_id=a;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION auditar_sst.private_media_allowed_v1(uuid,text),
 auditar_sst.private_media_put_v1(uuid,text,text,uuid,text,text,bytea),
 auditar_sst.private_media_get_v1(uuid,text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.private_media_allowed_v1(uuid,text),
 auditar_sst.private_media_put_v1(uuid,text,text,uuid,text,text,bytea),
 auditar_sst.private_media_get_v1(uuid,text,text,uuid) TO auditar_sst_api;
