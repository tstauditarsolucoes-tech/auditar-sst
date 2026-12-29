-- Homologation return of 20261229-r2-primary-companies.sql to 20261228 (QA fixture only).
-- R2-only rows of the QA fixture stay valid under 20261228.
BEGIN;
DO $guard$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id='edc46cd9-3b25-4b80-9a01-21218d7def89' AND name='QA FICTÍCIA B — NÃO OPERACIONAL')
 THEN RAISE EXCEPTION 'isolated QA fixture required' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 WHERE data IS NULL AND company_id<>'edc46cd9-3b25-4b80-9a01-21218d7def89')
 THEN RAISE EXCEPTION 'rehydrate rows of other companies first' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)')) IS DISTINCT FROM 'ea7811b8e156888f7a1f8d0b609e666c'
 OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)')) IS DISTINCT FROM '583534c3d945aa483e999692c546889f'
 THEN RAISE EXCEPTION 'unexpected R2 primary state' USING ERRCODE='55000'; END IF;
END $guard$;
CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_v1(c uuid, r text, k text, aid uuid, m text, h text, n integer, mode text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.private_media_pilot_v1%ROWTYPE; rec auditar_sst.r2_shadow_receipts_v1%ROWTYPE;
 key_ text; used bigint; total bigint; company_total bigint; created boolean:=false;
BEGIN
 IF c IS DISTINCT FROM 'edc46cd9-3b25-4b80-9a01-21218d7def89'::uuid OR a IS NULL
 OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false)
 OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND name='QA FICTÍCIA B — NÃO OPERACIONAL')
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR r LIKE 'ronda-%' OR aid IS NULL OR k IS NULL OR m IS NULL
 OR NOT ((k='photo' AND m IN ('image/jpeg','image/png','image/webp')) OR (k='signature' AND m IN ('image/jpeg','image/png')) OR (k='pdf' AND m='application/pdf'))
 OR h IS NULL OR h !~ '^[0-9a-f]{64}$' OR n IS NULL OR n NOT BETWEEN 1 AND 3145728
 OR mode IS NULL OR mode NOT IN ('reserve','record_verified') THEN RAISE EXCEPTION 'invalid media' USING ERRCODE='22023'; END IF;
 -- Serialize R2 reservations globally, then the existing company quota.
 PERFORM pg_advisory_xact_lock(20761209,91);
 PERFORM 1 FROM auditar_sst.companies WHERE id=c AND name='QA FICTÍCIA B — NÃO OPERACIONAL' FOR UPDATE;
 IF NOT FOUND OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false)
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 key_:='companies/'||c::text||'/inspections/'||r||'/'||k||'/'||aid::text||'/'||h;
 SELECT * INTO src FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid;
 IF FOUND THEN
  IF src.mime IS DISTINCT FROM m OR src.checksum IS DISTINCT FROM h OR coalesce(src.r2_size_bytes,octet_length(src.data)) IS DISTINCT FROM n
  THEN RAISE EXCEPTION 'immutable asset conflict' USING ERRCODE='23505'; END IF;
  IF src.data IS NOT NULL THEN
   IF mode<>'reserve' THEN RAISE EXCEPTION 'legacy asset' USING ERRCODE='23514'; END IF;
   RETURN jsonb_build_object('ok',true,'legacy',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'mime',m,'sha256',h,'size',n,'objectKey',key_);
  END IF;
 ELSE
  IF mode<>'reserve' THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;
  SELECT coalesce(sum(coalesce(p.r2_size_bytes,octet_length(p.data))),0) INTO used FROM auditar_sst.private_media_pilot_v1 p WHERE company_id=c;
  used:=used+(SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.ronda_private_media_v1 WHERE company_id=c);
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.r2_shadow_receipts_v1;
  IF used+n>31457280 OR total+n>536870912 OR company_total+n>31457280 THEN RAISE EXCEPTION 'media quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id,mime,checksum,data,r2_size_bytes,created_by)
   VALUES(c,r,k,aid,m,h,NULL,n,a);
  INSERT INTO auditar_sst.r2_shadow_receipts_v1(company_id,object_key,sha256,size_bytes,reserved_by)
   VALUES(c,key_,h,n,a);
  created:=true;
 END IF;
 SELECT * INTO rec FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_ FOR UPDATE;
 IF NOT FOUND OR rec.sha256 IS DISTINCT FROM h OR rec.size_bytes IS DISTINCT FROM n
 THEN RAISE EXCEPTION 'invalid reservation' USING ERRCODE='23514'; END IF;
 IF mode='record_verified' AND rec.verified_at IS NULL THEN
  UPDATE auditar_sst.r2_shadow_receipts_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND object_key=key_ RETURNING * INTO rec;
 END IF;
 RETURN jsonb_build_object('ok',true,'legacy',false,'provider','cloudflare-r2','companyId',c,'recordId',r,'kind',k,'assetId',aid,'mime',m,'sha256',h,'size',n,'objectKey',key_,'created',created,'reserved',true,'verified',rec.verified_at IS NOT NULL);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text) TO auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_restore_v1(c uuid, r text, k text, aid uuid, b bytea)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.private_media_pilot_v1%ROWTYPE;
BEGIN
 IF c IS DISTINCT FROM 'edc46cd9-3b25-4b80-9a01-21218d7def89'::uuid OR a IS NULL
 OR NOT coalesce(auditar_sst.company_role(c)='auditar_admin',false) OR NOT coalesce(auditar_sst.staff_access(a,c),false)
 OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(20761209,91);
 PERFORM 1 FROM auditar_sst.companies WHERE id=c AND name='QA FICTÍCIA B — NÃO OPERACIONAL' FOR UPDATE;
 IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(c)='auditar_admin',false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false)
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO src FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid FOR UPDATE;
 IF NOT FOUND OR b IS NULL OR src.checksum IS DISTINCT FROM encode(sha256(b),'hex')
 OR coalesce(src.r2_size_bytes,octet_length(src.data)) IS DISTINCT FROM octet_length(b) THEN RAISE EXCEPTION 'invalid restoration' USING ERRCODE='23514'; END IF;
 IF src.data IS NOT NULL THEN RETURN src.data=b; END IF;
 UPDATE auditar_sst.private_media_pilot_v1 SET data=b,r2_size_bytes=NULL WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid;
 RETURN true;
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea) TO auditar_sst_api;
DROP FUNCTION auditar_sst.r2_primary_enabled_v1(uuid);
DROP TABLE auditar_sst.r2_primary_settings_v1;
DROP TABLE auditar_sst.r2_primary_companies_v1;
COMMIT;
