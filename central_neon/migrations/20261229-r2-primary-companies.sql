BEGIN;

-- Promotion of the R2 primary candidate (20261228) by authorized company.
-- Production: run in place of 20261228-r2-primary-internal.sql, in the same position of the order.
-- Homologation: run after it. The QA fixture keeps its current 30 MiB quota.
-- With an empty company list nothing changes for anyone; companies and the total quota are
-- set later, only by the owner role, in an authorized step.
DO $guard$
DECLARE a text; b text;
BEGIN
 SELECT md5(prosrc) INTO a FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)');
 SELECT md5(prosrc) INTO b FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)');
 IF NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='auditar_sst.private_media_pilot_v1'::regclass AND attname='r2_size_bytes' AND NOT attisdropped) THEN
  IF a IS NOT NULL OR b IS NOT NULL THEN RAISE EXCEPTION 'unexpected R2 primary state' USING ERRCODE='55000'; END IF;
 ELSIF a IS NULL OR b IS NULL OR a NOT IN ('2e59cac3cd9938e0dc02a071060e380f','ea7811b8e156888f7a1f8d0b609e666c')
  OR b NOT IN ('adcedc7d7718b6dfd48eae4199c8cc74','583534c3d945aa483e999692c546889f') THEN
  RAISE EXCEPTION 'unexpected R2 primary state' USING ERRCODE='55000';
 END IF;
END $guard$;

-- Without 20261228 (production): the same storage change and the same eight functions, unchanged.
-- With it (homologation): nothing here runs, so later redefinitions are kept.
DO $without_20261228$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='auditar_sst.private_media_pilot_v1'::regclass AND attname='r2_size_bytes' AND NOT attisdropped) THEN
  ALTER TABLE auditar_sst.private_media_pilot_v1
   ADD COLUMN r2_size_bytes integer,
   ALTER COLUMN data DROP NOT NULL,
   ADD CONSTRAINT private_media_storage_v1 CHECK (
    (data IS NOT NULL AND r2_size_bytes IS NULL) OR
    (data IS NULL AND r2_size_bytes IS NOT NULL AND r2_size_bytes BETWEEN 1 AND 3145728)
   );
  EXECUTE $r2copy1$CREATE OR REPLACE FUNCTION auditar_sst.private_media_put_v1(c uuid, r text, k text, a uuid, m text, h text, b bytea)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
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
 SELECT coalesce(sum(coalesce(p.r2_size_bytes,octet_length(p.data))),0) INTO used_bytes FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c;
 used_bytes:=used_bytes+(SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.ronda_private_media_v1 WHERE company_id=c);
 IF used_bytes+octet_length(b)>31457280 THEN RAISE EXCEPTION 'pilot quota exceeded' USING ERRCODE='54000'; END IF;
 INSERT INTO auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id,mime,checksum,data,created_by)
 VALUES(c,r,k,a,m,h,b,auditar_sst.actor_id());
 RETURN 'created';
END $function$$r2copy1$;
  EXECUTE $r2copy2$CREATE OR REPLACE FUNCTION auditar_sst.ronda_photo_put_v1(c uuid, r text, a uuid, m text, h text, b bytea)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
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
 used:=used+(SELECT coalesce(sum(coalesce(p.r2_size_bytes,octet_length(p.data))),0) FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c);
 IF used+octet_length(b)>31457280 THEN RAISE EXCEPTION 'QA quota exceeded' USING ERRCODE='54000'; END IF;
 INSERT INTO auditar_sst.ronda_private_media_v1(company_id,record_id,asset_id,mime,checksum,data,created_by)
 VALUES(c,r,a,m,h,b,auditar_sst.actor_id());
 RETURN 'created';
