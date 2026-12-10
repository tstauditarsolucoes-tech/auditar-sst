-- Apply the same transactional scope protection to invitation mutations.
CREATE OR REPLACE FUNCTION auditar_sst.original_technician_invite_v1(p_email text,p_name text,p_companies uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r auditar_sst.original_technician_invites_v1%ROWTYPE; ids uuid[];
BEGIN
 IF p_email IS NULL OR p_email<>lower(btrim(p_email)) OR length(p_email)>254 OR p_email !~ '^[^[:space:]@[:cntrl:]]+@[^[:space:]@[:cntrl:]]+\.[^[:space:]@[:cntrl:]]+$' OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_name ~ '[[:cntrl:]]' OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT ARRAY(SELECT x FROM unnest(p_companies) x ORDER BY x) INTO ids;
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,ids,true);
 IF EXISTS(SELECT 1 FROM unnest(ids) x WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id WHERE m.company_id=x AND m.identity_id=a AND m.active AND m.role='auditar_admin' AND c.active AND c.legacy_id IS NOT NULL)) THEN RAISE EXCEPTION 'company scope unavailable' USING ERRCODE='42501'; END IF;
 -- Never invite a provider identity already registered with any SST role.
 IF EXISTS(SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text WHERE lower(u.email)=p_email) THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23505'; END IF;
 SELECT * INTO r FROM auditar_sst.original_technician_invites_v1 WHERE email=p_email AND status='pending' FOR UPDATE;
 IF FOUND THEN
  IF r.requested_by<>a OR r.expires_at<=now() OR r.display_name<>p_name OR r.company_ids<>ids THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO auditar_sst.original_technician_invites_v1(email,display_name,company_ids,requested_by) VALUES(p_email,p_name,ids,a) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id,'status','pending','email',r.email,'name',r.display_name,'companyIds',to_jsonb(r.company_ids),'expiresAt',r.expires_at,'emailSent',false);
END $f$;

CREATE OR REPLACE FUNCTION auditar_sst.original_technician_invite_finish_v1(p_id uuid,p_action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r auditar_sst.original_technician_invites_v1%ROWTYPE; prepared jsonb;
BEGIN
 IF p_id IS NULL OR p_action IS NULL OR p_action NOT IN ('complete','cancel') THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO r FROM auditar_sst.original_technician_invites_v1 WHERE id=p_id AND requested_by=a FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM unnest(r.company_ids) x WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=x AND m.identity_id=a AND m.active AND m.role='auditar_admin')) THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='42501'; END IF;
 -- Hold the original administrative scope even when cancelling an expired
 -- invitation for an archived company. Completion of a new invitation still
 -- requires active companies in original_technician_prepare_v1.
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,r.company_ids,false);
 IF p_action='cancel' THEN
  IF r.status='completed' THEN RAISE EXCEPTION 'already completed' USING ERRCODE='23505'; END IF;
  UPDATE auditar_sst.original_technician_invites_v1 SET status='cancelled' WHERE id=p_id RETURNING * INTO r;
 ELSE
  IF r.status='cancelled' OR (r.status='pending' AND r.expires_at<=now()) THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  IF r.status='pending' THEN
   -- Requires an existing, verified, non-banned provider account and credential.
   -- The existing enrollment function creates an inactive technical identity.
   prepared:=auditar_sst.original_technician_prepare_email_v1(r.email,r.display_name,r.company_ids);
   IF prepared->>'created'<>'true' THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23505'; END IF;
   UPDATE auditar_sst.original_technician_invites_v1 SET status='completed',identity_id=(prepared->>'id')::uuid WHERE id=p_id RETURNING * INTO r;
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id,'status',r.status,'identityId',r.identity_id);
END $f$;
REVOKE ALL ON FUNCTION auditar_sst.original_technician_invite_v1(text,text,uuid[]),auditar_sst.original_technician_invite_finish_v1(uuid,text) FROM PUBLIC;
