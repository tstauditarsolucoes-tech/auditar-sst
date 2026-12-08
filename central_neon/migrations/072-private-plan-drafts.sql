CREATE TABLE IF NOT EXISTS auditar_sst.original_plan_drafts_v1(company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),finding_id uuid NOT NULL,identity_id uuid NOT NULL REFERENCES auditar_sst.identities(id),kind text NOT NULL CHECK(kind IN ('progress','extension','submit','save','approved','rejected')),fields jsonb NOT NULL,revision bigint NOT NULL,updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),PRIMARY KEY(company_id,finding_id,identity_id,kind),FOREIGN KEY(company_id,finding_id) REFERENCES auditar_sst.findings(company_id,id) ON DELETE CASCADE);
-- statement
ALTER TABLE auditar_sst.original_plan_drafts_v1 ENABLE ROW LEVEL SECURITY;
-- statement
REVOKE ALL ON auditar_sst.original_plan_drafts_v1 FROM PUBLIC,auditar_sst_api;
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_plan_draft_v1(c uuid,f uuid,mode text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $f$
DECLARE a uuid:=auditar_sst.actor_id(); d jsonb; k text:=p->>'kind'; rev bigint; x auditar_sst.original_plan_drafts_v1%ROWTYPE; vals jsonb; n int;
BEGIN
 IF mode IS NULL OR mode NOT IN ('read','write','delete') OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR k IS NULL OR k NOT IN ('progress','extension','submit','save','approved','rejected') OR (p-ARRAY['kind','fields','revision'])<>'{}' THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
 IF mode<>'read' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE; END IF;
 d:=auditar_sst.original_live_plan_v1(c,f,'read',NULL);
 IF d->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 rev:=(d->>'revision')::bigint;
 IF mode='delete' THEN DELETE FROM auditar_sst.original_plan_drafts_v1 WHERE company_id=c AND finding_id=f AND identity_id=a AND kind=k;RETURN '{"ok":true}'::jsonb; END IF;
 IF NOT coalesce((d->>CASE k WHEN 'save' THEN 'canEdit' WHEN 'submit' THEN 'canSubmit' WHEN 'approved' THEN 'canReview' WHEN 'rejected' THEN 'canReview' ELSE 'canProgress' END)::boolean,false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF mode='write' THEN
  vals:=p->'fields';n:=CASE k WHEN 'save' THEN 4 ELSE 1 END;
  IF jsonb_typeof(vals) IS DISTINCT FROM 'array' OR jsonb_array_length(vals)<>n OR octet_length(vals::text)>20000 OR EXISTS(SELECT 1 FROM jsonb_array_elements(vals) v WHERE jsonb_typeof(v)<>'string' OR length(v#>>'{}')>4000) OR p->>'revision' IS DISTINCT FROM rev::text THEN RAISE EXCEPTION 'invalid or stale draft' USING ERRCODE='22023';END IF;
  INSERT INTO auditar_sst.original_plan_drafts_v1(company_id,finding_id,identity_id,kind,fields,revision) VALUES(c,f,a,k,vals,rev) ON CONFLICT(company_id,finding_id,identity_id,kind) DO UPDATE SET fields=excluded.fields,revision=excluded.revision,updated_at=clock_timestamp();
 END IF;
 SELECT * INTO x FROM auditar_sst.original_plan_drafts_v1 WHERE company_id=c AND finding_id=f AND identity_id=a AND kind=k;
 RETURN jsonb_build_object('ok',true,'draft',CASE WHEN x.revision=rev THEN jsonb_build_object('fields',x.fields,'updatedAt',x.updated_at) ELSE NULL END,'stale',coalesce(x.revision<>rev,false));
END $f$;
-- statement
REVOKE ALL ON FUNCTION auditar_sst.original_plan_draft_v1(uuid,uuid,text,jsonb) FROM PUBLIC;
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.original_plan_draft_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;
