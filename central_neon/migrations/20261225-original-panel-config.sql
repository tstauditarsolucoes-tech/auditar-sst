-- Per-company panel configuration of the original client panel (modules,
-- Home charts, highlights and order). Global admins read, save and copy it;
-- the catalog reader returns it only for companies the caller already sees.
BEGIN;

CREATE TABLE IF NOT EXISTS auditar_sst.original_panel_config_v1(
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id) ON DELETE CASCADE,
 config jsonb NOT NULL,
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT original_panel_config_v1_size CHECK (jsonb_typeof(config)='object' AND octet_length(config::text)<=8192)
);
REVOKE ALL ON auditar_sst.original_panel_config_v1 FROM PUBLIC;

CREATE OR REPLACE FUNCTION auditar_sst.original_panel_config_valid_v1(x jsonb)
 RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog'
AS $$
 WITH k(keys) AS (SELECT ARRAY['summary','workforce','improvements','safetyObservations','actions','corrections','auditarActivities','photoEvidence','evolution','training','dds','integrations','cipa','incidents','documents','agenda','reports','history','requests','evidence','conformity']::text[])
 SELECT coalesce((
  jsonb_typeof(x)='object'
  AND NOT EXISTS(SELECT 1 FROM jsonb_object_keys(x) j WHERE j NOT IN ('preset','audience','modules','home','highlights','order'))
  AND x->>'audience' IN ('gerencia','diretoria')
  AND coalesce(x->>'preset','PERSONALIZADO') IN ('PERSONALIZADO','ESSENCIAL','GERENCIAL','COMPLETO','DIRETORIA')
  AND jsonb_typeof(x->'modules')='object' AND jsonb_typeof(x->'home')='object'
  AND jsonb_typeof(x->'highlights')='array' AND jsonb_typeof(x->'order')='array'
  AND jsonb_array_length(x->'highlights')<=21 AND jsonb_array_length(x->'order')<=21
  AND NOT EXISTS(SELECT 1 FROM jsonb_each(x->'modules') e,k WHERE NOT (e.key=ANY(k.keys)) OR jsonb_typeof(e.value)<>'boolean')
  AND NOT EXISTS(SELECT 1 FROM jsonb_each(x->'home') e,k WHERE NOT (e.key=ANY(k.keys)) OR jsonb_typeof(e.value)<>'boolean')
  AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(x->'highlights') h,k WHERE jsonb_typeof(h)<>'string' OR NOT ((h#>>'{}')=ANY(k.keys)))
  AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(x->'order') h,k WHERE jsonb_typeof(h)<>'string' OR NOT ((h#>>'{}')=ANY(k.keys)))
 ),false) FROM k
$$;

CREATE OR REPLACE FUNCTION auditar_sst.original_panel_config_v1(p_mode text, p_company uuid, p_config jsonb DEFAULT NULL, p_target uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE a uuid; cfg jsonb; ids uuid[]; result jsonb;
BEGIN
 IF p_mode IS NULL OR p_mode NOT IN ('read','read_many','save','copy') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF p_mode='read_many' THEN
  a:=auditar_sst.actor_id();
  IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF p_company IS NOT NULL OR p_target IS NOT NULL OR jsonb_typeof(p_config)<>'array' OR jsonb_array_length(p_config)>500
   OR EXISTS(SELECT 1 FROM jsonb_array_elements(p_config) e WHERE jsonb_typeof(e)<>'string' OR (e#>>'{}') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
  THEN RAISE EXCEPTION 'invalid companies' USING ERRCODE='22023'; END IF;
  SELECT array_agg(DISTINCT (e#>>'{}')::uuid) INTO ids FROM jsonb_array_elements(p_config) e;
  SELECT coalesce(jsonb_object_agg(c.company_id::text,c.config),'{}'::jsonb) INTO result
  FROM auditar_sst.original_panel_config_v1 c
  WHERE c.company_id=ANY(coalesce(ids,ARRAY[]::uuid[]))
   AND (coalesce(auditar_sst.staff_access(a,c.company_id),false) OR coalesce(auditar_sst.company_role(c.company_id) IN ('client','company_admin'),false));
  RETURN jsonb_build_object('ok',true,'configs',result);
 END IF;
 a:=auditar_sst.require_global_admin();
 IF p_company IS NULL THEN RAISE EXCEPTION 'invalid company' USING ERRCODE='22023'; END IF;
 IF p_mode='read' THEN
  IF p_config IS NOT NULL OR p_target IS NOT NULL THEN RAISE EXCEPTION 'invalid parameters' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=p_company AND active) THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='P0002'; END IF;
  SELECT config INTO cfg FROM auditar_sst.original_panel_config_v1 WHERE company_id=p_company;
  RETURN jsonb_build_object('ok',true,'companyId',p_company,'config',cfg);
 END IF;
 IF p_mode='save' THEN
  IF p_target IS NOT NULL OR NOT auditar_sst.original_panel_config_valid_v1(p_config) OR octet_length(p_config::text)>8192 THEN RAISE EXCEPTION 'invalid configuration' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=p_company AND active FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='P0002'; END IF;
  INSERT INTO auditar_sst.original_panel_config_v1(company_id,config,updated_by) VALUES(p_company,p_config,a)
  ON CONFLICT(company_id) DO UPDATE SET config=excluded.config,updated_by=excluded.updated_by,updated_at=now();
  RETURN jsonb_build_object('ok',true,'companyId',p_company,'config',p_config);
 END IF;
 -- copy: the target receives the same selection; without one, both use the default.
 IF p_config IS NOT NULL OR p_target IS NULL OR p_target=p_company THEN RAISE EXCEPTION 'invalid target' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id IN (p_company,p_target) AND active ORDER BY id FOR UPDATE;
 IF (SELECT count(*) FROM auditar_sst.companies WHERE id IN (p_company,p_target) AND active)<>2 THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='P0002'; END IF;
 SELECT config INTO cfg FROM auditar_sst.original_panel_config_v1 WHERE company_id=p_company;
 IF cfg IS NULL THEN
  DELETE FROM auditar_sst.original_panel_config_v1 WHERE company_id=p_target;
 ELSE
  INSERT INTO auditar_sst.original_panel_config_v1(company_id,config,updated_by) VALUES(p_target,cfg,a)
  ON CONFLICT(company_id) DO UPDATE SET config=excluded.config,updated_by=excluded.updated_by,updated_at=now();
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',p_target,'config',cfg);
END
$function$;

REVOKE ALL ON FUNCTION auditar_sst.original_panel_config_valid_v1(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid) TO auditar_sst_api;

COMMIT;