END $function$$r2copy2$;
  EXECUTE $r2copy3$CREATE OR REPLACE FUNCTION auditar_sst.private_media_get_v1(c uuid, r text, k text, a uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE result jsonb;
BEGIN
 IF NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('meta',jsonb_build_object('companyId',p.company_id,'recordId',p.record_id,
  'kind',p.kind,'assetId',p.asset_id,'mime',p.mime,'size',octet_length(p.data),'sha256',p.checksum),
  'base64',encode(p.data,'base64')) INTO result
 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=r AND p.kind=k AND p.asset_id=a AND p.data IS NOT NULL;
 RETURN result;
END $function$$r2copy3$;
  EXECUTE $r2copy4$CREATE OR REPLACE FUNCTION auditar_sst.internal_media_object_v1(c uuid, r text, k text, aid uuid, mode text, h text DEFAULT NULL::text, n integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.private_media_pilot_v1%ROWTYPE; row_ auditar_sst.internal_media_objects_v1%ROWTYPE; sz integer; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) OR r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR k IS NULL OR k NOT IN ('photo','pdf') OR aid IS NULL OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761208,52);
  IF NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO src FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND created_at>=timestamptz '2026-12-08 16:16:39+00';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible media not found' USING ERRCODE='P0002'; END IF;
 sz:=coalesce(src.r2_size_bytes,octet_length(src.data));
 IF src.data IS NULL AND mode<>'metadata' THEN RAISE EXCEPTION 'primary media requires primary verification' USING ERRCODE='42501'; END IF;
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
END $function$$r2copy4$;
  EXECUTE $r2copy5$CREATE OR REPLACE FUNCTION auditar_sst.r2_shadow_receipt_v1(c uuid, family text, r text, aid uuid, fid uuid, k text, mode text, h text, n integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); client_actor boolean:=false; source_ jsonb; legacy_ text; m jsonb; key_ text; hash_ text; size_ integer; rec auditar_sst.r2_shadow_receipts_v1%ROWTYPE; sig auditar_sst.private_media_pilot_v1%ROWTYPE; ronda auditar_sst.ronda_private_media_v1%ROWTYPE; report auditar_sst.external_reports_v1%ROWTYPE; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR c IS NULL OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified','recover') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 client_actor:=coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente');
 IF client_actor THEN
  IF NOT ((family='correction' AND mode IN ('metadata','reserve','record_verified','recover')) OR (family IN ('photo','portal') AND mode='recover')) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 ELSE
  IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 IF mode IN ('reserve','record_verified') THEN
  PERFORM pg_advisory_xact_lock(20761209,91);
  IF client_actor THEN
   IF auditar_sst.actor_id() IS DISTINCT FROM a OR NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  ELSIF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 IF client_actor THEN
  -- The original SECURITY DEFINER source functions independently enforce
  -- publication, own-submission/share status, company and permissions.
  CASE family
  WHEN 'correction' THEN
   IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NULL OR k NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
   source_:=auditar_sst.finding_correction_evidence_v1(c,fid,'photo',jsonb_build_object('correctionId',aid,'kind',k));
   IF source_->>'ok' IS DISTINCT FROM 'true' OR source_->>'companyId' IS DISTINCT FROM c::text OR source_->>'findingId' IS DISTINCT FROM fid::text OR source_->>'correctionId' IS DISTINCT FROM aid::text OR source_->>'kind' IS DISTINCT FROM k THEN RAISE EXCEPTION 'invalid source metadata' USING ERRCODE='23514'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'correctionId',aid,'kind',k,'sha256',source_->>'sha256','mime','image/jpeg','size',octet_length(decode(source_->>'base64','base64')),'objectKey','companies/'||c::text||'/findings/'||fid::text||'/corrections/'||aid::text||'/'||k||'/'||(source_->>'sha256')||'.jpg');
  WHEN 'photo' THEN
   IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
   source_:=auditar_sst.external_finding_photo_v1(c,fid,aid,'get',NULL);
   IF source_->>'ok' IS DISTINCT FROM 'true' OR source_->>'findingId' IS DISTINCT FROM fid::text OR source_->>'assetId' IS DISTINCT FROM aid::text THEN RAISE EXCEPTION 'invalid source metadata' USING ERRCODE='23514'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'assetId',aid,'sha256',source_->>'sha256','mime','image/jpeg','size',octet_length(decode(source_->>'base64','base64')),'objectKey','companies/'||c::text||'/findings/'||fid::text||'/external-photos/'||aid::text||'/'||(source_->>'sha256')||'.jpg');
  WHEN 'portal' THEN
   IF aid IS NULL OR r IS NULL OR fid IS NOT NULL OR r !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR k IS NULL OR k NOT IN ('photo','pdf') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
   source_:=auditar_sst.portal_media_v1(c,r::uuid,'get',k,aid);
   SELECT legacy_id INTO legacy_ FROM auditar_sst.inspections WHERE company_id=c AND id=r::uuid AND status='published';
   IF source_->>'ok' IS DISTINCT FROM 'true' OR source_->>'assetId' IS DISTINCT FROM aid::text OR source_->>'kind' IS DISTINCT FROM k OR legacy_ IS NULL OR legacy_ !~ '^[A-Za-z0-9_-]{1,120}$' THEN RAISE EXCEPTION 'invalid source metadata' USING ERRCODE='23514'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'inspectionId',r,'recordId',legacy_,'assetId',aid,'kind',k,'sha256',source_->>'sha256','mime',source_->>'mime','size',(source_->>'size')::integer,'objectKey','companies/'||c::text||'/inspections/'||legacy_||'/'||k||'/'||aid::text||'/'||(source_->>'sha256'));
  ELSE RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END CASE;
 ELSE
 -- Existing metadata functions independently authorize source and enforce eligibility.
 -- Never call their reserve or record_verified modes for R2.
 CASE family
 WHEN 'report' THEN
  IF aid IS NULL OR r IS NOT NULL OR fid IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  IF mode='recover' THEN
   SELECT * INTO report FROM auditar_sst.external_reports_v1 WHERE company_id=c AND id=aid AND status IN ('draft','published') AND created_at>=timestamptz '2026-12-08 16:16:39+00';
   IF NOT FOUND THEN RAISE EXCEPTION 'eligible report not found' USING ERRCODE='P0002'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'reportId',aid,'sha256',report.sha256,'size',octet_length(report.data),'objectKey','companies/'||c::text||'/external-reports/'||aid::text||'/'||report.sha256||'.pdf');
  ELSE
   m:=auditar_sst.external_report_object_v1(c,aid,'metadata',NULL,NULL);
  END IF;
 -- Explicit maintenance family; never changes publication or original bytes.
 WHEN 'published_report_backfill' THEN
  IF NOT coalesce(auditar_sst.company_role(c)='auditar_admin',false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF aid IS NULL OR r IS NOT NULL OR fid IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  SELECT e.* INTO report FROM auditar_sst.external_reports_v1 e
   JOIN auditar_sst.inspections i ON i.company_id=e.company_id AND i.id=e.inspection_id AND i.status='published'
   WHERE e.company_id=c AND e.id=aid AND e.status='published' AND e.created_at>=timestamptz '2026-12-08 16:16:39+00';
  IF NOT FOUND THEN RAISE EXCEPTION 'eligible published report not found' USING ERRCODE='P0002'; END IF;
  IF report.sha256 IS DISTINCT FROM encode(sha256(report.data),'hex') OR octet_length(report.data) NOT BETWEEN 16 AND 2097152
    OR substring(report.data from 1 for 5) IS DISTINCT FROM convert_to('%PDF-','UTF8') THEN RAISE EXCEPTION 'source checksum mismatch' USING ERRCODE='23514'; END IF;
  m:=jsonb_build_object('ok',true,'companyId',c,'reportId',aid,'sha256',report.sha256,'mime','application/pdf','size',octet_length(report.data),'objectKey','companies/'||c::text||'/external-reports/'||aid::text||'/'||report.sha256||'.pdf');
 WHEN 'photo' THEN
  IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.external_photo_object_v1(c,fid,aid,'metadata',NULL,NULL);
 WHEN 'internal' THEN
  IF aid IS NULL OR r IS NULL OR fid IS NOT NULL OR k IS NULL OR k NOT IN ('photo','pdf','signature') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  IF mode IN ('reserve','record_verified') AND EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND data IS NULL) THEN RAISE EXCEPTION 'primary media requires primary verification' USING ERRCODE='42501'; END IF;
  IF k='signature' THEN
   IF r !~ '^[A-Za-z0-9_-]{1,120}$' OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   SELECT * INTO sig FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND created_at>=timestamptz '2026-12-09 19:44:42+00';
   IF NOT FOUND THEN RAISE EXCEPTION 'eligible signature not found' USING ERRCODE='P0002'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'sha256',sig.checksum,'mime',sig.mime,'size',coalesce(sig.r2_size_bytes,octet_length(sig.data)),'objectKey','companies/'||c::text||'/inspections/'||r||'/'||k||'/'||aid::text||'/'||sig.checksum);
  ELSE
   m:=auditar_sst.internal_media_object_v1(c,r,k,aid,'metadata',NULL,NULL);
  END IF;
 WHEN 'ronda' THEN
  IF aid IS NULL OR r IS NULL OR fid IS NOT NULL OR k IS DISTINCT FROM 'photo' OR r !~ '^ronda-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  SELECT * INTO ronda FROM auditar_sst.ronda_private_media_v1 WHERE company_id=c AND record_id=r AND asset_id=aid AND created_at>=timestamptz '2026-12-09 19:44:42+00';
  IF NOT FOUND OR NOT coalesce(auditar_sst.ronda_photo_allowed_v1(c,r,aid,ronda.mime,ronda.checksum,octet_length(ronda.data)),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  m:=jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind','photo','assetId',aid,'sha256',ronda.checksum,'mime',ronda.mime,'size',octet_length(ronda.data),'objectKey','companies/'||c::text||'/ronda/'||r||'/photo/'||aid::text||'/'||ronda.checksum);
 WHEN 'correction' THEN
  IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NULL OR k NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.correction_media_object_v1(c,fid,aid,k,'metadata',NULL,NULL);
 ELSE RAISE EXCEPTION 'invalid family' USING ERRCODE='22023';
 END CASE;
 END IF;
 key_:=m->>'objectKey'; hash_:=m->>'sha256'; size_:=(m->>'size')::integer;
 IF m->>'ok' IS DISTINCT FROM 'true' OR m->>'companyId' IS DISTINCT FROM c::text OR key_ IS NULL OR key_ NOT LIKE 'companies/'||c::text||'/%' OR hash_ IS NULL OR hash_ !~ '^[0-9a-f]{64}$' OR size_ IS NULL OR size_ NOT BETWEEN 1 AND 3145728 THEN RAISE EXCEPTION 'invalid source metadata' USING ERRCODE='23514'; END IF;
 IF mode IN ('reserve','record_verified') AND (h IS DISTINCT FROM hash_ OR n IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'source changed' USING ERRCODE='23514'; END IF;
 IF mode='reserve' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_) THEN
   SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.r2_shadow_receipts_v1;
   IF total+n>536870912 OR company_total+n>31457280 THEN RAISE EXCEPTION 'R2 quota reached' USING ERRCODE='54000'; END IF;
  END IF;
  INSERT INTO auditar_sst.r2_shadow_receipts_v1(company_id,object_key,sha256,size_bytes,reserved_by) VALUES(c,key_,hash_,size_,a) ON CONFLICT(company_id,object_key) DO NOTHING;
 END IF;
 SELECT * INTO rec FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_ FOR UPDATE;
 IF rec.object_key IS NOT NULL AND (rec.sha256 IS DISTINCT FROM hash_ OR rec.size_bytes IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'R2 receipt mismatch' USING ERRCODE='23514'; END IF;
 IF mode='recover' AND (rec.object_key IS NULL OR rec.verified_at IS NULL) THEN RAISE EXCEPTION 'verified receipt required' USING ERRCODE='23514'; END IF;
 IF mode='record_verified' THEN
  IF rec.object_key IS NULL THEN RAISE EXCEPTION 'R2 reservation missing' USING ERRCODE='23514'; END IF;
  IF rec.verified_at IS NULL THEN
   UPDATE auditar_sst.r2_shadow_receipts_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND object_key=key_ RETURNING * INTO rec;
  END IF;
 END IF;
 RETURN m||jsonb_build_object('provider','cloudflare-r2','reserved',rec.object_key IS NOT NULL,'verified',rec.verified_at IS NOT NULL);
END $function$$r2copy5$;
  EXECUTE $r2copy6$CREATE OR REPLACE FUNCTION auditar_sst.portal_media_v1(c uuid, i uuid, mode text, k text DEFAULT NULL::text, u uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(c); src text; result jsonb; changed int;
BEGIN
 IF a IS NULL OR r IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND
   ((r IN ('technician','auditar_admin') AND l.legacy_role IN ('admin','tecnico')) OR
    (r IN ('client','company_admin') AND l.legacy_role='cliente' AND l.permissions->'relatorios'='true'::jsonb)))
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS NULL OR mode NOT IN ('list','get','share','unshare') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode IN ('share','unshare') THEN
  IF r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 END IF;
 SELECT legacy_id INTO src FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published';
 IF NOT FOUND OR src IS NULL OR NOT auditar_sst.can_view_inspection(c,i) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('kind',l.kind,'assetId',l.asset_id,'mime',p.mime,'size',coalesce(p.r2_size_bytes,octet_length(p.data)),'sha256',p.checksum) ORDER BY l.shared_at,l.asset_id),'[]')
  INTO result FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id)
  WHERE l.company_id=c AND l.inspection_id=i AND l.record_id=src;
  RETURN jsonb_build_object('ok',true,'items',result);
 END IF;
 IF k IS NULL OR k NOT IN ('photo','pdf') OR u IS NULL THEN RAISE EXCEPTION 'invalid asset' USING ERRCODE='22023'; END IF;
 IF mode='share' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=src AND p.kind=k AND p.asset_id=u AND
   ((k='photo' AND p.mime IN ('image/jpeg','image/png','image/webp')) OR (k='pdf' AND p.mime='application/pdf')) AND ((p.data IS NOT NULL AND p.checksum=encode(sha256(p.data),'hex')) OR (p.data IS NULL AND p.r2_size_bytes IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 rr WHERE rr.company_id=p.company_id AND rr.object_key='companies/'||p.company_id::text||'/inspections/'||p.record_id||'/'||p.kind||'/'||p.asset_id::text||'/'||p.checksum AND rr.sha256=p.checksum AND rr.size_bytes=p.r2_size_bytes AND rr.verified_at IS NOT NULL))))
  THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  IF (SELECT count(*) FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i)>=100 AND NOT EXISTS(SELECT 1 FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND kind=k AND asset_id=u)
  THEN RAISE EXCEPTION 'limit exceeded' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.portal_media_links_v1(company_id,inspection_id,record_id,kind,asset_id,shared_by) VALUES(c,i,src,k,u,a) ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS changed=ROW_COUNT;
 ELSIF mode='unshare' THEN
  DELETE FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND kind=k AND asset_id=u;
  GET DIAGNOSTICS changed=ROW_COUNT;
 ELSE
  SELECT jsonb_build_object('ok',true,'kind',p.kind,'assetId',p.asset_id,'mime',p.mime,'size',coalesce(p.r2_size_bytes,octet_length(p.data)),'sha256',p.checksum,'base64',encode(p.data,'base64'))
   INTO result FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id)
   WHERE l.company_id=c AND l.inspection_id=i AND l.record_id=src AND l.kind=k AND l.asset_id=u;
  IF result IS NULL THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  RETURN result;
 END IF;
 IF changed=1 THEN INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
  VALUES(c,a,'portal_media_'||mode,'inspection',i,jsonb_build_object('kind',k,'assetId',u)); END IF;
 RETURN jsonb_build_object('ok',true,'shared',mode='share','changed',changed=1);
