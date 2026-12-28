-- QA candidate: isolated maintenance family for already-published external reports.
-- Existing provider, global receipt quota, exact function signature and grants are unchanged.
CREATE OR REPLACE FUNCTION auditar_sst.r2_shadow_receipt_v1(c uuid, family text, r text, aid uuid, fid uuid, k text, mode text, h text, n integer)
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
  IF k='signature' THEN
   IF r !~ '^[A-Za-z0-9_-]{1,120}$' OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   SELECT * INTO sig FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND created_at>=timestamptz '2026-12-09 19:44:42+00';
   IF NOT FOUND THEN RAISE EXCEPTION 'eligible signature not found' USING ERRCODE='P0002'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'sha256',sig.checksum,'mime',sig.mime,'size',octet_length(sig.data),'objectKey','companies/'||c::text||'/inspections/'||r||'/'||k||'/'||aid::text||'/'||sig.checksum);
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
END $function$;
