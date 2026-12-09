-- Existing Auditar SST company registration: empty-base bootstrap.
-- Deploy only after review of original client binding. No historical activation.
CREATE FUNCTION auditar_sst.original_company_create_v1(p_legacy_id text, p_name text, p_cnpj text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.require_global_admin(); c auditar_sst.companies%ROWTYPE; was_created boolean:=false;
BEGIN
 IF p_legacy_id IS NULL OR p_legacy_id !~ '^[A-Za-z0-9_-]{1,80}$' OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 1 AND 200 OR (p_cnpj IS NOT NULL AND p_cnpj !~ '^[0-9]{14}$') THEN
  RAISE EXCEPTION 'invalid company' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902602);
 SELECT * INTO c FROM auditar_sst.companies WHERE legacy_id=p_legacy_id FOR UPDATE;
 IF FOUND THEN
  IF NOT c.active OR c.name IS DISTINCT FROM p_name OR c.cnpj IS DISTINCT FROM p_cnpj OR NOT EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=c.id AND identity_id=a AND active AND role='auditar_admin') THEN
   RAISE EXCEPTION 'company conflict; archived or different registration' USING ERRCODE='23505';
  END IF;
 ELSE
  IF p_cnpj IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.companies WHERE cnpj=p_cnpj) THEN RAISE EXCEPTION 'cnpj conflict' USING ERRCODE='23505'; END IF;
  INSERT INTO auditar_sst.companies(legacy_id,name,cnpj,active) VALUES(p_legacy_id,p_name,p_cnpj,true) RETURNING * INTO c;
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c.id,a,'auditar_admin',true);
  was_created:=true;
 END IF;
 RETURN jsonb_build_object('ok',true,'created',was_created,'company',jsonb_build_object('id',c.id,'legacyId',c.legacy_id,'name',c.name,'cnpj',c.cnpj,'role','auditar_admin'));
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.original_company_create_v1(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_company_create_v1(text,text,text) TO auditar_sst_api;
