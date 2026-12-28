BEGIN;

CREATE OR REPLACE FUNCTION auditar_sst.original_publication_media_v1(c uuid, i uuid, r text, k text, u uuid, mode text, h text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); src text; proof jsonb; published_id uuid; items jsonb; previous_pdf uuid; removed jsonb; current_link boolean; replacing boolean:=false;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- This encoded mode is constructed only by the validated API action.
 IF mode ~ '^replace_pdf:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
  previous_pdf:=substring(mode from 13)::uuid;
  IF k IS DISTINCT FROM 'pdf' OR u IS NULL OR u=previous_pdf THEN RAISE EXCEPTION 'invalid replacement' USING ERRCODE='22023'; END IF;
  replacing:=true;
  mode:='share';
 END IF;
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
 IF replacing THEN
  -- The company row is already locked. Every competing share/unshare uses
  -- the same lock. Recheck the exact former link; do not touch other reports.
  SELECT EXISTS(SELECT 1 FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND record_id=r AND kind='pdf' AND asset_id=u) INTO current_link;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND record_id=r AND kind='pdf' AND asset_id=previous_pdf) THEN
   IF current_link THEN RETURN jsonb_build_object('ok',true,'shared',true,'changed',false); END IF;
   RAISE EXCEPTION 'previous PDF no longer shared' USING ERRCODE='23514';
  END IF;
  -- Remove the old LINK, not its bytes/receipt. The transaction rolls back
  -- the removal and its audit event if sharing the new PDF subsequently fails.
  -- Removing first also permits a replacement when the 100-link quota is full.
  removed:=auditar_sst.portal_media_v1(c,i,'unshare','pdf',previous_pdf);
  IF removed->>'ok' IS DISTINCT FROM 'true' OR removed->>'shared' IS DISTINCT FROM 'false' OR removed->>'changed' IS DISTINCT FROM 'true' THEN
   RAISE EXCEPTION 'previous PDF no longer shared' USING ERRCODE='23514';
  END IF;
  proof:=auditar_sst.portal_media_v1(c,i,'share','pdf',u);
  IF proof->>'ok' IS DISTINCT FROM 'true' OR proof->>'shared' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'replacement failed' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'shared',true,'changed',true);
 END IF;
 -- Original function enforces staff role, publication, source/asset FK,
 -- limits, immutable content verification, idempotency and audit trail.
 RETURN auditar_sst.portal_media_v1(c,i,mode,k,u);
END $function$
;

COMMIT;
