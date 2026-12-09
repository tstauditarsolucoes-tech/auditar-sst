-- Prepare an ORIGINAL SST user after separate provider registration.
-- No password, automatic activation, administrator elevation, or CIPA role mutation.
CREATE FUNCTION auditar_sst.original_user_prepare_v1(p_subject uuid,p_legacy_id text,p_name text,p_role text,p_companies uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $function$
DECLARE a uuid:=auditar_sst.require_global_admin(); i auditar_sst.identities%ROWTYPE; l auditar_sst.legacy_user_access%ROWTYPE; legacy_ids jsonb; expected_role text; created boolean:=false; matched integer;
BEGIN
 IF p_subject IS NULL OR p_legacy_id IS NULL OR p_legacy_id !~ '^[A-Za-z0-9_-]{1,80}$' OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_role IS NULL OR p_role NOT IN ('tecnico','cliente') OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL THEN
  RAISE EXCEPTION 'invalid registration' USING ERRCODE='22023';
 END IF;
 IF (SELECT count(DISTINCT x) FROM unnest(p_companies) AS x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'duplicate company' USING ERRCODE='22023'; END IF;
 -- A verified provider account is required; this function never creates or edits it.
 IF NOT EXISTS(SELECT 1 FROM neon_auth."user" u WHERE u.id=p_subject AND u."emailVerified" AND NOT coalesce(u.banned,false) AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0)) THEN
  RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514';
 END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 PERFORM 1 FROM auditar_sst.companies c WHERE c.id=ANY(p_companies) ORDER BY c.id FOR SHARE;
 SELECT count(*),coalesce(jsonb_agg(c.legacy_id ORDER BY c.legacy_id),'[]'::jsonb) INTO matched,legacy_ids
 FROM auditar_sst.companies c WHERE c.id=ANY(p_companies) AND c.active AND c.legacy_id IS NOT NULL AND c.legacy_id<>''
 AND (SELECT count(*) FROM auditar_sst.companies c2 WHERE c2.legacy_id=c.legacy_id)=1;
 IF matched<>cardinality(p_companies) THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 expected_role:=CASE p_role WHEN 'tecnico' THEN 'technician' ELSE 'client' END;
 SELECT * INTO i FROM auditar_sst.identities WHERE auth_subject=p_subject::text FOR UPDATE;
 IF FOUND THEN
  SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=i.id FOR UPDATE;
  IF i.id=a OR i.active OR i.display_name IS DISTINCT FROM p_name OR l.identity_id IS NULL OR l.legacy_user_id IS DISTINCT FROM p_legacy_id OR l.legacy_role IS DISTINCT FROM p_role OR l.all_companies IS DISTINCT FROM false OR l.legacy_active IS DISTINCT FROM true OR l.company_ids IS DISTINCT FROM legacy_ids OR l.permissions IS DISTINCT FROM '{}'::jsonb
   OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links ml WHERE ml.identity_id=i.id)
   OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=i.id AND (NOT m.active OR m.role<>expected_role OR NOT(m.company_id=ANY(p_companies))))
   OR (SELECT count(*) FROM auditar_sst.memberships m WHERE m.identity_id=i.id AND m.active AND m.role=expected_role AND m.company_id=ANY(p_companies))<>cardinality(p_companies)
  THEN RAISE EXCEPTION 'registration conflict' USING ERRCODE='23505'; END IF;
 ELSE
  IF EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE legacy_user_id=p_legacy_id) THEN RAISE EXCEPTION 'registration conflict' USING ERRCODE='23505'; END IF;
  INSERT INTO auditar_sst.identities(auth_subject,display_name,active) VALUES(p_subject::text,p_name,false) RETURNING * INTO i;
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(i.id,p_legacy_id,p_role,true,false,legacy_ids,'{}'::jsonb);
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active)
  SELECT x,i.id,expected_role,true FROM unnest(p_companies) AS x;
  created:=true;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',i.id,'legacyId',p_legacy_id,'role',p_role,'companyIds',to_jsonb(ARRAY(SELECT x FROM unnest(p_companies) AS x ORDER BY x)),'active',false,'created',created,'activationRequired',true);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.original_user_prepare_v1(uuid,text,text,text,uuid[]) FROM PUBLIC;
-- Deliberately no GRANT to auditar_sst_api until real provider integration and tests pass.
