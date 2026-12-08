-- Homologation only. Validate both identity and legacy access for every panel request.
CREATE OR REPLACE FUNCTION auditar_sst.panel_session_v1()
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO pg_catalog,auditar_sst
AS $$
 SELECT coalesce((
  SELECT jsonb_build_object('ok',true,'role',l.legacy_role,'globalAdmin',l.legacy_role='admin' AND l.all_companies)
  FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
  WHERE i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active
   AND l.legacy_role IN ('admin','tecnico','cliente')
 ),'{"ok":false}'::jsonb)
$$;
REVOKE ALL ON FUNCTION auditar_sst.panel_session_v1() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.panel_session_v1() TO auditar_sst_api;
