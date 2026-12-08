CREATE TABLE auditar_sst.management_snapshot_drafts_v1 (
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 owner_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 snapshot text NOT NULL CHECK(octet_length(snapshot) BETWEEN 2 AND 2097152),
 sha256 text NOT NULL CHECK(sha256=encode(pg_catalog.sha256(convert_to(snapshot,'UTF8')),'hex')),
 updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,owner_id)
);

ALTER TABLE auditar_sst.management_snapshot_drafts_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.management_snapshot_drafts_v1 FROM PUBLIC,auditar_sst_api;

CREATE FUNCTION auditar_sst.management_snapshot_draft_v1(c uuid,mode text,base bigint DEFAULT NULL,raw text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); s auditar_sst.management_snapshot_drafts_v1%ROWTYPE; j jsonb; h text; current_rev bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS NULL OR mode NOT IN ('metadata','save') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('management-draft:'||c::text||':'||a::text,0));
  IF NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO s FROM auditar_sst.management_snapshot_drafts_v1 WHERE company_id=c AND owner_id=a;
 current_rev:=coalesce(s.revision,0);
 IF mode='save' THEN
  IF base IS NULL OR base<0 OR base>9007199254740990 OR raw IS NULL OR octet_length(raw) NOT BETWEEN 2 AND 2097152 THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
  j:=raw::jsonb;
  IF jsonb_typeof(j) IS DISTINCT FROM 'object' OR j#>>'{company,id}' IS DISTINCT FROM c::text OR jsonb_typeof(j->'summary') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'updatedAt') IS DISTINCT FROM 'string' OR j ?| ARRAY['accessToken','syncKey','authToken','sessionToken','medicalExams','medicalAlerts','workforceDetails','credentials','notifications'] THEN RAISE EXCEPTION 'invalid scope or restricted fields' USING ERRCODE='22023'; END IF;
  h:=encode(pg_catalog.sha256(convert_to(raw,'UTF8')),'hex');
  IF current_rev>0 AND s.sha256=h AND s.snapshot=raw THEN
   RETURN jsonb_build_object('ok',true,'companyId',c,'revision',current_rev,'sha256',s.sha256,'updatedAt',s.updated_at,'published',false);
  END IF;
  IF base<>current_rev THEN RETURN jsonb_build_object('ok',false,'code','DRAFT_CONFLICT','companyId',c,'revision',current_rev,'published',false); END IF;
  INSERT INTO auditar_sst.management_snapshot_drafts_v1(company_id,owner_id,revision,snapshot,sha256) VALUES(c,a,base+1,raw,h)
   ON CONFLICT(company_id,owner_id) DO UPDATE SET revision=excluded.revision,snapshot=excluded.snapshot,sha256=excluded.sha256,updated_at=now() RETURNING * INTO s;
  current_rev:=s.revision;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'revision',current_rev,'sha256',s.sha256,'updatedAt',s.updated_at,'published',false);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.management_snapshot_draft_v1(uuid,text,bigint,text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.management_snapshot_draft_v1(uuid,text,bigint,text) TO auditar_sst_api;
