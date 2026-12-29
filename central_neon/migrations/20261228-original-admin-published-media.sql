-- Read-only ADM global consultation of explicitly shared app files.
-- Apply only after r2-primary-internal and original panel visibility migrations.
BEGIN;
CREATE OR REPLACE FUNCTION auditar_sst.original_admin_published_media_v1(c uuid,i uuid,mode text,k text,u uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE a uuid; profile jsonb; cat jsonb; result jsonb; lim integer;
BEGIN
 a:=auditar_sst.require_global_admin();
 profile:=auditar_sst.panel_session_v1();
 IF a IS NULL OR profile->>'ok' IS DISTINCT FROM 'true'
    OR profile->>'role' IS DISTINCT FROM 'admin' OR profile->>'globalAdmin' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF c IS NULL OR k IS NULL OR k NOT IN ('pdf','photo') OR mode IS NULL
   OR NOT ((mode='list' AND i IS NULL AND u IS NULL) OR (mode='file' AND i IS NOT NULL AND u IS NOT NULL))
 THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
 cat:=auditar_sst.original_visible_catalog_v1(c,false);
 IF cat->>'ok' IS DISTINCT FROM 'true' OR cat->'company'->>'id' IS DISTINCT FROM c::text
 THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 lim:=CASE WHEN mode='file' THEN 2 WHEN k='photo' THEN 121 ELSE 1001 END;
 -- Require the exact published inspection/legacy record/share/asset and
 -- verified receipt. Never return inline bytes or infer a share from storage.
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.date DESC,x."inspectionId",x."fileId"),'[]'::jsonb) INTO result
 FROM (
  SELECT z.id AS "inspectionId",p.asset_id AS "fileId",p.kind,p.mime,
    coalesce(p.r2_size_bytes,octet_length(p.data)) AS size,p.checksum AS sha256,
    rr.object_key AS "objectKey",z.title,z.inspected_at AS date
  FROM auditar_sst.inspections z
  JOIN auditar_sst.portal_media_links_v1 l ON l.company_id=z.company_id AND l.inspection_id=z.id AND l.record_id=z.legacy_id
  JOIN auditar_sst.private_media_pilot_v1 p ON p.company_id=l.company_id AND p.record_id=l.record_id AND p.kind=l.kind AND p.asset_id=l.asset_id
  JOIN auditar_sst.r2_shadow_receipts_v1 rr ON rr.company_id=p.company_id
    AND rr.object_key='companies/'||p.company_id::text||'/inspections/'||p.record_id||'/'||p.kind||'/'||p.asset_id::text||'/'||p.checksum
    AND rr.sha256=p.checksum AND rr.size_bytes=coalesce(p.r2_size_bytes,octet_length(p.data)) AND rr.verified_at IS NOT NULL
  WHERE z.company_id=c AND z.status='published' AND z.legacy_id ~ '^[A-Za-z0-9_-]{1,120}$'
    AND p.kind=k AND (mode='list' OR (z.id=i AND p.asset_id=u))
    AND p.checksum ~ '^[0-9a-f]{64}$' AND rr.size_bytes BETWEEN 16 AND 3145728
    AND (p.data IS NULL OR encode(sha256(p.data),'hex')=p.checksum)
    AND ((k='pdf' AND p.mime='application/pdf') OR (k='photo' AND p.mime IN ('image/jpeg','image/png','image/webp')))
  ORDER BY z.inspected_at DESC,z.id,p.asset_id LIMIT lim
 ) x;
 -- Only the server receives storage metadata, never the browser.
 RETURN jsonb_build_object('ok',true,'companyId',c,'items',result,'limited',mode='list' AND jsonb_array_length(result)=lim);
END
$function$;
REVOKE ALL ON FUNCTION auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid) TO auditar_sst_api;
COMMIT;
