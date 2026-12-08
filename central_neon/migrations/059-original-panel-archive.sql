-- Portal visibility only. Never deactivate companies, memberships, or device sync.
-- statement
CREATE TABLE auditar_sst.original_panel_archive_v1 (
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),
 archived boolean NOT NULL,
 changed_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 changed_at timestamptz NOT NULL DEFAULT now(),
 reason text NOT NULL DEFAULT '' CHECK (length(reason)<=1000)
);
-- statement
CREATE TABLE auditar_sst.original_panel_archive_events_v1 (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 archived boolean NOT NULL,
 reason text NOT NULL CHECK(length(reason)<=1000),
 created_at timestamptz NOT NULL DEFAULT now()
);
-- statement
ALTER TABLE auditar_sst.original_panel_archive_v1 ENABLE ROW LEVEL SECURITY;
-- statement
ALTER TABLE auditar_sst.original_panel_archive_events_v1 ENABLE ROW LEVEL SECURITY;
-- statement
REVOKE ALL ON auditar_sst.original_panel_archive_v1, auditar_sst.original_panel_archive_events_v1 FROM PUBLIC,auditar_sst_api;
-- statement
CREATE FUNCTION auditar_sst.original_panel_archived_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); items jsonb; n bigint;
BEGIN
 SELECT count(*) INTO n FROM auditar_sst.original_panel_archive_v1 WHERE archived;
 IF n>500 THEN RAISE EXCEPTION 'too many records' USING ERRCODE='54000'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('companyId',c.id,'name',c.name,'cnpj',coalesce(c.cnpj,''),'city','','uf','','archivedAt',s.changed_at,'reason',s.reason) ORDER BY s.changed_at DESC,c.id),'[]'::jsonb) INTO items
 FROM auditar_sst.original_panel_archive_v1 s JOIN auditar_sst.companies c ON c.id=s.company_id WHERE s.archived;
 RETURN jsonb_build_object('ok',true,'items',items);
END $$;
-- statement
CREATE FUNCTION auditar_sst.original_panel_archive_change_v1(c uuid, desired boolean, why text DEFAULT '')
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); previous boolean; note text:=btrim(coalesce(why,''));
BEGIN
 IF c IS NULL OR desired IS NULL OR length(note)>1000 THEN RAISE EXCEPTION 'invalid parameters' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='P0002'; END IF;
 SELECT archived INTO previous FROM auditar_sst.original_panel_archive_v1 WHERE company_id=c;
 IF coalesce(previous,false)=desired THEN RETURN jsonb_build_object('ok',true,'changed',false,'archived',desired); END IF;
 INSERT INTO auditar_sst.original_panel_archive_v1(company_id,archived,changed_by,reason) VALUES(c,desired,a,note)
 ON CONFLICT(company_id) DO UPDATE SET archived=excluded.archived,changed_by=excluded.changed_by,changed_at=now(),reason=excluded.reason;
 INSERT INTO auditar_sst.original_panel_archive_events_v1(company_id,actor_id,archived,reason) VALUES(c,a,desired,note);
 RETURN jsonb_build_object('ok',true,'changed',true,'archived',desired);
END $$;
-- statement
CREATE FUNCTION auditar_sst.original_visible_catalog_v1(c uuid, full_data boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE payload jsonb; visible jsonb;
BEGIN
 payload:=auditar_sst.legacy_portal_catalog(c,full_data);
 IF c IS NOT NULL THEN
  IF EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 WHERE company_id=c AND archived) THEN RAISE EXCEPTION 'panel archived' USING ERRCODE='42501'; END IF;
  RETURN payload;
 END IF;
 SELECT coalesce(jsonb_agg(x ORDER BY ord),'[]'::jsonb) INTO visible
 FROM jsonb_array_elements(payload->'companies') WITH ORDINALITY AS p(x,ord)
 WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 s WHERE s.archived AND s.company_id=(x->>'id')::uuid);
 RETURN jsonb_set(payload,'{companies}',visible);
END $$;
-- statement
REVOKE ALL ON FUNCTION auditar_sst.original_panel_archived_v1(),auditar_sst.original_panel_archive_change_v1(uuid,boolean,text),auditar_sst.original_visible_catalog_v1(uuid,boolean) FROM PUBLIC;
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.original_panel_archived_v1(),auditar_sst.original_visible_catalog_v1(uuid,boolean) TO auditar_sst_api;
-- statement
-- Mutation intentionally not granted yet: integrate every portal visibility path and test first.
REVOKE ALL ON FUNCTION auditar_sst.original_panel_archive_change_v1(uuid,boolean,text) FROM auditar_sst_api;
