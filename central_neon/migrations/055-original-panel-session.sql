-- Short-lived original panel compatibility sessions, only for the verified administrator in QA.
-- No provider JWT, password or plaintext bearer is stored.
CREATE TABLE auditar_sst.original_panel_sessions_v1 (
 token_hash text PRIMARY KEY CHECK(token_hash ~ '^[0-9a-f]{64}$'),
 identity_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 auth_subject text NOT NULL CHECK(length(auth_subject) BETWEEN 1 AND 512),
 created_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL,
 CHECK(expires_at>created_at AND expires_at<=created_at+interval '10 minutes')
);
ALTER TABLE auditar_sst.original_panel_sessions_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.original_panel_sessions_v1 FROM PUBLIC,auditar_sst_api,auditar_sst_native_login;
CREATE INDEX original_panel_sessions_v1_identity_expiry ON auditar_sst.original_panel_sessions_v1(identity_id,expires_at);
CREATE FUNCTION auditar_sst.original_panel_session_v1(mode text,h text,ttl integer DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid; sub text;
BEGIN
 IF mode IS NULL OR mode NOT IN ('issue','resolve','revoke') OR h IS NULL OR h !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid session operation' USING ERRCODE='22023'; END IF;
 IF mode='issue' THEN
  IF ttl IS NULL OR ttl NOT BETWEEN 1 AND 600 THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
  a:=auditar_sst.require_global_admin();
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
 JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject AND u."emailVerified" AND NOT coalesce(u.banned,false)
 WHERE s.token_hash=h AND s.expires_at>now();
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'subject',sub);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.original_panel_session_v1(text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_panel_session_v1(text,text,integer) TO auditar_sst_api;
