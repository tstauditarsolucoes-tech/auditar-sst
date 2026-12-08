CREATE TABLE auditar_sst.finding_action_assignments_v1(
 company_id uuid NOT NULL,
 finding_id uuid NOT NULL,
 responsible text NOT NULL CHECK(length(btrim(responsible)) BETWEEN 1 AND 120),
 action_text text NOT NULL CHECK(length(btrim(action_text)) BETWEEN 1 AND 2000),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,finding_id),
 FOREIGN KEY(company_id,finding_id) REFERENCES auditar_sst.findings(company_id,id)
);

ALTER TABLE auditar_sst.finding_action_assignments_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.finding_action_assignments_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.finding_action_v1(c uuid,fid uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(c); staff boolean; client boolean; f auditar_sst.findings%ROWTYPE; row_ auditar_sst.finding_action_assignments_v1%ROWTYPE; prior jsonb; hist jsonb; op uuid; h text; old_op auditar_sst.sync_operations%ROWTYPE; due date; result jsonb; reason_ text; resp text; act text;
BEGIN
 staff:=coalesce(r IN ('technician','auditar_admin'),false) AND auditar_sst.staff_access(a,c);
 client:=coalesce(r IN ('client','company_admin'),false) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente' AND permissions->'naoConformidades'='true'::jsonb AND permissions->'acoesCorretivas'='true'::jsonb);
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('read','save') OR (NOT staff AND NOT(client AND mode='read')) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
  IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 END IF;
 SELECT x.* INTO f FROM auditar_sst.findings x JOIN auditar_sst.inspections i ON i.company_id=x.company_id AND i.id=x.inspection_id WHERE x.company_id=c AND x.id=fid AND x.status<>'archived' AND i.status='published' FOR UPDATE OF x;
 IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002';END IF;
 SELECT * INTO row_ FROM auditar_sst.finding_action_assignments_v1 WHERE company_id=c AND finding_id=fid;
 IF mode='save' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 OR (p-ARRAY['operationId','baseRevision','responsible','action','dueDate','reason','confirmed'])<>'{}' OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'baseRevision') IS DISTINCT FROM 'number' OR coalesce(p->>'baseRevision','') !~ '^[1-9][0-9]{0,15}$' OR jsonb_typeof(p->'responsible') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'action') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'reason') IS DISTINCT FROM 'string' OR coalesce(p->>'dueDate','') !~ '^\d{4}-\d{2}-\d{2}$' OR coalesce(p->>'operationId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid action' USING ERRCODE='22023';END IF;
  resp:=btrim(p->>'responsible');act:=btrim(p->>'action');reason_:=btrim(p->>'reason');due:=(p->>'dueDate')::date;op:=(p->>'operationId')::uuid;
  IF length(resp) NOT BETWEEN 1 AND 120 OR length(act) NOT BETWEEN 1 AND 2000 OR length(reason_) NOT BETWEEN 5 AND 500 OR due<'1990-01-01'::date OR due>'2100-12-31'::date THEN RAISE EXCEPTION 'invalid action fields' USING ERRCODE='22023';END IF;
  h:=encode(sha256(convert_to(jsonb_build_array('finding_action_v1',fid,p)::text,'UTF8')),'hex');
  PERFORM pg_advisory_xact_lock(hashtextextended(c::text||':'||a::text||':'||op::text,0));
  SELECT * INTO old_op FROM auditar_sst.sync_operations WHERE company_id=c AND actor_id=a AND operation_id=op;
  IF FOUND THEN
   IF old_op.request_hash<>h THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505';END IF;
   RETURN old_op.response;
  END IF;
  IF f.status<>'open' OR f.revision<>(p->>'baseRevision')::bigint THEN RAISE EXCEPTION 'finding changed or closed' USING ERRCODE='23514';END IF;
  prior:=jsonb_build_object('responsible',row_.responsible,'action',row_.action_text,'dueAt',f.due_at,'revision',f.revision);
  INSERT INTO auditar_sst.finding_action_assignments_v1(company_id,finding_id,responsible,action_text,updated_by) VALUES(c,fid,resp,act,a)
  ON CONFLICT(company_id,finding_id) DO UPDATE SET responsible=excluded.responsible,action_text=excluded.action_text,updated_by=a,updated_at=now() RETURNING * INTO row_;
  UPDATE auditar_sst.findings SET due_at=((due+1)::timestamp AT TIME ZONE 'America/Fortaleza')-interval '1 millisecond',revision=revision+1,updated_at=now() WHERE company_id=c AND id=fid RETURNING * INTO f;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'finding_action_updated','finding',fid,jsonb_build_object('previous',prior,'responsible',resp,'action',act,'dueDate',due,'reason',reason_,'revision',f.revision));
 END IF;
 SELECT coalesce(jsonb_agg(x ORDER BY x->>'at' DESC),'[]') INTO hist FROM (
 SELECT jsonb_build_object('at',e.created_at,'responsible',e.metadata->>'responsible','action',e.metadata->>'action','dueDate',e.metadata->>'dueDate','reason',e.metadata->>'reason','revision',e.metadata->'revision') x FROM auditar_sst.audit_events e WHERE e.company_id=c AND e.entity_type='finding' AND e.entity_id=fid AND e.event_type='finding_action_updated' ORDER BY e.created_at DESC LIMIT 30)y;
 result:=jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'revision',f.revision,'status',f.status,'canEdit',staff AND f.status='open','responsible',row_.responsible,'action',row_.action_text,'recommendation',f.recommendation,'dueAt',f.due_at,'history',hist);
 IF mode='save' THEN INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(c,a,op,h,result);END IF;
 RETURN result;
END $$;

REVOKE ALL ON FUNCTION auditar_sst.finding_action_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.finding_action_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;
