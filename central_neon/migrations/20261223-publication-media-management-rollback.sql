-- Roll back only the new management mode; retains original share/unshare.
BEGIN;
-- QA candidate only; apply after the publication and client R2 migrations.
-- The old media storage and portal sharing contracts remain unchanged.
CREATE OR REPLACE FUNCTION auditar_sst.original_publication_media_v1(c uuid,i uuid,r text,k text,u uuid,mode text,h text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); src text; proof jsonb;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF i IS NULL OR u IS NULL OR r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR k IS NULL OR k NOT IN ('photo','pdf')
 OR mode IS NULL OR mode NOT IN ('share','unshare') OR (mode='share' AND (h IS NULL OR h !~ '^[0-9a-f]{64}$'))
 OR (mode='unshare' AND h IS NOT NULL) THEN RAISE EXCEPTION 'invalid media scope' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT legacy_id INTO src FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published';
 IF src IS DISTINCT FROM r OR NOT coalesce(auditar_sst.can_view_inspection(c,i),false) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='share' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='inspections' AND record_id=r AND NOT deleted AND payload->>'status'='Finalizada')
  THEN RAISE EXCEPTION 'inspection not finalized' USING ERRCODE='23514'; END IF;
  proof:=auditar_sst.r2_shadow_receipt_v1(c,'internal',r,u,NULL,k,'recover',NULL,NULL);
  IF proof->>'ok' IS DISTINCT FROM 'true' OR proof->>'provider' IS DISTINCT FROM 'cloudflare-r2' OR proof->>'verified' IS DISTINCT FROM 'true'
   OR proof->>'companyId' IS DISTINCT FROM c::text OR proof->>'recordId' IS DISTINCT FROM r OR proof->>'kind' IS DISTINCT FROM k OR proof->>'assetId' IS DISTINCT FROM u::text OR proof->>'sha256' IS DISTINCT FROM h
  THEN RAISE EXCEPTION 'verified media required' USING ERRCODE='23514'; END IF;
 END IF;
 -- Original function enforces staff role, publication, source/asset FK,
 -- limits, immutable content verification, idempotency and audit trail.
 RETURN auditar_sst.portal_media_v1(c,i,mode,k,u);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text) TO auditar_sst_api;
COMMIT;
