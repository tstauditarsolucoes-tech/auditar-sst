-- Original panel: management records (agenda, documents, incidents and
-- client requests) and the treatment inbox. Records are written by a global
-- admin; a client of the company may only open a request. Reads and the inbox
-- follow the existing company access rules.
BEGIN;

CREATE TABLE IF NOT EXISTS auditar_sst.original_management_records_v1(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 type text NOT NULL,
 title text NOT NULL,
 description text NOT NULL DEFAULT '',
 status text NOT NULL DEFAULT 'aberto',
 priority text NOT NULL DEFAULT '',
 due_date date,
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT original_management_records_v1_type CHECK (type IN ('agenda','document','incident','request')),
 CONSTRAINT original_management_records_v1_title CHECK (title=btrim(title) AND length(title) BETWEEN 1 AND 200),
 CONSTRAINT original_management_records_v1_description CHECK (length(description)<=4000),
 CONSTRAINT original_management_records_v1_status CHECK (status=btrim(status) AND length(status) BETWEEN 1 AND 60),
 CONSTRAINT original_management_records_v1_priority CHECK (priority IN ('','baixa','media','alta','normal'))
);
CREATE INDEX IF NOT EXISTS original_management_records_v1_company ON auditar_sst.original_management_records_v1(company_id,type,updated_at DESC);
REVOKE ALL ON auditar_sst.original_management_records_v1 FROM PUBLIC;

