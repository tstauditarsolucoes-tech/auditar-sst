-- Apply after 091, homologation only. Add signatures and serialized R2 receipt quotas; no grant or historical transfer.
CREATE OR REPLACE FUNCTION auditar_sst.r2_shadow_receipt_v1(c uuid,family text,r text,aid uuid,fid uuid,k text,mode text,h text,n integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); m jsonb; key_ text; hash_ text; size_ integer; rec auditar_sst.r2_shadow_receipts_v1%ROWTYPE; sig auditar_sst.private_media_pilot_v1%ROWTYPE; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR c IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761209,91);
  IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 -- Existing metadata functions independently authorize source and enforce eligibility.
 -- Never call their reserve or record_verified modes for R2.
 CASE family
 WHEN 'report' THEN
  IF aid IS NULL OR r IS NOT NULL OR fid IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.external_report_object_v1(c,aid,'metadata',NULL,NULL);
 WHEN 'photo' THEN
  IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.external_photo_object_v1(c,fid,aid,'metadata',NULL,NULL);
 WHEN 'internal' THEN
  IF aid IS NULL OR r IS NULL OR fid IS NOT NULL OR k IS NULL OR k NOT IN ('photo','pdf','signature') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  IF k='signature' THEN
   IF r !~ '^[A-Za-z0-9_-]{1,120}
 WHEN 'correction' THEN
  IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NULL OR k NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.correction_media_object_v1(c,fid,aid,k,'metadata',NULL,NULL);
 ELSE RAISE EXCEPTION 'invalid family' USING ERRCODE='22023';
 END CASE;
 key_:=m->>'objectKey'; hash_:=m->>'sha256'; size_:=(m->>'size')::integer;
 IF m->>'ok' IS DISTINCT FROM 'true' OR m->>'companyId' IS DISTINCT FROM c::text OR key_ IS NULL OR key_ NOT LIKE 'companies/'||c::text||'/%' OR hash_ IS NULL OR hash_ !~ '^[0-9a-f]{64}$' OR size_ IS NULL OR size_ NOT BETWEEN 1 AND 3145728 THEN RAISE EXCEPTION 'invalid source metadata' USING ERRCODE='23514'; END IF;
 IF mode<>'metadata' AND (h IS DISTINCT FROM hash_ OR n IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'source changed' USING ERRCODE='23514'; END IF;
 IF mode='reserve' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_) THEN
   SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.r2_shadow_receipts_v1;
   IF total+n>536870912 OR company_total+n>31457280 THEN RAISE EXCEPTION 'R2 quota reached' USING ERRCODE='54000'; END IF;
  END IF;
  INSERT INTO auditar_sst.r2_shadow_receipts_v1(company_id,object_key,sha256,size_bytes,reserved_by) VALUES(c,key_,hash_,size_,a) ON CONFLICT(company_id,object_key) DO NOTHING;
 END IF;
 SELECT * INTO rec FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_ FOR UPDATE;
 IF rec.object_key IS NOT NULL AND (rec.sha256 IS DISTINCT FROM hash_ OR rec.size_bytes IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'R2 receipt mismatch' USING ERRCODE='23514'; END IF;
 IF mode='record_verified' THEN
  IF rec.object_key IS NULL THEN RAISE EXCEPTION 'R2 reservation missing' USING ERRCODE='23514'; END IF;
  IF rec.verified_at IS NULL THEN
   UPDATE auditar_sst.r2_shadow_receipts_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND object_key=key_ RETURNING * INTO rec;
  END IF;
 END IF;
 RETURN m||jsonb_build_object('provider','cloudflare-r2','reserved',rec.object_key IS NOT NULL,'verified',rec.verified_at IS NOT NULL);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer) FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
 OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   SELECT * INTO sig FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND created_at>=timestamptz '2026-12-09 19:44:42+00';
   IF NOT FOUND THEN RAISE EXCEPTION 'eligible signature not found' USING ERRCODE='P0002'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'sha256',sig.checksum,'mime',sig.mime,'size',octet_length(sig.data),'objectKey','companies/'||c::text||'/inspections/'||r||'/'||k||'/'||aid::text||'/'||sig.checksum);
  ELSE
   m:=auditar_sst.internal_media_object_v1(c,r,k,aid,'metadata',NULL,NULL);
  END IF;
 WHEN 'correction' THEN
  IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NULL OR k NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.correction_media_object_v1(c,fid,aid,k,'metadata',NULL,NULL);
 ELSE RAISE EXCEPTION 'invalid family' USING ERRCODE='22023';
 END CASE;
 key_:=m->>'objectKey'; hash_:=m->>'sha256'; size_:=(m->>'size')::integer;
 IF m->>'ok' IS DISTINCT FROM 'true' OR m->>'companyId' IS DISTINCT FROM c::text OR key_ IS NULL OR key_ NOT LIKE 'companies/'||c::text||'/%' OR hash_ IS NULL OR hash_ !~ '^[0-9a-f]{64}$' OR size_ IS NULL OR size_ NOT BETWEEN 1 AND 3145728 THEN RAISE EXCEPTION 'invalid source metadata' USING ERRCODE='23514'; END IF;
 IF mode<>'metadata' AND (h IS DISTINCT FROM hash_ OR n IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'source changed' USING ERRCODE='23514'; END IF;
 IF mode='reserve' THEN
  INSERT INTO auditar_sst.r2_shadow_receipts_v1(company_id,object_key,sha256,size_bytes,reserved_by) VALUES(c,key_,hash_,size_,a) ON CONFLICT(company_id,object_key) DO NOTHING;
 END IF;
 SELECT * INTO rec FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_ FOR UPDATE;
 IF rec.object_key IS NOT NULL AND (rec.sha256 IS DISTINCT FROM hash_ OR rec.size_bytes IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'R2 receipt mismatch' USING ERRCODE='23514'; END IF;
 IF mode='record_verified' THEN
  IF rec.object_key IS NULL THEN RAISE EXCEPTION 'R2 reservation missing' USING ERRCODE='23514'; END IF;
  IF rec.verified_at IS NULL THEN
   UPDATE auditar_sst.r2_shadow_receipts_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND object_key=key_ RETURNING * INTO rec;
  END IF;
 END IF;
 RETURN m||jsonb_build_object('provider','cloudflare-r2','reserved',rec.object_key IS NOT NULL,'verified',rec.verified_at IS NOT NULL);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer) FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
-- Keep EXECUTE revoked until isolated DB and application tests pass.
