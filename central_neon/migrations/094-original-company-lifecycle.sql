-- Only companies created through v3 may be archived/restored here.
-- No backfill and no automatic reactivation of historical companies.
CREATE TABLE auditar_sst.original_company_enrollment_v1 (
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),
 enrolled_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 enrolled_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE auditar_sst.original_company_enrollment_v1 FROM PUBLIC, auditar_sst_api;
CREATE FUNCTION auditar_sst.original_company_create_v3(p_legacy_id text,p_name text,p_cnpj text,p_city text,p_uf text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r jsonb; target uuid;
BEGIN
 r:=auditar_sst.original_company_create_v2(p_legacy_id,p_name,p_cnpj,p_city,p_uf);
 target:=(r->'company'->>'id')::uuid;
 IF r->>'created'='true' THEN
  INSERT INTO auditar_sst.original_company_enrollment_v1(company_id,enrolled_by) VALUES(target,a);
 ELSIF NOT EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 WHERE company_id=target) THEN
  RAISE EXCEPTION 'company not enrolled in lifecycle' USING ERRCODE='42501';
 END IF;
 RETURN r;
END $f$;
CREATE FUNCTION auditar_sst.original_company_directory_v1(p_limit integer,p_offset integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin();
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid page' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('ok',true,'limit',p_limit,'offset',p_offset,'items',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM (
 SELECT c.id,c.legacy_id AS "legacyId",c.name,c.cnpj,c.city,c.uf,c.active,
 EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 e WHERE e.company_id=c.id) AS "lifecycleEligible"
 FROM auditar_sst.companies c JOIN auditar_sst.memberships m ON m.company_id=c.id
 WHERE m.identity_id=a AND m.active AND m.role='auditar_admin' AND (c.active OR EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 e WHERE e.company_id=c.id))
 ORDER BY c.name,c.id LIMIT p_limit OFFSET p_offset)x),'[]'::jsonb));
END $f$;
CREATE FUNCTION auditar_sst.original_company_set_active_v1(p_id uuid,p_active boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); c auditar_sst.companies%ROWTYPE;
BEGIN
 IF p_id IS NULL OR p_active IS NULL THEN RAISE EXCEPTION 'invalid company status' USING ERRCODE='22023'; END IF;
 -- Same locks as company creation and technician enrollment; deterministic order.
 PERFORM pg_advisory_xact_lock(471902602);
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO c FROM auditar_sst.companies WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 e WHERE e.company_id=p_id)
 OR NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=p_id AND m.identity_id=a AND m.active AND m.role='auditar_admin') THEN
  RAISE EXCEPTION 'company lifecycle unavailable' USING ERRCODE='42501';
 END IF;
 IF c.active IS DISTINCT FROM p_active THEN
  -- Never restore access for existing technical/client/CIPA links implicitly.
  IF EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=p_id AND m.active AND m.role<>'auditar_admin')
  OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links l WHERE l.company_id=p_id AND l.active) THEN
   RAISE EXCEPTION 'review active company links first' USING ERRCODE='23514';
  END IF;
  UPDATE auditar_sst.companies SET active=p_active WHERE id=p_id RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',c.id,'active',c.active);
END $f$;
REVOKE ALL ON FUNCTION auditar_sst.original_company_create_v3(text,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.original_company_directory_v1(integer,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.original_company_set_active_v1(uuid,boolean) FROM PUBLIC;
-- Grants only after isolated host validation.
