-- Rollback of 20261228-original-panel-session-sliding.sql: the exact previous
-- definition (10 minutes, no renewal). Deploy a server that issues at most
-- 600 seconds before applying it, or logins will fail.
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
  IF ttl IS NULL OR ttl NOT BETWEEN 1 AND 600 THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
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
 WHERE s.token_hash=h AND s.expires_at>now();
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'subject',sub);
END $function$;
COMMIT;
