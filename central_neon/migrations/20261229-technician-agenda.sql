BEGIN;

-- Technician agenda on the new central, replacing the old agenda_tecnicos_v1
-- transport. Same contract as feature_sources/OperationalAgendaV1.gs (list,
-- create by the ADM, status changes with reasons), plus 'technicians' for the
-- ADM form. The app speaks legacy ids (companies.legacy_id and
-- legacy_user_access.legacy_user_id); rows keep central ids. Owner-only tables;
-- the API runs one checked function. Never touches inspections, NCs, photos or login.
CREATE TABLE IF NOT EXISTS auditar_sst.technician_agenda_v1(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 technician_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 title text NOT NULL CHECK(char_length(title) BETWEEN 4 AND 140),
 description text NOT NULL DEFAULT '' CHECK(char_length(description)<=1800),
 scheduled_at timestamptz NOT NULL,
 due_at timestamptz CHECK(due_at IS NULL OR due_at>=scheduled_at),
 status text NOT NULL DEFAULT 'planned' CHECK(status IN ('planned','in_progress','blocked','done','cancelled')),
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 last_reason text NOT NULL DEFAULT '' CHECK(char_length(last_reason)<=500),
 request_id text NOT NULL CHECK(char_length(request_id) BETWEEN 1 AND 120),
 UNIQUE(created_by,request_id)
);
CREATE INDEX IF NOT EXISTS technician_agenda_v1_company_time ON auditar_sst.technician_agenda_v1(company_id,scheduled_at);
CREATE INDEX IF NOT EXISTS technician_agenda_v1_technician_time ON auditar_sst.technician_agenda_v1(technician_id,scheduled_at);
CREATE TABLE IF NOT EXISTS auditar_sst.technician_agenda_events_v1(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 task_id uuid NOT NULL REFERENCES auditar_sst.technician_agenda_v1(id),
 event_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 action text NOT NULL CHECK(action IN ('create','status')),
 from_status text NOT NULL DEFAULT '',
 to_status text NOT NULL,
 note text NOT NULL DEFAULT '' CHECK(char_length(note)<=500)
);
CREATE INDEX IF NOT EXISTS technician_agenda_events_v1_task ON auditar_sst.technician_agenda_events_v1(task_id,event_at);
REVOKE ALL ON TABLE auditar_sst.technician_agenda_v1, auditar_sst.technician_agenda_events_v1 FROM PUBLIC, auditar_sst_api;
ALTER TABLE auditar_sst.technician_agenda_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE auditar_sst.technician_agenda_events_v1 ENABLE ROW LEVEL SECURITY;

