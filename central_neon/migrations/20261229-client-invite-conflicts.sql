-- QA candidate: client invitation only: prevent cross-profile conflicts and preserve expired history.
BEGIN;
SELECT pg_advisory_xact_lock(471902603);
DO $guard$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.original_client_invite_v1(text,uuid,jsonb)') AND md5(prosrc) IN ('95caaaf962d07091ab28a9ad32bc6004','b769c9bedc3b59e3cc1a51a945f2665b') AND prosecdef) THEN RAISE EXCEPTION 'unexpected definition: original_client_invite_v1(text,uuid,jsonb)'; END IF;
 IF to_regclass('auditar_sst.cipa_member_invites_v1') IS NULL OR to_regclass('auditar_sst.original_director_access_v1') IS NULL THEN RAISE EXCEPTION 'CIPA/director invitation schema required'; END IF;
END $guard$;

CREATE OR REPLACE FUNCTION auditar_sst.original_client_invite_v1(p_mode text, p_id uuid, p_payload jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE
 keys constant text[]:=ARRAY['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas'];
 uuid_re constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
 a uuid; r auditar_sst.original_client_invites_v1%ROWTYPE; l auditar_sst.legacy_user_access%ROWTYPE;
 s text; e text; n text; c uuid; act boolean; perms jsonb; leg text; ident uuid; scope uuid[]; provider uuid;
BEGIN
 IF p_mode IS NULL OR p_mode NOT IN ('save','cancel','list','edit_user','pending','accept') THEN
  RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023';
 END IF;

 IF p_mode='pending' THEN
  IF p_id IS NOT NULL OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object'
   OR (SELECT count(*) FROM jsonb_object_keys(p_payload))<>1 OR jsonb_typeof(p_payload->'email') IS DISTINCT FROM 'string' THEN
   RAISE EXCEPTION 'invalid lookup' USING ERRCODE='22023';
  END IF;
  e:=p_payload->>'email';
  IF e<>lower(btrim(e)) OR length(e)>254 THEN RAISE EXCEPTION 'invalid lookup' USING ERRCODE='22023'; END IF;
  SELECT * INTO r FROM auditar_sst.original_client_invites_v1 WHERE email=e AND status='pending' AND expires_at>now();
  IF NOT FOUND OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   OR EXISTS(SELECT 1 FROM auditar_sst.original_director_access_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=r.company_id AND active)
   OR (SELECT count(*) FROM neon_auth."user" u WHERE lower(u.email)=e)>1
   OR EXISTS(SELECT 1 FROM neon_auth."user" u WHERE lower(u.email)=e AND coalesce(u.banned,false))
   OR EXISTS(SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text WHERE lower(u.email)=e) THEN
   RETURN jsonb_build_object('ok',true,'available',false);
  END IF;
  SELECT u.id INTO provider FROM neon_auth."user" u WHERE lower(u.email)=e;
  RETURN jsonb_build_object('ok',true,'available',true,'name',r.display_name,'subject',provider::text);
 END IF;

 IF p_mode='accept' THEN
  IF p_id IS NOT NULL OR p_payload IS NOT NULL THEN RAISE EXCEPTION 'invalid acceptance' USING ERRCODE='22023'; END IF;
  s:=nullif(current_setting('auditar.subject',true),'');
  IF s IS NULL OR s !~ uuid_re THEN RAISE EXCEPTION 'subject unavailable' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(471902603);
  IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE auth_subject=s) THEN RAISE EXCEPTION 'already registered' USING ERRCODE='23505'; END IF;
  SELECT lower(u.email) INTO e FROM neon_auth."user" u
  WHERE u.id=s::uuid AND u."emailVerified" AND NOT coalesce(u.banned,false)
   AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0);
  IF NOT FOUND THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
  -- Any session opened before the password reset could belong to someone
  -- who created the account without controlling the mailbox.
  IF EXISTS(SELECT 1 FROM neon_auth.session ss WHERE ss."userId"=s::uuid AND ss."expiresAt">now()) THEN
   RAISE EXCEPTION 'provider session open' USING ERRCODE='23514';
  END IF;
  -- Existing ambiguous records must not be accepted into an unintended role.
  IF EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   OR EXISTS(SELECT 1 FROM auditar_sst.original_director_access_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now()) THEN RAISE EXCEPTION 'invitation conflict' USING ERRCODE='23505'; END IF;
  SELECT * INTO r FROM auditar_sst.original_client_invites_v1 WHERE email=e AND status='pending' AND expires_at>now() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  SELECT legacy_id INTO leg FROM auditar_sst.companies WHERE id=r.company_id AND active AND legacy_id IS NOT NULL AND legacy_id<>'' FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
  INSERT INTO auditar_sst.identities(auth_subject,display_name,active) VALUES(s,r.display_name,r.active) RETURNING id INTO ident;
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(ident,'cli_'||replace(r.id::text,'-',''),'cliente',true,false,jsonb_build_array(leg),r.permissions);
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(r.company_id,ident,'client',true);
  UPDATE auditar_sst.original_client_invites_v1 SET status='accepted',identity_id=ident,accepted_at=now(),updated_at=now() WHERE id=r.id;
  RETURN jsonb_build_object('ok',true,'accepted',true,'name',r.display_name,'active',r.active);
 END IF;

 a:=auditar_sst.require_global_admin();

 IF p_mode='list' THEN
  IF p_id IS NOT NULL OR p_payload IS NOT NULL THEN RAISE EXCEPTION 'invalid list' USING ERRCODE='22023'; END IF;
  RETURN jsonb_build_object('ok',true,'invites',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.display_name,'email',x.email,
   'companyId',x.company_id,'active',x.active,'permissions',x.permissions,'expiresAt',x.expires_at,'expired',x.expires_at<=now()) ORDER BY x.created_at DESC,x.id)
   FROM auditar_sst.original_client_invites_v1 x WHERE x.status='pending'),'[]'::jsonb));
 END IF;

 IF p_mode='cancel' THEN
  IF p_id IS NULL OR p_payload IS NOT NULL THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(471902603);
  SELECT * INTO r FROM auditar_sst.original_client_invites_v1 WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR r.status<>'pending' THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[r.company_id],false);
  UPDATE auditar_sst.original_client_invites_v1 SET status='cancelled',updated_at=now() WHERE id=p_id;
  RETURN jsonb_build_object('ok',true,'id',p_id,'status','cancelled');
 END IF;

 -- save and edit_user share name, company, active and permissions.
 IF p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' THEN RAISE EXCEPTION 'invalid client access' USING ERRCODE='22023'; END IF;
 perms:=p_payload->'permissions';
 IF perms IS NULL OR jsonb_typeof(perms)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(perms))<>cardinality(keys) OR NOT (perms ?& keys)
  OR EXISTS(SELECT 1 FROM jsonb_each(perms) x WHERE jsonb_typeof(x.value)<>'boolean')
  OR jsonb_typeof(p_payload->'name') IS DISTINCT FROM 'string' OR jsonb_typeof(p_payload->'active') IS DISTINCT FROM 'boolean'
  OR jsonb_typeof(p_payload->'companyId') IS DISTINCT FROM 'string' OR (p_payload->>'companyId') !~ uuid_re THEN
  RAISE EXCEPTION 'invalid client access' USING ERRCODE='22023';
 END IF;
 n:=p_payload->>'name'; act:=(p_payload->>'active')::boolean; c:=(p_payload->>'companyId')::uuid;
 IF n<>btrim(n) OR length(n) NOT BETWEEN 3 AND 200 OR n ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid client access' USING ERRCODE='22023'; END IF;

 IF p_mode='edit_user' THEN
  IF p_id IS NULL OR p_id=a OR (SELECT count(*) FROM jsonb_object_keys(p_payload))<>4 THEN RAISE EXCEPTION 'invalid client access' USING ERRCODE='22023'; END IF;
  PERFORM pg_advisory_xact_lock(471902603);
  PERFORM 1 FROM auditar_sst.identities WHERE id=p_id FOR UPDATE;
  SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=p_id FOR UPDATE;
  IF NOT FOUND OR l.legacy_role<>'cliente' OR l.all_companies OR jsonb_typeof(l.permissions)<>'object'
   OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links WHERE identity_id=p_id)
   OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE identity_id=p_id AND role<>'client') THEN
   RAISE EXCEPTION 'client access unavailable' USING ERRCODE='42501';
  END IF;
  SELECT array_agg(company_id ORDER BY company_id) INTO scope FROM auditar_sst.memberships WHERE identity_id=p_id;
  IF scope IS NULL OR cardinality(scope)>100 THEN RAISE EXCEPTION 'client scope unavailable' USING ERRCODE='42501'; END IF;
  IF NOT (c=ANY(scope)) THEN RAISE EXCEPTION 'company change unavailable' USING ERRCODE='22023'; END IF;
  PERFORM auditar_sst.original_registration_lock_scope_v1(a,scope,false);
  UPDATE auditar_sst.identities SET display_name=n,active=act WHERE id=p_id;
  UPDATE auditar_sst.legacy_user_access SET permissions=l.permissions||perms WHERE identity_id=p_id;
  RETURN jsonb_build_object('ok',true,'id',p_id,'name',n,'active',act,'clientPermissions',l.permissions||perms);
 END IF;

 -- save: a new or pending invitation.
 IF (SELECT count(*) FROM jsonb_object_keys(p_payload))<>5 OR jsonb_typeof(p_payload->'email') IS DISTINCT FROM 'string' THEN
  RAISE EXCEPTION 'invalid client access' USING ERRCODE='22023';
 END IF;
 e:=p_payload->>'email';
 IF e<>lower(btrim(e)) OR length(e) NOT BETWEEN 6 AND 254 OR e !~ '^[^[:space:]@[:cntrl:]]+@[^[:space:]@[:cntrl:]]+\.[^[:space:]@[:cntrl:]]+$' THEN
  RAISE EXCEPTION 'invalid client access' USING ERRCODE='22023';
 END IF;
 -- Serialize all invitation saves and accepts, including the director.
 PERFORM pg_advisory_xact_lock(471902603);
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c],true);
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND active AND legacy_id IS NOT NULL AND legacy_id<>'') THEN
  RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501';
 END IF;
 IF EXISTS(SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text WHERE lower(u.email)=e) THEN
  RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23505';
 END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now())
   OR EXISTS(SELECT 1 FROM auditar_sst.original_director_access_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now()) THEN RAISE EXCEPTION 'invitation conflict' USING ERRCODE='23505'; END IF;
 IF p_id IS NOT NULL THEN
  SELECT * INTO r FROM auditar_sst.original_client_invites_v1 WHERE id=p_id AND status='pending' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  -- Explicit edit requires permission over the original company even if expired.
  IF r.company_id<>c THEN PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[r.company_id],false); END IF;
  IF r.expires_at<=now() THEN
   UPDATE auditar_sst.original_client_invites_v1 SET status='cancelled',updated_at=now() WHERE id=r.id;
   r.id:=NULL;
  END IF;
 ELSE
  SELECT * INTO r FROM auditar_sst.original_client_invites_v1 WHERE email=e AND status='pending' AND expires_at>now() FOR UPDATE;
  IF r.id IS NOT NULL AND r.company_id<>c THEN PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[r.company_id],false); END IF;
 END IF;
 -- Expiration is a system transition, not an edit of the old registration.
 -- Keep its UUID, scope, original expiry and all history. A new invitation
 -- with the same e-mail gets a new UUID. No live invitation is cancelled here.
 UPDATE auditar_sst.original_client_invites_v1 SET status='cancelled',updated_at=now()
  WHERE email=e AND status='pending' AND expires_at<=now();
 IF r.id IS NOT NULL THEN
  UPDATE auditar_sst.original_client_invites_v1 SET email=e,display_name=n,company_id=c,permissions=perms,active=act,
   updated_at=now(),expires_at=now()+interval '14 days' WHERE id=r.id RETURNING * INTO r;
 ELSE
  INSERT INTO auditar_sst.original_client_invites_v1(email,display_name,company_id,permissions,active,requested_by)
  VALUES(e,n,c,perms,act,a) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id,'status','pending','email',r.email,'name',r.display_name,'companyId',r.company_id,'expiresAt',r.expires_at);
END
$function$;

REVOKE ALL ON FUNCTION auditar_sst.original_client_invite_v1(text,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_client_invite_v1(text,uuid,jsonb) TO auditar_sst_api;

COMMIT;
