-- Logical deletion only: retain record, original last edit, author and archive audit trail.
-- Apply after 20261228-original-panel-management.sql. Never apply on production without approval.
BEGIN;
ALTER TABLE auditar_sst.original_management_records_v1
 ADD COLUMN IF NOT EXISTS archived_at timestamptz,
 ADD COLUMN IF NOT EXISTS archived_by uuid REFERENCES auditar_sst.identities(id);
CREATE OR REPLACE FUNCTION auditar_sst.original_management_record_v1(p_mode text, p_company uuid, p_payload jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE
 uuid_re constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
 a uuid; ids uuid[]; result jsonb; r auditar_sst.original_management_records_v1%ROWTYPE;
 typ text; ttl text; descr text; st text; pri text; due text; due_d date; rid text; expected_at timestamptz;
BEGIN
 IF p_mode IS NULL OR p_mode NOT IN ('read_many','save','request','archive') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;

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
     FROM auditar_sst.original_management_records_v1 m WHERE m.company_id=c.id AND m.archived_at IS NULL) x WHERE x.n<=50)),'{}'::jsonb)
  INTO result FROM auditar_sst.companies c
  WHERE c.id=ANY(coalesce(ids,ARRAY[]::uuid[])) AND c.active
   AND (coalesce(auditar_sst.staff_access(a,c.id),false) OR coalesce(auditar_sst.company_role(c.id) IN ('client','company_admin'),false));
  RETURN jsonb_build_object('ok',true,'records',result);
 END IF;

 IF p_company IS NULL OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_each(p_payload) e WHERE jsonb_typeof(e.value)<>'string') THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 IF p_mode='archive' THEN
  a:=auditar_sst.require_global_admin();
  IF (SELECT count(*) FROM jsonb_object_keys(p_payload))<>3 OR NOT (p_payload ?& ARRAY['id','type','updatedAt'])
   OR (p_payload->>'id') !~ uuid_re OR (p_payload->>'type') NOT IN ('agenda','document','incident','request')
   OR (p_payload->>'updatedAt') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,6})?(Z|[+-]\d{2}:\d{2})$' THEN
   RAISE EXCEPTION 'invalid record' USING ERRCODE='22023';
  END IF;
  BEGIN expected_at:=(p_payload->>'updatedAt')::timestamptz;
  EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN
   RAISE EXCEPTION 'invalid record' USING ERRCODE='22023';
  END;
  PERFORM 1 FROM auditar_sst.companies WHERE id=p_company AND active FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='P0002'; END IF;
  SELECT * INTO r FROM auditar_sst.original_management_records_v1
   WHERE id=(p_payload->>'id')::uuid AND company_id=p_company FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'record unavailable' USING ERRCODE='P0002'; END IF;
  IF r.type<>p_payload->>'type' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
  IF r.updated_at IS DISTINCT FROM expected_at THEN RAISE EXCEPTION 'record changed' USING ERRCODE='23505'; END IF;
  IF r.archived_at IS NOT NULL THEN RETURN jsonb_build_object('ok',true,'id',r.id,'archived',true,'changed',false); END IF;
  UPDATE auditar_sst.original_management_records_v1 SET archived_at=now(),archived_by=a WHERE id=r.id;
  RETURN jsonb_build_object('ok',true,'id',r.id,'archived',true,'changed',true);
 END IF;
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
  SELECT * INTO r FROM auditar_sst.original_management_records_v1 WHERE id=rid::uuid AND company_id=p_company AND archived_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'record unavailable' USING ERRCODE='P0002'; END IF;
  IF r.type<>typ THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
  UPDATE auditar_sst.original_management_records_v1 SET title=ttl,description=descr,status=st,priority=pri,due_date=due_d,updated_by=a,updated_at=now()
  WHERE id=r.id RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id);
END
$function$;

REVOKE ALL ON FUNCTION auditar_sst.original_management_record_v1(text,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_management_record_v1(text,uuid,jsonb) TO auditar_sst_api;
COMMIT;