-- One task as the app reads it: legacy ids and ISO times in UTC.
CREATE OR REPLACE FUNCTION auditar_sst.technician_agenda_public_v1(p_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
 SELECT jsonb_build_object('id',t.id::text,
  'companyId',coalesce((SELECT co.legacy_id FROM auditar_sst.companies co WHERE co.id=t.company_id),t.company_id::text),
  'technicianId',coalesce((SELECT l.legacy_user_id FROM auditar_sst.legacy_user_access l WHERE l.identity_id=t.technician_id),''),
  'title',t.title,'description',t.description,
  'scheduledAt',to_char(t.scheduled_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
  'dueAt',coalesce(to_char(t.due_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),''),
  'status',t.status,
  'createdBy',coalesce((SELECT l.legacy_user_id FROM auditar_sst.legacy_user_access l WHERE l.identity_id=t.created_by),''),
  'createdAt',to_char(t.created_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
  'updatedAt',to_char(t.updated_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
  'lastReason',t.last_reason)
 FROM auditar_sst.technician_agenda_v1 t WHERE t.id=p_id
$function$;
REVOKE ALL ON FUNCTION auditar_sst.technician_agenda_public_v1(uuid) FROM PUBLIC;

CREATE OR REPLACE FUNCTION auditar_sst.technician_agenda_v1(op text, p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); adm boolean; c uuid; tech uuid; t auditar_sst.technician_agenda_v1%ROWTYPE;
 rid text; ttl text; descr text; sched timestamptz; due timestamptz; nst text; old_status text; reason text; total integer; list jsonb;
 denied constant jsonb:=jsonb_build_object('ok',false,'code','ACCESS_DENIED','message','Sem permissão para esta agenda.');
 missing constant jsonb:=jsonb_build_object('ok',false,'code','NOT_FOUND','message','Tarefa não encontrada neste acesso.');
 invalid constant jsonb:=jsonb_build_object('ok',false,'code','INVALID_INPUT','message','Preencha empresa, técnico, serviço e data corretamente.');
BEGIN
 SELECT l.legacy_role='admin' INTO adm FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
  WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico');
 IF a IS NULL OR adm IS NULL THEN RETURN denied; END IF;
 IF op IS NULL OR op NOT IN ('list','create','status','technicians') OR p IS NULL OR jsonb_typeof(p)<>'object' THEN
  RETURN jsonb_build_object('ok',false,'code','BAD_ACTION','message','Operação da agenda não autorizada.'); END IF;
 -- A company comes as the app's legacy id (or the central id), never guessed.
 IF jsonb_typeof(p->'companyId')='string' AND btrim(p->>'companyId')<>'' THEN
  SELECT co.id INTO c FROM auditar_sst.companies co WHERE co.active AND (co.legacy_id=p->>'companyId' OR co.id::text=lower(p->>'companyId')) LIMIT 1;
  IF c IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RETURN denied; END IF;
 END IF;

 IF op='technicians' THEN
  IF NOT adm THEN RETURN denied; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.legacy_user_id,'name',i.display_name,'role','tecnico','active',true,'companyIds',x.ids)
    ORDER BY i.display_name,l.legacy_user_id),'[]'::jsonb) INTO list
  FROM auditar_sst.legacy_user_access l JOIN auditar_sst.identities i ON i.id=l.identity_id
  CROSS JOIN LATERAL (SELECT jsonb_agg(co.legacy_id ORDER BY co.legacy_id) AS ids FROM auditar_sst.companies co
   WHERE co.active AND co.legacy_id IS NOT NULL AND coalesce(auditar_sst.staff_access(a,co.id),false) AND coalesce(auditar_sst.staff_access(i.id,co.id),false)) x
  WHERE l.legacy_role='tecnico' AND l.legacy_active AND i.active AND x.ids IS NOT NULL;
  RETURN jsonb_build_object('ok',true,'technicians',list);
 END IF;

 IF op='list' THEN
  WITH visible AS (
   SELECT x.id,x.scheduled_at FROM auditar_sst.technician_agenda_v1 x JOIN auditar_sst.companies co ON co.id=x.company_id AND co.active
   WHERE (adm OR x.technician_id=a) AND (c IS NULL OR x.company_id=c) AND coalesce(auditar_sst.staff_access(a,x.company_id),false)
  ), firsts AS (SELECT * FROM visible ORDER BY scheduled_at,id LIMIT 300)
  SELECT (SELECT count(*) FROM visible),
   coalesce((SELECT jsonb_agg(auditar_sst.technician_agenda_public_v1(f.id) ORDER BY f.scheduled_at,f.id) FROM firsts f),'[]'::jsonb)
  INTO total,list;
  RETURN jsonb_build_object('ok',true,'tasks',list,'truncated',total>300,
   'generatedAt',to_char(clock_timestamp() AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'));
 END IF;

 IF op='create' THEN
  IF NOT adm THEN RETURN denied; END IF;
  IF c IS NULL OR jsonb_typeof(p->'title')<>'string' OR jsonb_typeof(coalesce(p->'description','""'))<>'string'
   OR jsonb_typeof(p->'scheduledAt')<>'string' OR jsonb_typeof(coalesce(p->'dueAt','""'))<>'string' THEN RETURN invalid; END IF;
  ttl:=btrim(p->>'title'); descr:=btrim(coalesce(p->>'description',''));
  BEGIN
   sched:=nullif(btrim(p->>'scheduledAt'),'')::timestamptz;
   due:=nullif(btrim(coalesce(p->>'dueAt','')),'')::timestamptz;
  EXCEPTION WHEN OTHERS THEN RETURN invalid;
  END;
  IF char_length(ttl) NOT BETWEEN 4 AND 140 OR ttl ~ '[[:cntrl:]]' OR char_length(descr)>1800 OR descr ~ '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]'
   OR sched IS NULL OR due<sched THEN RETURN invalid; END IF;
  SELECT i.id INTO tech FROM auditar_sst.legacy_user_access l JOIN auditar_sst.identities i ON i.id=l.identity_id
   WHERE jsonb_typeof(p->'technicianId')='string' AND l.legacy_user_id=p->>'technicianId' AND l.legacy_active AND l.legacy_role='tecnico' AND i.active;
  IF tech IS NULL OR NOT coalesce(auditar_sst.staff_access(tech,c),false) THEN
   RETURN jsonb_build_object('ok',false,'code','INVALID_TECHNICIAN','message','Técnico sem autorização para esta empresa.'); END IF;
  rid:=CASE WHEN jsonb_typeof(p->'requestId')='string' THEN p->>'requestId' ELSE '' END;
  IF char_length(rid) NOT BETWEEN 1 AND 120 THEN
   RETURN jsonb_build_object('ok',false,'code','REQUEST_ID_REQUIRED','message','Solicitação sem identificador; tente de novo.'); END IF;
  INSERT INTO auditar_sst.technician_agenda_v1(company_id,technician_id,title,description,scheduled_at,due_at,created_by,request_id)
   VALUES(c,tech,ttl,descr,sched,due,a,rid) ON CONFLICT (created_by,request_id) DO NOTHING RETURNING * INTO t;
  IF t.id IS NULL THEN
   SELECT * INTO t FROM auditar_sst.technician_agenda_v1 WHERE created_by=a AND request_id=rid;
   IF t.company_id IS DISTINCT FROM c OR t.technician_id IS DISTINCT FROM tech OR t.title IS DISTINCT FROM ttl
    OR t.description IS DISTINCT FROM descr OR t.scheduled_at IS DISTINCT FROM sched OR t.due_at IS DISTINCT FROM due THEN
    RETURN jsonb_build_object('ok',false,'code','IDEMPOTENCY_CONFLICT','message','Identificador de solicitação já usado com dados diferentes.'); END IF;
   RETURN jsonb_build_object('ok',true,'task',auditar_sst.technician_agenda_public_v1(t.id),'idempotent',true);
  END IF;
  INSERT INTO auditar_sst.technician_agenda_events_v1(task_id,actor_id,action,from_status,to_status) VALUES(t.id,a,'create','','planned');
  RETURN jsonb_build_object('ok',true,'task',auditar_sst.technician_agenda_public_v1(t.id));
 END IF;

 -- status: the technician only on their own tasks; any task the ADM reaches.
 IF jsonb_typeof(p->'taskId')<>'string' OR p->>'taskId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RETURN missing; END IF;
 SELECT * INTO t FROM auditar_sst.technician_agenda_v1 WHERE id=(p->>'taskId')::uuid FOR UPDATE;
 IF t.id IS NULL OR (NOT adm AND t.technician_id<>a) OR NOT coalesce(auditar_sst.staff_access(a,t.company_id),false)
  OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies co WHERE co.id=t.company_id AND co.active) THEN RETURN missing; END IF;
 nst:=CASE WHEN jsonb_typeof(p->'status')='string' THEN p->>'status' ELSE '' END;
 IF NOT (nst = ANY(CASE t.status WHEN 'planned' THEN ARRAY['in_progress','blocked','done','cancelled']
   WHEN 'in_progress' THEN ARRAY['blocked','done','cancelled'] WHEN 'blocked' THEN ARRAY['in_progress','done','cancelled']
   ELSE ARRAY[]::text[] END)) OR (nst='cancelled' AND NOT adm) THEN
  RETURN jsonb_build_object('ok',false,'code','INVALID_TRANSITION','message','Esta mudança de situação não é permitida.'); END IF;
 reason:=CASE WHEN jsonb_typeof(p->'reason')='string' THEN btrim(p->>'reason') ELSE '' END;
 IF char_length(reason)>500 OR reason ~ '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]' OR (nst IN ('blocked','done') AND char_length(reason)<5) THEN
  RETURN jsonb_build_object('ok',false,'code','REASON_REQUIRED','message','Informe o motivo ou o resumo do serviço, de 5 a 500 caracteres.'); END IF;
 old_status:=t.status;
 UPDATE auditar_sst.technician_agenda_v1 SET status=nst,last_reason=reason,updated_at=clock_timestamp() WHERE id=t.id;
 INSERT INTO auditar_sst.technician_agenda_events_v1(task_id,actor_id,action,from_status,to_status,note) VALUES(t.id,a,'status',old_status,nst,reason);
 RETURN jsonb_build_object('ok',true,'task',auditar_sst.technician_agenda_public_v1(t.id));
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.technician_agenda_v1(text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.technician_agenda_v1(text,jsonb) TO auditar_sst_api;

COMMIT;
