-- Original panel sessions: the opaque session no longer ends 10 minutes after
-- login. It lasts 30 minutes without use, each use slides it, and it never
-- goes past 12 hours from login. Every resolution still requires an active,
-- verified identity with panel access, so deactivation takes effect at once.
-- Same signature, owner and grants (CREATE OR REPLACE keeps the ACL).
BEGIN;
CREATE OR REPLACE FUNCTION auditar_sst.original_panel_session_v1(mode text, h text, ttl integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid; sub text;
BEGIN
 IF mode IS NULL OR mode NOT IN ('issue','resolve','revoke') OR h IS NULL OR h !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid session operation' USING ERRCODE='22023'; END IF;
 IF mode='issue' THEN
  -- Up to 30 minutes of inactivity; each use slides it, never past 12 hours from login.
  IF ttl IS NULL OR ttl NOT BETWEEN 1 AND 1800 THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
  a:=auditar_sst.actor_id();
  IF coalesce((auditar_sst.original_client_login_profile_v1(NULL)->>'ok')::boolean,false) IS NOT TRUE THEN a:=auditar_sst.require_global_admin(); END IF;
  SELECT i.auth_subject INTO sub FROM auditar_sst.identities i JOIN neon_auth."user" u ON u.id::text=i.auth_subject WHERE i.id=a AND i.active AND u."emailVerified" AND NOT coalesce(u.banned,false) FOR UPDATE OF i;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  DELETE FROM auditar_sst.original_panel_sessions_v1 WHERE identity_id=a AND expires_at<=now();
  IF (SELECT count(*) FROM auditar_sst.original_panel_sessions_v1 WHERE identity_id=a)>=5 THEN RAISE EXCEPTION 'session limit' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.original_panel_sessions_v1(token_hash,identity_id,auth_subject,expires_at) VALUES(h,a,sub,now()+make_interval(secs=>ttl));
  RETURN jsonb_build_object('ok',true);
 END IF;
 IF ttl IS NOT NULL THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
 IF mode='revoke' THEN
  -- Possession of the high entropy session bearer authorizes revocation of that session only.
  DELETE FROM auditar_sst.original_panel_sessions_v1 WHERE token_hash=h;
  RETURN jsonb_build_object('ok',true);
 END IF;
 SELECT s.auth_subject INTO sub FROM auditar_sst.original_panel_sessions_v1 s
 JOIN auditar_sst.identities i ON i.id=s.identity_id AND i.active AND i.auth_subject=s.auth_subject
 JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND ((l.legacy_role='admin' AND l.all_companies) OR (l.legacy_role='cliente' AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active WHERE m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin') AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived))))
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject AND u."emailVerified" AND NOT coalesce(u.banned,false)
 WHERE s.token_hash=h AND s.expires_at>now() AND s.created_at>now()-interval '12 hours';
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- Sliding renewal, written at most once every 5 minutes per session.
 UPDATE auditar_sst.original_panel_sessions_v1 SET expires_at=least(now()+interval '30 minutes',created_at+interval '12 hours')
 WHERE token_hash=h AND expires_at<least(now()+interval '25 minutes',created_at+interval '12 hours');
 RETURN jsonb_build_object('ok',true,'subject',sub);
END $function$;
COMMIT;
