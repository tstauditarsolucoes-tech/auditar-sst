CREATE TABLE IF NOT EXISTS auditar_sst.original_visit_contracts_v1(company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),id uuid NOT NULL DEFAULT gen_random_uuid(),label text NOT NULL CHECK(length(label) BETWEEN 1 AND 160),starts date NOT NULL,ends date NOT NULL CHECK(ends>=starts),target int NOT NULL CHECK(target BETWEEN 1 AND 1000),revision bigint NOT NULL DEFAULT 1,updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),PRIMARY KEY(company_id,id));
-- statement
CREATE TABLE IF NOT EXISTS auditar_sst.original_contract_visits_v1(company_id uuid NOT NULL,contract_id uuid NOT NULL,inspection_id uuid NOT NULL,confirmed_by uuid NOT NULL REFERENCES auditar_sst.identities(id),confirmed_at timestamptz NOT NULL DEFAULT clock_timestamp(),PRIMARY KEY(company_id,inspection_id),FOREIGN KEY(company_id,contract_id) REFERENCES auditar_sst.original_visit_contracts_v1(company_id,id),FOREIGN KEY(company_id,inspection_id) REFERENCES auditar_sst.inspections(company_id,id));
-- statement
ALTER TABLE auditar_sst.original_visit_contracts_v1 ENABLE ROW LEVEL SECURITY;
-- statement
ALTER TABLE auditar_sst.original_contract_visits_v1 ENABLE ROW LEVEL SECURITY;
-- statement
REVOKE ALL ON auditar_sst.original_visit_contracts_v1,auditar_sst.original_contract_visits_v1 FROM PUBLIC,auditar_sst_api;
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_visit_contract_v1(c uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $f$
DECLARE a uuid:=auditar_sst.actor_id(); d auditar_sst.original_visit_contracts_v1%ROWTYPE; k uuid; i uuid; lo date; hi date; n int; result jsonb; prior jsonb; why text; rev bigint;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF mode IS NULL OR mode NOT IN ('read','save','link','unlink') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023';END IF;
 IF mode<>'read' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR coalesce(p->>'contractId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR coalesce(p->>'revision','') !~ '^[0-9]{1,15}$' OR length(btrim(coalesce(p->>'reason',''))) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'invalid mutation' USING ERRCODE='22023'; END IF;
  k:=(p->>'contractId')::uuid;rev:=(p->>'revision')::bigint;why:=btrim(p->>'reason');
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
  SELECT * INTO d FROM auditar_sst.original_visit_contracts_v1 WHERE company_id=c AND id=k;
  IF coalesce(d.revision,0)<>rev THEN RAISE EXCEPTION 'revision conflict' USING ERRCODE='23505';END IF;
  IF mode='save' THEN
   IF (p-ARRAY['contractId','revision','label','starts','ends','target','reason','confirmed'])<>'{}' OR length(btrim(coalesce(p->>'label',''))) NOT BETWEEN 1 AND 160 OR coalesce(p->>'starts','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' OR coalesce(p->>'ends','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' OR coalesce(p->>'target','') !~ '^[0-9]{1,4}$' THEN RAISE EXCEPTION 'invalid contract' USING ERRCODE='22023';END IF;
   lo:=(p->>'starts')::date;hi:=(p->>'ends')::date;n:=(p->>'target')::int;
   IF hi<lo OR n NOT BETWEEN 1 AND 1000 OR EXISTS(SELECT 1 FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c AND x.id<>k AND daterange(x.starts,x.ends,'[]')&&daterange(lo,hi,'[]')) OR EXISTS(SELECT 1 FROM auditar_sst.original_contract_visits_v1 l JOIN auditar_sst.inspections v ON v.company_id=l.company_id AND v.id=l.inspection_id WHERE l.company_id=c AND l.contract_id=k AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date NOT BETWEEN lo AND hi) THEN RAISE EXCEPTION 'overlap or invalid period' USING ERRCODE='23514';END IF;
   prior:=to_jsonb(d);
   INSERT INTO auditar_sst.original_visit_contracts_v1(company_id,id,label,starts,ends,target) VALUES(c,k,btrim(p->>'label'),lo,hi,n) ON CONFLICT(company_id,id) DO UPDATE SET label=excluded.label,starts=excluded.starts,ends=excluded.ends,target=excluded.target,revision=auditar_sst.original_visit_contracts_v1.revision+1,updated_at=clock_timestamp();
  ELSE
   IF d.id IS NULL OR (p-ARRAY['contractId','revision','inspectionId','reason','confirmed'])<>'{}' OR coalesce(p->>'inspectionId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023'; END IF;
   i:=(p->>'inspectionId')::uuid;
   IF mode='link' THEN
    IF NOT EXISTS(SELECT 1 FROM auditar_sst.inspections v WHERE v.company_id=c AND v.id=i AND v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN d.starts AND d.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published')) THEN RAISE EXCEPTION 'ineligible inspection' USING ERRCODE='23514';END IF;
    INSERT INTO auditar_sst.original_contract_visits_v1(company_id,contract_id,inspection_id,confirmed_by) VALUES(c,k,i,a);
   ELSE
    DELETE FROM auditar_sst.original_contract_visits_v1 WHERE company_id=c AND contract_id=k AND inspection_id=i;
    IF NOT FOUND THEN RAISE EXCEPTION 'not linked' USING ERRCODE='P0002';END IF;
   END IF;
   UPDATE auditar_sst.original_visit_contracts_v1 SET revision=revision+1,updated_at=clock_timestamp() WHERE company_id=c AND id=k;
  END IF;
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'visit_contract_'||mode,'visit_contract',k,jsonb_build_object('reason',why,'before',prior,'inspectionId',i,'after',(SELECT to_jsonb(x) FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c AND x.id=k)));
 END IF;
 WITH contracts AS (
 SELECT x.*, (SELECT count(*) FROM auditar_sst.original_contract_visits_v1 l JOIN auditar_sst.inspections v ON v.company_id=l.company_id AND v.id=l.inspection_id WHERE l.company_id=c AND l.contract_id=x.id AND v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN x.starts AND x.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published')) completed,
 (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.at DESC),'[]') FROM (SELECT v.id,v.title,v.site,v.inspected_at at,l.confirmed_at,v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN x.starts AND x.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published') eligible FROM auditar_sst.original_contract_visits_v1 l JOIN auditar_sst.inspections v ON v.company_id=l.company_id AND v.id=l.inspection_id WHERE l.company_id=c AND l.contract_id=x.id ORDER BY v.inspected_at DESC LIMIT 200)q) visits,
 (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.at DESC),'[]') FROM (SELECT v.id,v.title,v.site,v.inspected_at at FROM auditar_sst.inspections v WHERE v.company_id=c AND v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN x.starts AND x.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_contract_visits_v1 l WHERE l.company_id=c AND l.inspection_id=v.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published') ORDER BY v.inspected_at DESC LIMIT 200)q) candidates
 FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c ORDER BY x.starts DESC LIMIT 30
 )
 SELECT jsonb_build_object('ok',true,'companyId',c,'contracts',coalesce(jsonb_agg(to_jsonb(contracts) ORDER BY starts DESC),'[]'),'generatedAt',now()) INTO result FROM contracts;
 RETURN result;
END $f$;
-- statement
REVOKE ALL ON FUNCTION auditar_sst.original_visit_contract_v1(uuid,text,jsonb) FROM PUBLIC;
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.original_visit_contract_v1(uuid,text,jsonb) TO auditar_sst_api;
