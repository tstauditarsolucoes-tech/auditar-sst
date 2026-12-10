-- Pending invitation is a request, never a provider credential or an active account.
-- Actual provisioning/verification remains with managed Neon Auth.
CREATE TABLE auditar_sst.original_technician_invites_v1 (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 email text NOT NULL CHECK(email=lower(btrim(email)) AND length(email)<=254),
 display_name text NOT NULL CHECK(length(display_name) BETWEEN 3 AND 200),
 company_ids uuid[] NOT NULL CHECK(cardinality(company_ids) BETWEEN 1 AND 100),
 requested_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL DEFAULT (now()+interval '7 days'),
 status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','completed','cancelled')),
 identity_id uuid REFERENCES auditar_sst.identities(id),
 CHECK((status='completed')=(identity_id IS NOT NULL))
);
CREATE UNIQUE INDEX original_technician_invite_pending_email_v1 ON auditar_sst.original_technician_invites_v1(email) WHERE status='pending';
REVOKE ALL ON TABLE auditar_sst.original_technician_invites_v1 FROM PUBLIC,auditar_sst_api;

CREATE FUNCTION auditar_sst.original_technician_invite_v1(p_email text,p_name text,p_companies uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r auditar_sst.original_technician_invites_v1%ROWTYPE; ids uuid[];
BEGIN
 IF p_email IS NULL OR p_email<>lower(btrim(p_email)) OR length(p_email)>254 OR p_email !~ '^[^[:space:]@[:cntrl:]]+@[^[:space:]@[:cntrl:]]+\.[^[:space:]@[:cntrl:]]+$' OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_name ~ '[[:cntrl:]]' OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT ARRAY(SELECT x FROM unnest(p_companies) x ORDER BY x) INTO ids;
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

CREATE FUNCTION auditar_sst.original_technician_invites_v1(p_limit integer,p_offset integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin();
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid page' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('ok',true,'limit',p_limit,'offset',p_offset,'items',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM (
 SELECT id,email,display_name AS name,company_ids AS "companyIds",CASE WHEN status='pending' AND expires_at<=now() THEN 'expired' ELSE status END AS status,expires_at AS "expiresAt",identity_id AS "identityId"
 FROM auditar_sst.original_technician_invites_v1 r WHERE requested_by=a AND NOT EXISTS(SELECT 1 FROM unnest(r.company_ids) x WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=x AND m.identity_id=a AND m.active AND m.role='auditar_admin'))
 ORDER BY created_at DESC,id LIMIT p_limit OFFSET p_offset)x),'[]'::jsonb));
END $f$;

CREATE FUNCTION auditar_sst.original_technician_invite_finish_v1(p_id uuid,p_action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r auditar_sst.original_technician_invites_v1%ROWTYPE; prepared jsonb;
BEGIN
 IF p_id IS NULL OR p_action IS NULL OR p_action NOT IN ('complete','cancel') THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO r FROM auditar_sst.original_technician_invites_v1 WHERE id=p_id AND requested_by=a FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM unnest(r.company_ids) x WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=x AND m.identity_id=a AND m.active AND m.role='auditar_admin')) THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='42501'; END IF;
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
REVOKE ALL ON FUNCTION auditar_sst.original_technician_invite_v1(text,text,uuid[]),auditar_sst.original_technician_invites_v1(integer,integer),auditar_sst.original_technician_invite_finish_v1(uuid,text) FROM PUBLIC;
-- No permanent API grants until isolated hosting review.
