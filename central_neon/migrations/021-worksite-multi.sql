-- Homologation only. Additive, legacy follow-up preserved.
CREATE TABLE IF NOT EXISTS auditar_sst.worksite_followup_multi_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 worksite_id text NOT NULL CHECK(worksite_id ~ '^[A-Za-z0-9_-]{1,120}$'),
 revision bigint NOT NULL CHECK(revision>0),
 record jsonb NOT NULL CHECK(jsonb_typeof(record)='object'),
 updated_at timestamptz NOT NULL DEFAULT now(),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 PRIMARY KEY(company_id,worksite_id)
);
ALTER TABLE auditar_sst.worksite_followup_multi_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.worksite_followup_multi_v1 FROM PUBLIC,auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.worksite_multi_v1(c uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); mode text:=p->>'mode'; w text:=p->>'worksiteId'; rec jsonb:=p->'record'; old auditar_sst.worksite_followup_multi_v1%ROWTYPE; base bigint; result jsonb; lim int; cursor_id text;
BEGIN
 IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  IF coalesce(p->>'limit','50') !~ '^[0-9]{1,3}$' OR coalesce(p->>'after','') !~ '^[A-Za-z0-9_-]{0,120}$' THEN RAISE EXCEPTION 'invalid pagination' USING ERRCODE='22023'; END IF;
  lim:=coalesce((p->>'limit')::int,50);cursor_id:=coalesce(p->>'after','');
  IF lim NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'invalid limit' USING ERRCODE='22023'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."worksiteId" COLLATE "C"),'[]') INTO result FROM
   (SELECT d.record_id AS "worksiteId",d.payload->>'name' AS name,coalesce(f.revision,0) AS version,
     f.record->>'phase' AS phase,f.record->>'status' AS status,f.record->'progress' AS progress
    FROM auditar_sst.device_records d LEFT JOIN auditar_sst.worksite_followup_multi_v1 f ON f.company_id=d.company_id AND f.worksite_id=d.record_id
    WHERE d.company_id=c AND d.table_name='worksites' AND NOT d.deleted AND d.record_id ~ '^[A-Za-z0-9_-]{1,120}$'
      AND d.record_id COLLATE "C">cursor_id COLLATE "C" ORDER BY d.record_id COLLATE "C" LIMIT lim+1)x;
  RETURN jsonb_build_object('ok',true,'companyId',c,'items',CASE WHEN jsonb_array_length(result)>lim THEN result-lim ELSE result END,
   'nextCursor',CASE WHEN jsonb_array_length(result)>lim THEN result->(lim-1)->>'worksiteId' ELSE NULL END,
   'legacyPreserved',true);
 END IF;
 IF mode IS NULL OR mode NOT IN ('read','save') OR w IS NULL OR w !~ '^[A-Za-z0-9_-]{1,120}$' THEN RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='worksites' AND record_id=w AND NOT deleted) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 SELECT * INTO old FROM auditar_sst.worksite_followup_multi_v1 WHERE company_id=c AND worksite_id=w;
 result:=jsonb_build_object('ok',true,'companyId',c,'worksiteId',w,'version',coalesce(old.revision,0),'record',old.record,'updatedAt',old.updated_at);
 IF mode='read' THEN RETURN result; END IF;
 IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' OR jsonb_typeof(rec) IS DISTINCT FROM 'object' OR octet_length(rec::text)>84000
 OR coalesce(rec->>'phase','') NOT IN ('Planejamento','Fundação','Estrutura','Alvenaria','Instalações','Acabamento','Entrega','Outros')
 OR coalesce(rec->>'status','') NOT IN ('Não iniciada','Em andamento','Pausada','Concluída')
 OR coalesce(rec->>'progress','') !~ '^[0-9]{1,3}$' OR (rec->>'progress')::int>100
 OR jsonb_typeof(rec->'log') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(rec->'log')>80 THEN RAISE EXCEPTION 'invalid log' USING ERRCODE='22023'; END IF;
 base:=(p->>'baseVersion')::bigint;
 IF base<>coalesce(old.revision,0) THEN RETURN result||jsonb_build_object('ok',false,'code','WORKSITE_CONFLICT'); END IF;
 INSERT INTO auditar_sst.worksite_followup_multi_v1(company_id,worksite_id,revision,record,updated_by) VALUES(c,w,base+1,rec,a)
 ON CONFLICT(company_id,worksite_id) DO UPDATE SET revision=excluded.revision,record=excluded.record,updated_by=excluded.updated_by,updated_at=now() RETURNING * INTO old;
 RETURN jsonb_build_object('ok',true,'companyId',c,'worksiteId',w,'version',old.revision,'record',old.record,'updatedAt',old.updated_at);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.worksite_multi_v1(uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.worksite_multi_v1(uuid,jsonb) TO auditar_sst_api;