END $function$$r2copy6$;
  EXECUTE $r2copy7$CREATE OR REPLACE FUNCTION auditar_sst.original_publication_media_v1(c uuid, i uuid, r text, k text, u uuid, mode text, h text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); src text; proof jsonb; published_id uuid; items jsonb;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR mode IS NULL OR mode NOT IN ('list','share','unshare')
 OR (mode='list' AND (i IS NOT NULL OR u IS NOT NULL OR k IS NOT NULL OR h IS NOT NULL))
 OR (mode<>'list' AND (i IS NULL OR u IS NULL OR k IS NULL OR k NOT IN ('photo','pdf')))
 OR (mode='share' AND (h IS NULL OR h !~ '^[0-9a-f]{64}$'))
 OR (mode='unshare' AND h IS NOT NULL) THEN RAISE EXCEPTION 'invalid media scope' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  -- Resolve the existing publication from the source record, independent of
  -- local browser receipts. A draft or absent publication yields no assets.
  BEGIN
   SELECT id INTO STRICT published_id FROM auditar_sst.inspections WHERE company_id=c AND legacy_id=r AND status='published';
  EXCEPTION WHEN no_data_found THEN
   RETURN jsonb_build_object('ok',true,'companyId',c,'recordId',r,'inspectionId',NULL,'items','[]'::jsonb);
  END;
  proof:=auditar_sst.portal_media_v1(c,published_id,'list',NULL,NULL);
  IF proof->>'ok' IS DISTINCT FROM 'true' OR jsonb_typeof(proof->'items') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'media unavailable' USING ERRCODE='23514'; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('kind',x->>'kind','assetId',x->>'assetId','mime',x->>'mime','size',x->'size',
   'sharedAt',to_char(l.shared_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')) ORDER BY l.shared_at,l.asset_id),'[]'::jsonb)
  INTO items FROM jsonb_array_elements(proof->'items') x JOIN auditar_sst.portal_media_links_v1 l
   ON l.company_id=c AND l.inspection_id=published_id AND l.record_id=r AND l.kind=x->>'kind' AND l.asset_id::text=x->>'assetId';
  RETURN jsonb_build_object('ok',true,'companyId',c,'recordId',r,'inspectionId',published_id,'items',items);
 END IF;
 SELECT legacy_id INTO src FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published';
 IF src IS DISTINCT FROM r OR NOT coalesce(auditar_sst.can_view_inspection(c,i),false) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='share' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='inspections' AND record_id=r AND NOT deleted AND payload->>'status'='Finalizada')
  THEN RAISE EXCEPTION 'inspection not finalized' USING ERRCODE='23514'; END IF;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=r AND p.kind=k AND p.asset_id=u AND p.checksum=h AND ((p.data IS NOT NULL AND p.checksum=encode(sha256(p.data),'hex')) OR (p.data IS NULL AND p.r2_size_bytes IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 rr WHERE rr.company_id=p.company_id AND rr.object_key='companies/'||p.company_id::text||'/inspections/'||p.record_id||'/'||p.kind||'/'||p.asset_id::text||'/'||p.checksum AND rr.sha256=p.checksum AND rr.size_bytes=p.r2_size_bytes AND rr.verified_at IS NOT NULL))))
  THEN RAISE EXCEPTION 'source checksum mismatch' USING ERRCODE='23514'; END IF;
  proof:=auditar_sst.r2_shadow_receipt_v1(c,'internal',r,u,NULL,k,'recover',NULL,NULL);
  IF proof->>'ok' IS DISTINCT FROM 'true' OR proof->>'provider' IS DISTINCT FROM 'cloudflare-r2' OR proof->>'verified' IS DISTINCT FROM 'true'
   OR proof->>'companyId' IS DISTINCT FROM c::text OR proof->>'recordId' IS DISTINCT FROM r OR proof->>'kind' IS DISTINCT FROM k OR proof->>'assetId' IS DISTINCT FROM u::text OR proof->>'sha256' IS DISTINCT FROM h
  THEN RAISE EXCEPTION 'verified media required' USING ERRCODE='23514'; END IF;
 END IF;
 -- Original function enforces staff role, publication, source/asset FK,
 -- limits, immutable content verification, idempotency and audit trail.
 RETURN auditar_sst.portal_media_v1(c,i,mode,k,u);
