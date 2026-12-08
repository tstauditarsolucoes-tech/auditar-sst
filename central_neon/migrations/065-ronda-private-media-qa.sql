-- QA only, same Central database. Separate namespace prevents conventional
-- inspection assets from colliding with Ronda assets. Not a public upload route.
CREATE TABLE IF NOT EXISTS auditar_sst.ronda_private_media_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 record_id text NOT NULL CHECK(record_id ~ '^ronda-[0-9a-f-]{36}$'),
 asset_id uuid NOT NULL,
 mime text NOT NULL CHECK(mime IN ('image/jpeg','image/png')),
 checksum text NOT NULL CHECK(checksum ~ '^[a-f0-9]{64}$'),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 4 AND 3145728),
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,record_id,asset_id),
 CHECK(checksum=encode(sha256(data),'hex'))
);
ALTER TABLE auditar_sst.ronda_private_media_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.ronda_private_media_v1 FROM PUBLIC,auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.ronda_photo_put_v1(c uuid,r text,a uuid,m text,h text,b bytea)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $put$
DECLARE old auditar_sst.ronda_private_media_v1%ROWTYPE; used bigint;
BEGIN
 IF b IS NULL OR octet_length(b) NOT BETWEEN 4 AND 3145728 OR h IS NULL OR h<>encode(sha256(b),'hex') OR m IS NULL
 OR NOT ((m='image/jpeg' AND substring(b from 1 for 3)=decode('ffd8ff','hex') AND substring(b from octet_length(b)-1 for 2)=decode('ffd9','hex'))
 OR (m='image/png' AND substring(b from 1 for 8)=decode('89504e470d0a1a0a','hex'))) THEN RAISE EXCEPTION 'invalid photo' USING ERRCODE='22023'; END IF;
 IF NOT auditar_sst.ronda_photo_allowed_v1(c,r,a,m,h,octet_length(b)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT auditar_sst.ronda_photo_allowed_v1(c,r,a,m,h,octet_length(b)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.ronda_private_media_v1 p WHERE p.company_id=c AND p.record_id=r AND p.asset_id=a;
 IF FOUND THEN
  IF old.mime=m AND old.checksum=h AND old.data=b THEN RETURN 'exists'; END IF;
  RAISE EXCEPTION 'immutable asset conflict' USING ERRCODE='23505';
 END IF;
 SELECT coalesce(sum(octet_length(p.data)),0) INTO used FROM auditar_sst.ronda_private_media_v1 p WHERE p.company_id=c;
 used:=used+(SELECT coalesce(sum(octet_length(p.data)),0) FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c);
 IF used+octet_length(b)>31457280 THEN RAISE EXCEPTION 'QA quota exceeded' USING ERRCODE='54000'; END IF;
 INSERT INTO auditar_sst.ronda_private_media_v1(company_id,record_id,asset_id,mime,checksum,data,created_by)
 VALUES(c,r,a,m,h,b,auditar_sst.actor_id());
 RETURN 'created';
END $put$;
CREATE OR REPLACE FUNCTION auditar_sst.ronda_photo_get_v1(c uuid,r text,a uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $get$
DECLARE p auditar_sst.ronda_private_media_v1%ROWTYPE;
BEGIN
 SELECT * INTO p FROM auditar_sst.ronda_private_media_v1 x WHERE x.company_id=c AND x.record_id=r AND x.asset_id=a;
 IF NOT FOUND OR NOT auditar_sst.ronda_photo_allowed_v1(c,r,a,p.mime,p.checksum,octet_length(p.data)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('meta',jsonb_build_object('companyId',c,'recordId',r,'kind','photo','assetId',a,'mime',p.mime,'sha256',p.checksum,'size',octet_length(p.data)),'base64',encode(p.data,'base64'));
END $get$;
REVOKE ALL ON FUNCTION auditar_sst.ronda_photo_put_v1(uuid,text,uuid,text,text,bytea),auditar_sst.ronda_photo_get_v1(uuid,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.ronda_photo_put_v1(uuid,text,uuid,text,text,bytea),auditar_sst.ronda_photo_get_v1(uuid,text,uuid) TO auditar_sst_api;
