-- Last successful individual panel access, not staff previews or login-only activity.
-- statement
CREATE TABLE IF NOT EXISTS auditar_sst.original_client_panel_access_v1 (
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),
 last_access_at timestamptz NOT NULL,
 last_client_id uuid NOT NULL REFERENCES auditar_sst.identities(id)
);
ALTER TABLE auditar_sst.original_client_panel_access_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.original_client_panel_access_v1 FROM PUBLIC,auditar_sst_api;
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_record_client_access_v1(c uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id();
BEGIN
 IF a IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l JOIN auditar_sst.identities i ON i.id=l.identity_id AND i.active JOIN auditar_sst.memberships m ON m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin') JOIN auditar_sst.companies co ON co.id=m.company_id AND co.active WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='cliente' AND co.id=c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 INSERT INTO auditar_sst.original_client_panel_access_v1 AS x(company_id,last_access_at,last_client_id)
 VALUES(c,clock_timestamp(),a) ON CONFLICT(company_id) DO UPDATE SET last_access_at=excluded.last_access_at,last_client_id=excluded.last_client_id WHERE x.last_access_at<excluded.last_access_at;
 RETURN jsonb_build_object('ok',true);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.original_record_client_access_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_record_client_access_v1(uuid) TO auditar_sst_api;
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_visible_catalog_v1(c uuid, full_data boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
DECLARE payload jsonb; visible jsonb; a uuid:=auditar_sst.actor_id(); staff boolean;
BEGIN
 payload:=auditar_sst.legacy_portal_catalog(c,full_data);
 staff:=EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role IN ('admin','tecnico'));
 IF c IS NOT NULL THEN
  IF EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 WHERE company_id=c AND archived) THEN RAISE EXCEPTION 'panel archived' USING ERRCODE='42501'; END IF;
  IF staff AND auditar_sst.staff_access(a,c) THEN
   payload:=jsonb_set(payload,'{company}',(payload->'company')||jsonb_build_object('lastClientAccessAt',(SELECT x.last_access_at FROM auditar_sst.original_client_panel_access_v1 x WHERE x.company_id=c)));
  END IF;
  RETURN payload;
 END IF;
 SELECT coalesce(jsonb_agg(CASE WHEN staff AND auditar_sst.staff_access(a,(x->>'id')::uuid) THEN x||jsonb_build_object('lastClientAccessAt',(SELECT z.last_access_at FROM auditar_sst.original_client_panel_access_v1 z WHERE z.company_id=(x->>'id')::uuid)) ELSE x END ORDER BY ord),'[]'::jsonb) INTO visible
 FROM jsonb_array_elements(payload->'companies') WITH ORDINALITY AS p(x,ord)
 WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 s WHERE s.archived AND s.company_id=(x->>'id')::uuid);
 RETURN jsonb_set(payload,'{companies}',visible);
END $function$;
