-- Cadastro original: mutations are deliberately limited to newly enrolled technicians.
-- No legacy import, provider password writes, CIPA or panel changes.
CREATE TABLE auditar_sst.original_technician_enrollment_v1 (
 identity_id uuid PRIMARY KEY REFERENCES auditar_sst.identities(id),
 enrolled_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 enrolled_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE auditar_sst.original_technician_enrollment_v1 FROM PUBLIC, auditar_sst_api;

CREATE FUNCTION auditar_sst.original_company_edit_v1(p_id uuid,p_name text,p_cnpj text,p_city text,p_uf text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); c auditar_sst.companies%ROWTYPE;
BEGIN
 IF p_id IS NULL OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 1 AND 200 OR p_name ~ '[[:cntrl:]]' OR (p_cnpj IS NOT NULL AND p_cnpj !~ '^[0-9]{14}$') OR (p_city IS NOT NULL AND (p_city<>btrim(p_city) OR length(p_city) NOT BETWEEN 1 AND 120 OR p_city ~ '[[:cntrl:]]')) OR (p_uf IS NOT NULL AND p_uf NOT IN ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO')) THEN
  RAISE EXCEPTION 'invalid company' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902602);
 SELECT * INTO c FROM auditar_sst.companies WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR NOT c.active OR NOT EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=p_id AND identity_id=a AND active AND role='auditar_admin') THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 IF p_cnpj IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.companies WHERE cnpj=p_cnpj AND id<>p_id) THEN RAISE EXCEPTION 'cnpj conflict' USING ERRCODE='23505'; END IF;
 UPDATE auditar_sst.companies SET name=p_name,cnpj=p_cnpj,city=p_city,uf=p_uf WHERE id=p_id RETURNING * INTO c;
 RETURN jsonb_build_object('ok',true,'company',jsonb_build_object('id',c.id,'legacyId',c.legacy_id,'name',c.name,'cnpj',c.cnpj,'city',c.city,'uf',c.uf,'role','auditar_admin'));
END $f$;

CREATE FUNCTION auditar_sst.original_technician_prepare_v1(p_subject uuid,p_legacy_id text,p_name text,p_companies uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r jsonb; target uuid;
BEGIN
 r:=auditar_sst.original_user_prepare_v1(p_subject,p_legacy_id,p_name,'tecnico',p_companies);
 target:=(r->>'id')::uuid;
 IF r->>'created'='true' THEN
  INSERT INTO auditar_sst.original_technician_enrollment_v1(identity_id,enrolled_by) VALUES(target,a);
 ELSIF NOT EXISTS(SELECT 1 FROM auditar_sst.original_technician_enrollment_v1 WHERE identity_id=target) THEN
  RAISE EXCEPTION 'prior registration not enrolled' USING ERRCODE='42501';
 END IF;
 RETURN r;
END $f$;

CREATE FUNCTION auditar_sst.original_technician_edit_v1(p_id uuid,p_name text,p_companies uuid[],p_active boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); i auditar_sst.identities%ROWTYPE; l auditar_sst.legacy_user_access%ROWTYPE; legacy_ids jsonb; matched integer;
BEGIN
 IF p_id IS NULL OR p_id=a OR p_active IS NULL OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_name ~ '[[:cntrl:]]' OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'invalid registration' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO i FROM auditar_sst.identities WHERE id=p_id FOR UPDATE;
 SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=p_id FOR UPDATE;
 IF i.id IS NULL OR l.identity_id IS NULL OR l.legacy_role<>'tecnico' OR l.all_companies OR l.permissions<>'{}'::jsonb OR NOT EXISTS(SELECT 1 FROM auditar_sst.original_technician_enrollment_v1 WHERE identity_id=p_id) OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links WHERE identity_id=p_id) OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE identity_id=p_id AND role<>'technician') THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='42501'; END IF;
 IF p_active AND NOT EXISTS(SELECT 1 FROM neon_auth."user" u WHERE u.id::text=i.auth_subject AND u."emailVerified" AND NOT coalesce(u.banned,false) AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0)) THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=ANY(p_companies) ORDER BY id FOR SHARE;
 SELECT count(*),coalesce(jsonb_agg(legacy_id ORDER BY legacy_id),'[]'::jsonb) INTO matched,legacy_ids FROM auditar_sst.companies WHERE id=ANY(p_companies) AND active AND legacy_id IS NOT NULL AND legacy_id<>'';
 IF matched<>cardinality(p_companies) THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 UPDATE auditar_sst.memberships SET active=false WHERE identity_id=p_id AND NOT(company_id=ANY(p_companies));
 INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) SELECT x,p_id,'technician',p_active FROM unnest(p_companies) x ON CONFLICT(company_id,identity_id) DO UPDATE SET active=EXCLUDED.active;
 UPDATE auditar_sst.legacy_user_access SET company_ids=legacy_ids,legacy_active=p_active WHERE identity_id=p_id;
 UPDATE auditar_sst.identities SET display_name=p_name,active=p_active WHERE id=p_id;
 RETURN jsonb_build_object('ok',true,'id',p_id,'name',p_name,'role','tecnico','active',p_active,'companyIds',to_jsonb(ARRAY(SELECT x FROM unnest(p_companies) x ORDER BY x)));
END $f$;

REVOKE ALL ON FUNCTION auditar_sst.original_company_edit_v1(uuid,text,text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.original_technician_prepare_v1(uuid,text,text,uuid[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.original_technician_edit_v1(uuid,text,uuid[],boolean) FROM PUBLIC;
-- API grants intentionally withheld until endpoint and original UI integration are reviewed.
