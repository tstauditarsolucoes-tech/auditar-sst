-- Read-only storage migration preflight; run against the explicitly selected QA database.
-- A verified receipt is NOT itself proof the object still exists. The migration
-- must also read the exact R2 object and independently verify bytes and MIME.
WITH families(family) AS (VALUES ('internal'),('ronda'),('external_report'),('external_photo'),('correction'),('cipa_correction'),('cipa_profile')),
sources AS (
 SELECT 'internal' family, company_id, 'companies/'||company_id||'/inspections/'||record_id||'/'||kind||'/'||asset_id||'/'||checksum object_key,
   checksum hash, octet_length(data) size_bytes, checksum=encode(sha256(data),'hex') source_valid
 FROM auditar_sst.private_media_pilot_v1
 UNION ALL
 SELECT 'ronda', company_id, 'companies/'||company_id||'/ronda/'||record_id||'/photo/'||asset_id||'/'||checksum,
   checksum,octet_length(data),checksum=encode(sha256(data),'hex')
 FROM auditar_sst.ronda_private_media_v1
 UNION ALL
 SELECT 'external_report', company_id, 'companies/'||company_id||'/external-reports/'||id||'/'||sha256||'.pdf',
   sha256,octet_length(data),sha256=encode(sha256(data),'hex')
 FROM auditar_sst.external_reports_v1
 UNION ALL
 SELECT 'external_photo', company_id, 'companies/'||company_id||'/findings/'||finding_id||'/external-photos/'||asset_id||'/'||sha256||'.jpg',
   sha256,octet_length(data),sha256=encode(sha256(data),'hex')
 FROM auditar_sst.external_finding_photos_v1
 UNION ALL
 SELECT 'correction', p.company_id, 'companies/'||p.company_id||'/findings/'||c.finding_id||'/corrections/'||p.correction_id||'/'||p.kind||'/'||p.sha256||'.jpg',
   p.sha256,octet_length(p.data),p.sha256=encode(sha256(p.data),'hex')
 FROM auditar_sst.finding_correction_photos_v1 p LEFT JOIN auditar_sst.corrections c ON c.company_id=p.company_id AND c.id=p.correction_id
 UNION ALL
 SELECT 'cipa_correction', company_id, NULL, sha256,octet_length(data),sha256=encode(sha256(data),'hex')
 FROM auditar_sst.cipa_correction_photos_v1
 UNION ALL
 SELECT 'cipa_profile', company_id, NULL, sha256,octet_length(data),sha256=encode(sha256(data),'hex')
 FROM auditar_sst.cipa_profile_photos_v1
),
classified AS (
 SELECT s.*,
 CASE WHEN s.source_valid IS NOT TRUE THEN 'invalid_source'
      WHEN s.object_key IS NULL THEN 'no_r2_mapping'
      WHEN r.object_key IS NULL THEN 'missing_receipt'
      WHEN r.sha256 IS DISTINCT FROM s.hash OR r.size_bytes IS DISTINCT FROM s.size_bytes THEN 'receipt_mismatch'
      WHEN r.verified_at IS NULL THEN 'unverified_receipt'
      ELSE 'matching_verified_receipt' END state
 FROM sources s LEFT JOIN auditar_sst.r2_shadow_receipts_v1 r ON r.company_id=s.company_id AND r.object_key=s.object_key
)
SELECT f.family, count(c.family) files,
 coalesce(sum(c.size_bytes),0) database_bytes,
 count(*) FILTER (WHERE c.state='matching_verified_receipt') matching_verified_receipts,
 count(*) FILTER (WHERE c.state='invalid_source') invalid_source,
 count(*) FILTER (WHERE c.state='no_r2_mapping') no_r2_mapping,
 count(*) FILTER (WHERE c.state='missing_receipt') missing_receipt,
 count(*) FILTER (WHERE c.state='receipt_mismatch') receipt_mismatch,
 count(*) FILTER (WHERE c.state='unverified_receipt') unverified_receipt
FROM families f LEFT JOIN classified c USING(family)
GROUP BY f.family ORDER BY f.family;
