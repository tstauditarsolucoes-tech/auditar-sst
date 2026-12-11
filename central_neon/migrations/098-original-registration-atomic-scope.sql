-- Serialize scope validation with other registration mutations and retain the
-- exact administrator membership rows until the transaction commits.
-- No provider password writes, new accounts or global permissions.
CREATE FUNCTION auditar_sst.original_registration_lock_scope_v1(p_actor uuid,p_companies uuid[],p_require_active boolean)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE n integer;
BEGIN
 IF p_actor IS NULL OR p_require_active IS NULL OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN
  RAISE EXCEPTION 'invalid registration scope' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 -- Recheck authority after waiting, and hold the granting rows.
 PERFORM 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 WHERE i.id=p_actor AND i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies FOR SHARE OF i,l;
 IF NOT FOUND THEN RAISE EXCEPTION 'registration administrator unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id
 WHERE m.identity_id=p_actor AND m.company_id=ANY(p_companies) AND m.active AND m.role='auditar_admin' AND (c.active OR NOT p_require_active)
 ORDER BY m.company_id FOR SHARE OF m,c;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>cardinality(p_companies) THEN RAISE EXCEPTION 'company scope unavailable' USING ERRCODE='42501'; END IF;
END $f$;
REVOKE ALL ON FUNCTION auditar_sst.original_registration_lock_scope_v1(uuid,uuid[],boolean) FROM PUBLIC,auditar_sst_api;

-- Enforce the actual administrator company memberships and permit safe revocation even if a selected company is archived.
CREATE OR REPLACE FUNCTION auditar_sst.original_technician_prepare_v1(p_subject uuid,p_legacy_id text,p_name text,p_companies uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r jsonb; target uuid;
BEGIN
 IF p_name IS NULL OR p_name ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid registration' USING ERRCODE='22023'; END IF;
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,p_companies,true);
 r:=auditar_sst.original_user_prepare_v1(p_subject,p_legacy_id,p_name,'tecnico',p_companies);
 target:=(r->>'id')::uuid;
 IF r->>'created'='true' THEN
  INSERT INTO auditar_sst.original_technician_enrollment_v1(identity_id,enrolled_by) VALUES(target,a);
 ELSIF NOT EXISTS(SELECT 1 FROM auditar_sst.original_technician_enrollment_v1 WHERE identity_id=target) THEN
  RAISE EXCEPTION 'prior registration not enrolled' USING ERRCODE='42501';
 END IF;
 RETURN r;
END $f$;

CREATE OR REPLACE FUNCTION auditar_sst.original_technician_edit_v1(p_id uuid,p_name text,p_companies uuid[],p_active boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); i auditar_sst.identities%ROWTYPE; l auditar_sst.legacy_user_access%ROWTYPE; legacy_ids jsonb; matched integer;
BEGIN
 IF p_id IS NULL OR p_id=a OR p_active IS NULL OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_name ~ '[[:cntrl:]]' OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'invalid registration' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO i FROM auditar_sst.identities WHERE id=p_id FOR UPDATE;
 SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=p_id FOR UPDATE;
 IF i.id IS NULL OR l.identity_id IS NULL OR l.legacy_role<>'tecnico' OR l.all_companies OR l.permissions<>'{}'::jsonb OR NOT EXISTS(SELECT 1 FROM auditar_sst.original_technician_enrollment_v1 WHERE identity_id=p_id) OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links WHERE identity_id=p_id) OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE identity_id=p_id AND role<>'technician') THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='42501'; END IF;
 -- Lock the full historical scope as well as the new selection. Removed
 -- memberships remain inactive, not deleted. Archived links may be revoked.
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,p_companies,p_active);
 PERFORM 1 FROM auditar_sst.memberships m
 WHERE m.identity_id=a AND m.active AND m.role='auditar_admin'
 AND EXISTS(SELECT 1 FROM auditar_sst.memberships t WHERE t.identity_id=p_id AND t.company_id=m.company_id)
 ORDER BY m.company_id FOR SHARE OF m;
 IF EXISTS(SELECT 1 FROM auditar_sst.memberships t WHERE t.identity_id=p_id AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=t.company_id AND m.identity_id=a AND m.active AND m.role='auditar_admin')) THEN
  RAISE EXCEPTION 'company scope unavailable' USING ERRCODE='42501';
 END IF;
 IF p_active AND NOT EXISTS(SELECT 1 FROM neon_auth."user" u WHERE u.id::text=i.auth_subject AND u."emailVerified" AND NOT coalesce(u.banned,false) AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0)) THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=ANY(p_companies) ORDER BY id FOR SHARE;
 SELECT count(*),coalesce(jsonb_agg(legacy_id ORDER BY legacy_id),'[]'::jsonb) INTO matched,legacy_ids FROM auditar_sst.companies WHERE id=ANY(p_companies) AND (active OR NOT p_active) AND legacy_id IS NOT NULL AND legacy_id<>'';
 IF matched<>cardinality(p_companies) THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 UPDATE auditar_sst.memberships SET active=false WHERE identity_id=p_id AND NOT(company_id=ANY(p_companies));
 INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) SELECT x,p_id,'technician',p_active FROM unnest(p_companies) x ON CONFLICT(company_id,identity_id) DO UPDATE SET active=EXCLUDED.active;
 UPDATE auditar_sst.legacy_user_access SET company_ids=legacy_ids,legacy_active=p_active WHERE identity_id=p_id;
 UPDATE auditar_sst.identities SET display_name=p_name,active=p_active WHERE id=p_id;
 RETURN jsonb_build_object('ok',true,'id',p_id,'name',p_name,'role','tecnico','active',p_active,'companyIds',to_jsonb(ARRAY(SELECT x FROM unnest(p_companies) x ORDER BY x)));
END $f$;


REVOKE ALL ON FUNCTION auditar_sst.original_technician_prepare_v1(uuid,text,text,uuid[]),auditar_sst.original_technician_edit_v1(uuid,text,uuid[],boolean) FROM PUBLIC;
