CREATE TABLE IF NOT EXISTS auditar_sst.operational_drafts_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 owner_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 kind text NOT NULL CHECK(kind IN ('apr','ar','pt','pet')),
 draft_id text NOT NULL CHECK(draft_id ~ '^[A-Za-z0-9_-]{5,80}$'),
 revision bigint NOT NULL CHECK(revision>0),
 snapshot text NOT NULL CHECK(octet_length(snapshot) BETWEEN 2 AND 200000),
 fingerprint text NOT NULL CHECK(fingerprint=encode(sha256(convert_to(snapshot,'UTF8')),'hex')),
 updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,owner_id,kind,draft_id)
);

ALTER TABLE auditar_sst.operational_drafts_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.operational_drafts_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.operational_draft_v1(c uuid,k text,d text,mode text,base bigint DEFAULT NULL,raw text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); s auditar_sst.operational_drafts_v1%ROWTYPE; j jsonb; hash text; found_row boolean; result jsonb;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF k IS NULL OR k NOT IN ('apr','ar','pt','pet') OR d IS NULL OR d !~ '^[A-Za-z0-9_-]{5,80}$' OR mode IS NULL OR mode NOT IN ('read','save') THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO s FROM auditar_sst.operational_drafts_v1 WHERE company_id=c AND owner_id=a AND kind=k AND draft_id=d;
 found_row:=FOUND;
 result:=jsonb_build_object('ok',true,'kind',k,'draftId',d,'revision',coalesce(s.revision,0),'snapshot',s.snapshot,'fingerprint',s.fingerprint,'status','draft','authorizesWork',false);
 IF mode='read' THEN RETURN result; END IF;
 IF base IS NULL OR base<0 OR base>9007199254740990 OR raw IS NULL OR octet_length(raw) NOT BETWEEN 2 AND 200000 THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
 j:=raw::jsonb;
 IF jsonb_typeof(j) IS DISTINCT FROM 'object' OR j->'version' IS DISTINCT FROM '1'::jsonb OR j->>'id' IS DISTINCT FROM d OR j->>'companyId' IS DISTINCT FROM c::text THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
 IF k='pet' THEN
  IF j->>'userId' IS DISTINCT FROM current_setting('auditar.subject',true) OR jsonb_typeof(j->'values') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'checks') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'checkNotes') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'readings') IS DISTINCT FROM 'array' OR j-ARRAY['version','id','companyId','userId','values','checks','checkNotes','readings'] <> '{}'::jsonb THEN RAISE EXCEPTION 'invalid PET draft' USING ERRCODE='22023'; END IF;
  IF jsonb_array_length(j->'readings')>30 THEN RAISE EXCEPTION 'invalid readings' USING ERRCODE='22023'; END IF;
 ELSE
  IF j->>'kind' IS DISTINCT FROM k OR jsonb_typeof(j->'items') IS DISTINCT FROM 'array' OR j-ARRAY['version','id','kind','companyId','activity','sector','date','preparedBy','blockers','emergency','team','validUntil','authorizer','referenceAr','items'] <> '{}'::jsonb THEN RAISE EXCEPTION 'invalid risk draft' USING ERRCODE='22023'; END IF;
  IF jsonb_array_length(j->'items')>50 THEN RAISE EXCEPTION 'invalid items' USING ERRCODE='22023'; END IF;
 END IF;
 -- Preserve the exact UTF-8 content used for local document fingerprints.
 hash:=encode(sha256(convert_to(raw,'UTF8')),'hex');
 IF found_row AND s.fingerprint=hash AND s.snapshot=raw THEN RETURN result; END IF;
 IF base<>coalesce(s.revision,0) THEN RETURN result||jsonb_build_object('ok',false,'code','DRAFT_CONFLICT'); END IF;
 IF NOT found_row AND (SELECT count(*) FROM auditar_sst.operational_drafts_v1 WHERE company_id=c AND owner_id=a)>=200 THEN RAISE EXCEPTION 'pilot draft limit' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.operational_drafts_v1(company_id,owner_id,kind,draft_id,revision,snapshot,fingerprint) VALUES(c,a,k,d,base+1,raw,hash)
 ON CONFLICT(company_id,owner_id,kind,draft_id) DO UPDATE SET revision=excluded.revision,snapshot=excluded.snapshot,fingerprint=excluded.fingerprint,updated_at=now() RETURNING * INTO s;
 RETURN jsonb_build_object('ok',true,'kind',k,'draftId',d,'revision',s.revision,'snapshot',s.snapshot,'fingerprint',s.fingerprint,'status','draft','authorizesWork',false);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.operational_draft_v1(uuid,text,text,text,bigint,text) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.operational_draft_v1(uuid,text,text,text,bigint,text) TO auditar_sst_api;
