CREATE TABLE IF NOT EXISTS auditar_sst.cipa_mandates_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 id uuid NOT NULL, establishment_key text NOT NULL CHECK(length(establishment_key) BETWEEN 1 AND 120),
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 300),
 starts_on date NOT NULL, ends_on date NOT NULL CHECK(ends_on>=starts_on),
 status text NOT NULL CHECK(status IN ('planned','active','ended')),
 election_id uuid REFERENCES auditar_sst.cipa_ballot_elections(id),
 notes text NOT NULL DEFAULT '' CHECK(length(notes)<=4000),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id), updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,id)
);

CREATE UNIQUE INDEX IF NOT EXISTS cipa_mandates_active_establishment_v1 ON auditar_sst.cipa_mandates_v1(company_id,establishment_key) WHERE status='active';

ALTER TABLE auditar_sst.cipa_mandates_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_mandates_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_mandates_v1(c uuid,mode text,mid uuid DEFAULT NULL,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); old auditar_sst.cipa_mandates_v1%ROWTYPE; saved auditar_sst.cipa_mandates_v1%ROWTYPE; items jsonb; base bigint; st text; title_in text; est text; sd date; ed date; eid uuid; nt text;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.starts_on DESC,x.id),'[]'::jsonb) INTO items FROM
   (SELECT id,establishment_key,title,starts_on,ends_on,status,election_id,notes,revision FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c ORDER BY starts_on DESC,id LIMIT 200) x;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF mode IS DISTINCT FROM 'save' OR mid IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['baseVersion','establishmentKey','title','startsOn','endsOn','status','electionId','notes'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid mandate' USING ERRCODE='22023'; END IF;
 IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 base:=(p->>'baseVersion')::bigint;
 IF base>9007199254740990 THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 title_in:=btrim(p->>'title'); est:=btrim(p->>'establishmentKey'); st:=p->>'status'; nt:=coalesce(p->>'notes','');
 IF title_in IS NULL OR length(title_in) NOT BETWEEN 1 AND 300 OR est IS NULL OR length(est) NOT BETWEEN 1 AND 120 OR st IS NULL OR st NOT IN ('planned','active','ended') OR length(nt)>4000 THEN RAISE EXCEPTION 'invalid mandate fields' USING ERRCODE='22023'; END IF;
 IF coalesce(p->>'startsOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR coalesce(p->>'endsOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'invalid dates' USING ERRCODE='22023'; END IF;
 sd:=(p->>'startsOn')::date; ed:=(p->>'endsOn')::date;
 IF ed<sd THEN RAISE EXCEPTION 'invalid dates' USING ERRCODE='22023'; END IF;
 eid:=nullif(p->>'electionId','')::uuid;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF eid IS NOT NULL AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_ballot_elections WHERE id=eid AND company_id=c) THEN RAISE EXCEPTION 'election scope' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=mid;
 IF FOUND THEN
  IF old.establishment_key=est AND old.title=title_in AND old.starts_on=sd AND old.ends_on=ed AND old.status=st AND old.election_id IS NOT DISTINCT FROM eid AND old.notes=nt THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by','updated_at']); END IF;
  IF old.revision<>base THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23514'; END IF;
  IF old.status='ended' OR old.establishment_key<>est OR (old.status='active' AND st='planned') THEN RAISE EXCEPTION 'invalid transition' USING ERRCODE='23514'; END IF;
 ELSE
  IF base<>0 THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23514'; END IF;
  IF (SELECT count(*) FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 END IF;
 INSERT INTO auditar_sst.cipa_mandates_v1(company_id,id,establishment_key,title,starts_on,ends_on,status,election_id,notes,revision,updated_by) VALUES(c,mid,est,title_in,sd,ed,st,eid,nt,base+1,a)
 ON CONFLICT(company_id,id) DO UPDATE SET title=excluded.title,starts_on=excluded.starts_on,ends_on=excluded.ends_on,status=excluded.status,election_id=excluded.election_id,notes=excluded.notes,revision=excluded.revision,updated_by=a,updated_at=now() RETURNING * INTO saved;
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'cipa_mandate_saved','cipa_mandate',mid,jsonb_build_object('revision',saved.revision,'status',st));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','updated_by','updated_at']);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_mandates_v1(uuid,text,uuid,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_mandates_v1(uuid,text,uuid,jsonb) TO auditar_sst_api;