END $function$$r2copy7$;
  EXECUTE $r2copy8$CREATE OR REPLACE FUNCTION auditar_sst.original_client_pdfs_v1(c uuid, i uuid DEFAULT NULL::uuid, u uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); r jsonb; item jsonb; raw bytea; fname text; h text;
BEGIN
 IF a IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='cliente' AND l.permissions->'relatorios'='true'::jsonb)
 OR NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF i IS NULL AND u IS NULL THEN
  WITH visible AS (SELECT id,legacy_id,inspected_at FROM auditar_sst.inspections WHERE company_id=c AND status='published' ORDER BY inspected_at DESC,id LIMIT 200),
  files AS (
   SELECT v.id AS "inspectionId",e.id AS "fileId",e.filename,'external' AS source,octet_length(e.data) size FROM visible v JOIN auditar_sst.external_reports_v1 e ON e.company_id=c AND e.inspection_id=v.id AND e.status='published'
   UNION ALL SELECT v.id,l.asset_id,'relatorio-'||l.asset_id||'.pdf','app',coalesce(p.r2_size_bytes,octet_length(p.data)) FROM visible v JOIN auditar_sst.portal_media_links_v1 l ON l.company_id=c AND l.inspection_id=v.id AND l.record_id=v.legacy_id AND l.kind='pdf' JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id) WHERE p.mime='application/pdf')
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') INTO r FROM (SELECT * FROM files ORDER BY "inspectionId","fileId" LIMIT 1000)x;
  RETURN jsonb_build_object('ok',true,'items',r,'limited',jsonb_array_length(r)>=1000);
 END IF;
 IF i IS NULL OR u IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published') THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 SELECT e.data,e.filename,e.sha256 INTO raw,fname,h FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i AND e.id=u AND e.status='published';
 IF NOT FOUND THEN
 SELECT p.data,'relatorio-'||p.asset_id||'.pdf',p.checksum INTO raw,fname,h FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id) JOIN auditar_sst.inspections z ON z.company_id=l.company_id AND z.id=l.inspection_id AND z.legacy_id=l.record_id
 WHERE l.company_id=c AND l.inspection_id=i AND l.asset_id=u AND l.kind='pdf' AND p.mime='application/pdf' AND z.status='published';
 END IF;
 IF raw IS NULL OR octet_length(raw) NOT BETWEEN 16 AND 4194304 OR substring(raw from 1 for 5)<>convert_to('%PDF-','UTF8') OR encode(sha256(raw),'hex') IS DISTINCT FROM h THEN RAISE EXCEPTION 'unavailable' USING ERRCODE='P0002'; END IF;
 RETURN jsonb_build_object('ok',true,'inspectionId',i,'fileId',u,'filename',fname,'mime','application/pdf','base64',replace(encode(raw,'base64'),E'\n',''));