-- Modes: read_many (payload: array of company ids), save (global admin),
-- request (a client of p_company).
CREATE OR REPLACE FUNCTION auditar_sst.original_management_record_v1(p_mode text, p_company uuid, p_payload jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE
 uuid_re constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
 a uuid; ids uuid[]; result jsonb; r auditar_sst.original_management_records_v1%ROWTYPE;
 typ text; ttl text; descr text; st text; pri text; due text; due_d date; rid text;
BEGIN
 IF p_mode IS NULL OR p_mode NOT IN ('read_many','save','request') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;

 IF p_mode='read_many' THEN
  a:=auditar_sst.actor_id();
  IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF p_company IS NOT NULL OR jsonb_typeof(p_payload) IS DISTINCT FROM 'array' OR jsonb_array_length(p_payload)>500
   OR EXISTS(SELECT 1 FROM jsonb_array_elements(p_payload) e WHERE jsonb_typeof(e)<>'string' OR (e#>>'{}') !~ uuid_re) THEN
   RAISE EXCEPTION 'invalid companies' USING ERRCODE='22023';
  END IF;
  SELECT array_agg(DISTINCT (e#>>'{}')::uuid) INTO ids FROM jsonb_array_elements(p_payload) e;
  SELECT coalesce(jsonb_object_agg(c.id::text,(
    SELECT jsonb_build_object(
     'agenda',coalesce(jsonb_agg(x.item ORDER BY x.updated_at DESC,x.id) FILTER (WHERE x.type='agenda'),'[]'::jsonb),
     'documents',coalesce(jsonb_agg(x.item ORDER BY x.updated_at DESC,x.id) FILTER (WHERE x.type='document'),'[]'::jsonb),
     'incidents',coalesce(jsonb_agg(x.item ORDER BY x.updated_at DESC,x.id) FILTER (WHERE x.type='incident'),'[]'::jsonb),
     'requests',coalesce(jsonb_agg(x.item ORDER BY x.updated_at DESC,x.id) FILTER (WHERE x.type='request'),'[]'::jsonb))
    FROM (SELECT m.id,m.type,m.updated_at,jsonb_build_object('id',m.id,'type',m.type,'title',m.title,'description',m.description,'status',m.status,
      'priority',m.priority,'dueDate',coalesce(to_char(m.due_date,'YYYY-MM-DD'),''),'createdAt',m.created_at,'updatedAt',m.updated_at) item,
      row_number() OVER (PARTITION BY m.type ORDER BY m.updated_at DESC,m.id) n
     FROM auditar_sst.original_management_records_v1 m WHERE m.company_id=c.id) x WHERE x.n<=50)),'{}'::jsonb)
  INTO result FROM auditar_sst.companies c
  WHERE c.id=ANY(coalesce(ids,ARRAY[]::uuid[])) AND c.active
   AND (coalesce(auditar_sst.staff_access(a,c.id),false) OR coalesce(auditar_sst.company_role(c.id) IN ('client','company_admin'),false));
  RETURN jsonb_build_object('ok',true,'records',result);
 END IF;

 IF p_company IS NULL OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_payload) e WHERE jsonb_typeof(e.value)<>'string') THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 ttl:=btrim(coalesce(p_payload->>'title',''));descr:=btrim(coalesce(p_payload->>'description',''));pri:=coalesce(p_payload->>'priority','');
 IF length(ttl) NOT BETWEEN 1 AND 200 OR ttl ~ '[[:cntrl:]]' OR length(descr)>4000 THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;

 IF p_mode='request' THEN
  a:=auditar_sst.actor_id();
  IF (SELECT count(*) FROM jsonb_object_keys(p_payload))<>3 OR NOT (p_payload ?& ARRAY['title','description','priority']) OR pri NOT IN ('normal','alta') THEN
   RAISE EXCEPTION 'invalid record' USING ERRCODE='22023';
  END IF;
  IF a IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente')
   OR coalesce(auditar_sst.company_role(p_company) IN ('client','company_admin'),false) IS NOT TRUE THEN
   RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=p_company FOR UPDATE;
  IF (SELECT count(*) FROM auditar_sst.original_management_records_v1 WHERE company_id=p_company AND type='request' AND created_by=a AND created_at>now()-interval '1 day')>=20 THEN
   RAISE EXCEPTION 'request limit' USING ERRCODE='23514';
  END IF;
  INSERT INTO auditar_sst.original_management_records_v1(company_id,type,title,description,status,priority,created_by,updated_by)
  VALUES(p_company,'request',ttl,descr,'aberto',pri,a,a) RETURNING * INTO r;
  RETURN jsonb_build_object('ok',true,'id',r.id);
 END IF;

 -- save
 a:=auditar_sst.require_global_admin();
 IF (SELECT count(*) FROM jsonb_object_keys(p_payload))<>7 OR NOT (p_payload ?& ARRAY['id','type','title','description','status','priority','dueDate']) THEN
  RAISE EXCEPTION 'invalid record' USING ERRCODE='22023';
 END IF;
 rid:=p_payload->>'id';typ:=p_payload->>'type';st:=btrim(p_payload->>'status');due:=p_payload->>'dueDate';
 IF st='' THEN st:='aberto'; END IF;
 IF (rid<>'' AND rid !~ uuid_re) OR typ NOT IN ('agenda','document','incident','request') OR length(st)>60 OR st ~ '[[:cntrl:]]'
  OR pri NOT IN ('','baixa','media','alta','normal') OR (due<>'' AND due !~ '^\d{4}-\d{2}-\d{2}$') THEN
  RAISE EXCEPTION 'invalid record' USING ERRCODE='22023';
 END IF;
 IF due<>'' THEN
  BEGIN due_d:=to_date(due,'YYYY-MM-DD'); EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END;
  IF to_char(due_d,'YYYY-MM-DD')<>due THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=p_company AND active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='P0002'; END IF;
 IF rid='' THEN
  INSERT INTO auditar_sst.original_management_records_v1(company_id,type,title,description,status,priority,due_date,created_by,updated_by)
  VALUES(p_company,typ,ttl,descr,st,pri,due_d,a,a) RETURNING * INTO r;
 ELSE
  SELECT * INTO r FROM auditar_sst.original_management_records_v1 WHERE id=rid::uuid AND company_id=p_company FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'record unavailable' USING ERRCODE='P0002'; END IF;
  IF r.type<>typ THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
  UPDATE auditar_sst.original_management_records_v1 SET title=ttl,description=descr,status=st,priority=pri,due_date=due_d,updated_by=a,updated_at=now()
  WHERE id=r.id RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id);
END
$function$;

-- Treatment inbox: one line per conversation with events, newest first.
CREATE OR REPLACE FUNCTION auditar_sst.treatment_inbox_v1(c uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE r text:=auditar_sst.treatment_role(c,'GERAL'); all_topics boolean; threads jsonb;
BEGIN
 all_topics:=r<>'cliente' OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND permissions->'naoConformidades'='true'::jsonb);
 WITH topics AS (
  SELECT 'GERAL'::text id,'Comunicação geral'::text title
  UNION ALL
  SELECT f.id::text,f.title FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
  WHERE all_topics AND f.company_id=c AND f.status<>'archived' AND i.status='published'
 ), last AS (
  SELECT DISTINCT ON (e.topic_id) e.topic_id,e.actor_role,e.event->>'type' typ,e.created_at
  FROM auditar_sst.treatment_events e JOIN topics t ON t.id=e.topic_id WHERE e.company_id=c
  ORDER BY e.topic_id,e.created_at DESC,e.request_id DESC
 ), due AS (
  SELECT DISTINCT ON (e.topic_id) e.topic_id,e.event->>'dueDate' due_date
  FROM auditar_sst.treatment_events e JOIN topics t ON t.id=e.topic_id
  WHERE e.company_id=c AND coalesce(e.event->>'dueDate','') ~ '^\d{4}-\d{2}-\d{2}$'
  ORDER BY e.topic_id,e.created_at DESC,e.request_id DESC
 ), rows AS (
  SELECT t.id,t.title,l.created_at,coalesce(d.due_date,'') due_date,
   CASE WHEN l.typ='eficacia_confirmada' THEN 'closed' WHEN l.actor_role='cliente' THEN 'auditar' ELSE 'client' END state,
   l.typ<>'eficacia_confirmada' AND d.due_date IS NOT NULL AND d.due_date<to_char(current_date,'YYYY-MM-DD') overdue
  FROM topics t JOIN last l ON l.topic_id=t.id LEFT JOIN due d ON d.topic_id=t.id
 )
 SELECT jsonb_build_object(
   'threads',coalesce((SELECT jsonb_agg(jsonb_build_object('topicId',x.id,'title',x.title,'lastAt',x.created_at,'dueDate',x.due_date,
     'status',CASE x.state WHEN 'closed' THEN 'Concluído' WHEN 'auditar' THEN 'Aguardando Auditar' ELSE 'Aguardando cliente' END||CASE WHEN x.overdue THEN ' • prazo vencido' ELSE '' END)
     ORDER BY x.created_at DESC,x.id) FROM (SELECT * FROM rows ORDER BY created_at DESC,id LIMIT 100) x),'[]'::jsonb),
   'summary',jsonb_build_object('awaitingAuditar',(SELECT count(*) FROM rows WHERE state='auditar'),'awaitingClient',(SELECT count(*) FROM rows WHERE state='client'),
     'overdue',(SELECT count(*) FROM rows WHERE overdue)))
 INTO threads;
 RETURN jsonb_build_object('ok',true,'companyId',c)||threads;
END
$function$;

REVOKE ALL ON FUNCTION auditar_sst.original_management_record_v1(text,uuid,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.treatment_inbox_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_management_record_v1(text,uuid,jsonb) TO auditar_sst_api;
GRANT EXECUTE ON FUNCTION auditar_sst.treatment_inbox_v1(uuid) TO auditar_sst_api;

COMMIT;
