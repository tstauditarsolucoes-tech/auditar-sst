CREATE TABLE IF NOT EXISTS auditar_sst.original_visit_agenda_v1 (
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id), id uuid NOT NULL, contract_id uuid,
 technician_id uuid REFERENCES auditar_sst.identities(id), title text NOT NULL CHECK(length(title) BETWEEN 1 AND 160),
 starts_at timestamptz NOT NULL, ends_at timestamptz NOT NULL CHECK(ends_at>starts_at),
 status text NOT NULL DEFAULT 'scheduled' CHECK(status IN ('scheduled','cancelled','held')),
 notes text NOT NULL DEFAULT '' CHECK(length(notes)<=1000), revision bigint NOT NULL DEFAULT 1,
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id), updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(company_id,id), FOREIGN KEY(company_id,contract_id) REFERENCES auditar_sst.original_visit_contracts_v1(company_id,id)
);

CREATE INDEX IF NOT EXISTS original_visit_agenda_time_v1 ON auditar_sst.original_visit_agenda_v1(company_id,starts_at);

CREATE INDEX IF NOT EXISTS original_visit_agenda_technician_v1 ON auditar_sst.original_visit_agenda_v1(technician_id,starts_at) WHERE status='scheduled';

ALTER TABLE auditar_sst.original_visit_agenda_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.original_visit_agenda_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.original_visit_agenda_v1(c uuid,mode text,p jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
DECLARE a uuid:=auditar_sst.actor_id(); d auditar_sst.original_visit_agenda_v1%ROWTYPE; k uuid; ct uuid; tech uuid; lo timestamptz; hi timestamptz; st text; ttl text; nt text; why text; rev bigint; prior jsonb;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF mode IS NULL OR mode NOT IN ('read','save') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 OR (p-ARRAY['agendaId','revision','contractId','technicianId','title','startsAt','endsAt','status','notes','reason','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR coalesce(p->>'agendaId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR coalesce(p->>'revision','') !~ '^[0-9]{1,15}$' THEN RAISE EXCEPTION 'invalid agenda' USING ERRCODE='22023'; END IF;
  k:=(p->>'agendaId')::uuid;rev:=(p->>'revision')::bigint;ttl:=btrim(coalesce(p->>'title',''));nt:=btrim(coalesce(p->>'notes',''));why:=btrim(coalesce(p->>'reason',''));st:=p->>'status';
  IF length(ttl) NOT BETWEEN 1 AND 160 OR length(nt)>1000 OR length(why) NOT BETWEEN 1 AND 1000 OR st IS NULL OR st NOT IN ('scheduled','cancelled','held') OR coalesce(p->>'startsAt','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?(-03:00|Z)$' OR coalesce(p->>'endsAt','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?(-03:00|Z)$' THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  lo:=(p->>'startsAt')::timestamptz;hi:=(p->>'endsAt')::timestamptz;
  IF hi<=lo OR hi-lo>interval '24 hours' THEN RAISE EXCEPTION 'invalid interval' USING ERRCODE='23514'; END IF;
  IF nullif(p->>'contractId','') IS NOT NULL THEN ct:=(p->>'contractId')::uuid; END IF;
  IF nullif(p->>'technicianId','') IS NOT NULL THEN tech:=(p->>'technicianId')::uuid; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
  SELECT * INTO d FROM auditar_sst.original_visit_agenda_v1 WHERE company_id=c AND id=k;
  IF coalesce(d.revision,0)<>rev THEN RAISE EXCEPTION 'revision conflict' USING ERRCODE='23505'; END IF;
  IF d.id IS NULL AND st<>'scheduled' THEN RAISE EXCEPTION 'new event must be scheduled' USING ERRCODE='23514'; END IF;
  IF st='held' AND hi>now() THEN RAISE EXCEPTION 'future activity' USING ERRCODE='23514'; END IF;
  IF ct IS NOT NULL AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c AND x.id=ct AND (lo AT TIME ZONE 'America/Fortaleza')::date>=x.starts AND (hi AT TIME ZONE 'America/Fortaleza')::date<=x.ends) THEN RAISE EXCEPTION 'invalid contract period' USING ERRCODE='23514'; END IF;
  IF tech IS NOT NULL THEN
   IF NOT auditar_sst.staff_access(tech,c) OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=tech AND l.legacy_active AND l.legacy_role='tecnico') THEN RAISE EXCEPTION 'invalid technician' USING ERRCODE='23514'; END IF;
   PERFORM 1 FROM auditar_sst.identities WHERE id=tech FOR UPDATE;
   IF st='scheduled' AND EXISTS(SELECT 1 FROM auditar_sst.original_visit_agenda_v1 x WHERE x.technician_id=tech AND x.status='scheduled' AND (x.company_id,x.id)<>(c,k) AND tstzrange(x.starts_at,x.ends_at,'[)')&&tstzrange(lo,hi,'[)')) THEN RAISE EXCEPTION 'technician schedule conflict' USING ERRCODE='23505'; END IF;
  END IF;
  prior:=to_jsonb(d);
  INSERT INTO auditar_sst.original_visit_agenda_v1(company_id,id,contract_id,technician_id,title,starts_at,ends_at,status,notes,created_by) VALUES(c,k,ct,tech,ttl,lo,hi,st,nt,a)
  ON CONFLICT(company_id,id) DO UPDATE SET contract_id=excluded.contract_id,technician_id=excluded.technician_id,title=excluded.title,starts_at=excluded.starts_at,ends_at=excluded.ends_at,status=excluded.status,notes=excluded.notes,revision=auditar_sst.original_visit_agenda_v1.revision+1,updated_at=clock_timestamp();
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'visit_agenda_save','visit_agenda',k,jsonb_build_object('reason',why,'before',prior,'after',(SELECT to_jsonb(x) FROM auditar_sst.original_visit_agenda_v1 x WHERE x.company_id=c AND x.id=k)));
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),
 'events',(SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.starts_at),'[]') FROM (SELECT x.*,i.display_name technician_name FROM auditar_sst.original_visit_agenda_v1 x LEFT JOIN auditar_sst.identities i ON i.id=x.technician_id WHERE x.company_id=c ORDER BY x.starts_at DESC LIMIT 300)q),
 'contracts',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'label',x.label,'starts',x.starts,'ends',x.ends) ORDER BY x.starts DESC),'[]') FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c),
 'technicians',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.display_name) ORDER BY i.display_name),'[]') FROM auditar_sst.identities i WHERE auditar_sst.staff_access(i.id,c) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=i.id AND l.legacy_active AND l.legacy_role='tecnico')));
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.original_visit_agenda_v1(uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.original_visit_agenda_v1(uuid,text,jsonb) TO auditar_sst_api;
