-- Candidate only. Apply after the compatible health probe has been deployed,
-- and only after isolated SQL/role validation. No backfill and no global gate.
-- Original v3 registration, membership, lifecycle audit and validation remain
-- authoritative. This wrapper only enrolls genuinely new companies in Web sync.
BEGIN;

CREATE FUNCTION auditar_sst.original_company_create_web_v1(
 p_legacy_id text,p_name text,p_cnpj text,p_city text,p_uf text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO pg_catalog,auditar_sst AS $fn$
DECLARE r jsonb; target uuid;
BEGIN
 PERFORM auditar_sst.require_global_admin();
 r:=auditar_sst.original_company_create_v3(p_legacy_id,p_name,p_cnpj,p_city,p_uf);
 IF r->>'ok' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23514';
 END IF;
 target:=(r->'company'->>'id')::uuid;
 IF target IS NULL THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23514'; END IF;
 IF r->>'created'='true' THEN
  INSERT INTO auditar_sst.web_sync_company_gate_v1(company_id,enabled) VALUES(target,true);
 ELSIF NOT EXISTS(SELECT 1 FROM auditar_sst.web_sync_company_gate_v1
                  WHERE company_id=target AND enabled) THEN
  -- A repeat request never reenables a previously disabled or old company.
  RAISE EXCEPTION 'company Web enrollment needs review' USING ERRCODE='23514';
 END IF;
 RETURN r;
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.original_company_create_web_v1(text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_company_create_web_v1(text,text,text,text,text) TO auditar_sst_api;

COMMIT;
