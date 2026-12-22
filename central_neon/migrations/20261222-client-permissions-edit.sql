-- Port the six existing original client access flags, without changing identity
-- enrollment, memberships, passwords, company scope, or unrelated permissions.
CREATE FUNCTION auditar_sst.original_client_permissions_edit_v1(p_id uuid, p_permissions jsonb)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE
 a uuid := auditar_sst.require_global_admin();
 l auditar_sst.legacy_user_access%ROWTYPE;
 scope_ids uuid[];
 keys constant text[] := ARRAY['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas'];
BEGIN
 IF p_id IS NULL OR p_id=a OR p_permissions IS NULL OR jsonb_typeof(p_permissions)<>'object' THEN
  RAISE EXCEPTION 'invalid permissions' USING ERRCODE='22023';
 END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(p_permissions))<>cardinality(keys)
  OR NOT (p_permissions ?& keys)
  OR EXISTS (SELECT 1 FROM jsonb_each(p_permissions) e WHERE jsonb_typeof(e.value)<>'boolean') THEN
  RAISE EXCEPTION 'invalid permissions' USING ERRCODE='22023';
 END IF;
 -- Reuse the registration lock, including the original admin scope check.
 PERFORM pg_advisory_xact_lock(471902603);
 IF NOT EXISTS (SELECT 1 FROM auditar_sst.device_session() d WHERE d->>'role'='admin' AND d->>'globalLegacyAccess'='true') THEN
  RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM auditar_sst.identities WHERE id=p_id FOR UPDATE;
 SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=p_id FOR UPDATE;
 IF NOT FOUND OR l.legacy_role<>'cliente' OR l.all_companies OR jsonb_typeof(l.permissions)<>'object'
  OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links WHERE identity_id=p_id)
  OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE identity_id=p_id AND role<>'client') THEN
  RAISE EXCEPTION 'client access unavailable' USING ERRCODE='42501';
 END IF;
 SELECT array_agg(company_id ORDER BY company_id) INTO scope_ids FROM auditar_sst.memberships WHERE identity_id=p_id;
 IF scope_ids IS NULL OR cardinality(scope_ids)>100 THEN
  RAISE EXCEPTION 'client scope unavailable' USING ERRCODE='42501';
 END IF;
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,scope_ids,false);
 UPDATE auditar_sst.legacy_user_access SET permissions=l.permissions||p_permissions WHERE identity_id=p_id;
 RETURN jsonb_build_object('ok',true,'id',p_id,'clientPermissions',l.permissions||p_permissions);
END
$function$;
REVOKE ALL ON FUNCTION auditar_sst.original_client_permissions_edit_v1(uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_client_permissions_edit_v1(uuid,jsonb) TO auditar_sst_api;
