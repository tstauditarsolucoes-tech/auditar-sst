CREATE TABLE IF NOT EXISTS auditar_sst.original_conversation_seen_v1 (
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id), identity_id uuid NOT NULL REFERENCES auditar_sst.identities(id), topic_id text NOT NULL,
 seen_at timestamptz NOT NULL, PRIMARY KEY(company_id,identity_id,topic_id)
);
ALTER TABLE auditar_sst.original_conversation_seen_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.original_conversation_seen_v1 FROM PUBLIC,auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.original_conversation_v1(c uuid,t text,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $f$
DECLARE a uuid:=auditar_sst.actor_id(); r text; result jsonb; stamp timestamptz;
BEGIN
 IF mode IS NULL OR mode NOT IN ('inbox','read','post') THEN RAISE EXCEPTION 'invalid' USING ERRCODE='22023';END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 r:=auditar_sst.treatment_role(c,CASE WHEN mode='inbox' THEN 'GERAL' ELSE t END);
 IF r='cliente' AND NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF r IN ('admin','tecnico') AND NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF mode='inbox' THEN
  WITH topics AS (SELECT 'GERAL'::text id,'Comunicação geral'::text title UNION ALL SELECT f.id::text,f.title FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND (r<>'cliente' OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND permissions->'naoConformidades'='true'::jsonb))),
  counts AS (SELECT e.topic_id,max(e.created_at) latest,count(*) FILTER(WHERE e.actor_id<>a AND CASE WHEN r='cliente' THEN e.actor_role IN ('admin','tecnico') ELSE e.actor_role='cliente' END AND e.created_at>coalesce(s.seen_at,'-infinity'::timestamptz)) unread FROM auditar_sst.treatment_events e LEFT JOIN auditar_sst.original_conversation_seen_v1 s ON s.company_id=e.company_id AND s.identity_id=a AND s.topic_id=e.topic_id WHERE e.company_id=c GROUP BY e.topic_id),
  rows AS (SELECT t.id,t.title,coalesce(k.unread,0) unread,k.latest FROM topics t LEFT JOIN counts k ON k.topic_id=t.id ORDER BY coalesce(k.unread,0) DESC,k.latest DESC NULLS LAST,t.title LIMIT 251)
  SELECT jsonb_build_object('ok',true,'companyId',c,'items',coalesce(jsonb_agg(to_jsonb(rows)),'[]'),'unread',coalesce(sum(unread),0),'limited',count(*)>=251) INTO result FROM rows;
  RETURN result;
 END IF;
 IF mode='post' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['requestId','message'])<>'{}' OR jsonb_typeof(p->'message') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'requestId') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid' USING ERRCODE='22023';END IF;
  PERFORM auditar_sst.treatment_post(c,t,p||jsonb_build_object('type','mensagem'));
 END IF;
 -- Serialize read watermark with the existing posting lock, so concurrent posts cannot be skipped.
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 result:=auditar_sst.treatment_list(c,t);
 SELECT max(created_at) INTO stamp FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t;
 IF stamp IS NOT NULL THEN INSERT INTO auditar_sst.original_conversation_seen_v1 AS s(company_id,identity_id,topic_id,seen_at) VALUES(c,a,t,stamp) ON CONFLICT(company_id,identity_id,topic_id) DO UPDATE SET seen_at=greatest(s.seen_at,excluded.seen_at);END IF;
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION auditar_sst.original_conversation_v1(uuid,text,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_conversation_v1(uuid,text,text,jsonb) TO auditar_sst_api;