END $function$$r2copy8$;
 END IF;
END $without_20261228$;

CREATE TABLE IF NOT EXISTS auditar_sst.r2_primary_companies_v1(
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),
 quota_bytes bigint NOT NULL CHECK(quota_bytes BETWEEN 1048576 AND 1073741824),
 enabled_at timestamptz NOT NULL DEFAULT now(),
 enabled_by text NOT NULL DEFAULT current_user,
 note text CHECK(note IS NULL OR char_length(note) BETWEEN 1 AND 200)
);
CREATE TABLE IF NOT EXISTS auditar_sst.r2_primary_settings_v1(
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 total_quota_bytes bigint NOT NULL CHECK(total_quota_bytes BETWEEN 1048576 AND 9663676416)
);
REVOKE ALL ON TABLE auditar_sst.r2_primary_companies_v1, auditar_sst.r2_primary_settings_v1 FROM PUBLIC, auditar_sst_api;
-- Only the owner's functions read them; row security blocks any grant made by mistake.
ALTER TABLE auditar_sst.r2_primary_companies_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE auditar_sst.r2_primary_settings_v1 ENABLE ROW LEVEL SECURITY;
INSERT INTO auditar_sst.r2_primary_settings_v1(singleton,total_quota_bytes) VALUES(true,536870912)
 ON CONFLICT (singleton) DO NOTHING;
INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes,note)
 SELECT id,31457280,'QA: empresa fictícia B' FROM auditar_sst.companies
 WHERE id='edc46cd9-3b25-4b80-9a01-21218d7def89' AND name='QA FICTÍCIA B — NÃO OPERACIONAL'
 ON CONFLICT (company_id) DO NOTHING;

CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_v1(c uuid, r text, k text, aid uuid, m text, h text, n integer, mode text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.private_media_pilot_v1%ROWTYPE; rec auditar_sst.r2_shadow_receipts_v1%ROWTYPE;
 key_ text; used bigint; total bigint; company_total bigint; quota bigint; cap bigint; created boolean:=false;
BEGIN
 IF a IS NULL
 OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false)
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR r LIKE 'ronda-%' OR aid IS NULL OR k IS NULL OR m IS NULL
 OR NOT ((k='photo' AND m IN ('image/jpeg','image/png','image/webp')) OR (k='signature' AND m IN ('image/jpeg','image/png')) OR (k='pdf' AND m='application/pdf'))
 OR h IS NULL OR h !~ '^[0-9a-f]{64}$' OR n IS NULL OR n NOT BETWEEN 1 AND 3145728
 OR mode IS NULL OR mode NOT IN ('reserve','record_verified') THEN RAISE EXCEPTION 'invalid media' USING ERRCODE='22023'; END IF;
 -- Serialize R2 reservations globally, then the company, then its authorization.
 PERFORM pg_advisory_xact_lock(20761209,91);
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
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
  -- Only an authorized company creates a new R2-only asset, within its quota and the total.
  SELECT quota_bytes INTO quota FROM auditar_sst.r2_primary_companies_v1 WHERE company_id=c FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT total_quota_bytes INTO cap FROM auditar_sst.r2_primary_settings_v1 WHERE singleton;
  IF NOT FOUND THEN RAISE EXCEPTION 'media quota reached' USING ERRCODE='54000'; END IF;
  SELECT coalesce(sum(coalesce(p.r2_size_bytes,octet_length(p.data))),0) INTO used FROM auditar_sst.private_media_pilot_v1 p WHERE company_id=c;
  used:=used+(SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.ronda_private_media_v1 WHERE company_id=c);
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.r2_shadow_receipts_v1;
  IF used+n>quota OR total+n>cap OR company_total+n>quota THEN RAISE EXCEPTION 'media quota reached' USING ERRCODE='54000'; END IF;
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
-- Rehydrate a row after independently retrieving the exact R2 object. Works for a company that
-- left the list, because it is the way back. Does not remove the R2 receipt or change links.
CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_internal_restore_v1(c uuid, r text, k text, aid uuid, b bytea)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.private_media_pilot_v1%ROWTYPE;
BEGIN
 IF a IS NULL
 OR NOT coalesce(auditar_sst.company_role(c)='auditar_admin',false) OR NOT coalesce(auditar_sst.staff_access(a,c),false)
 OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(20761209,91);
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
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
-- Lets the server choose the R2 primary path for a company it can already access.
CREATE OR REPLACE FUNCTION auditar_sst.r2_primary_enabled_v1(c uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
 SELECT coalesce(auditar_sst.staff_access(auditar_sst.actor_id(),c),false)
  AND EXISTS(SELECT 1 FROM auditar_sst.r2_primary_companies_v1 WHERE company_id=c)
$function$;
REVOKE ALL ON FUNCTION auditar_sst.r2_primary_enabled_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.r2_primary_enabled_v1(uuid) TO auditar_sst_api;
COMMIT;
