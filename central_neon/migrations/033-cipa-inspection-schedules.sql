CREATE TABLE auditar_sst.cipa_inspection_schedules_v1(
 company_id uuid NOT NULL, mandate_id uuid NOT NULL, id uuid NOT NULL, member_id uuid NOT NULL,
 sector text NOT NULL CHECK(sector IN ('Panificação','Cerâmica','Construção civil','Laticínios','Logística e depósitos','Limpeza urbana','Comércio e escritórios','Organização e circulação','Máquinas e equipamentos','Incêndio e emergência','Ambiente e proteção')),
 due_on date NOT NULL, note text NOT NULL DEFAULT '' CHECK(length(note)<=180),
 status text NOT NULL CHECK(status IN ('scheduled','submitted','cancelled')),
 observation_id uuid UNIQUE REFERENCES auditar_sst.cipa_member_observations(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id),updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,id),
 FOREIGN KEY(company_id,mandate_id) REFERENCES auditar_sst.cipa_mandates_v1(company_id,id),
 FOREIGN KEY(company_id,mandate_id,member_id) REFERENCES auditar_sst.cipa_member_links(company_id,mandate_id,id),
 CHECK((status='submitted')=(observation_id IS NOT NULL))
);

CREATE TABLE auditar_sst.cipa_inspection_schedule_events_v1(
 company_id uuid NOT NULL,schedule_id uuid NOT NULL,revision bigint NOT NULL,
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),snapshot jsonb NOT NULL,recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,schedule_id,revision),
 FOREIGN KEY(company_id,schedule_id) REFERENCES auditar_sst.cipa_inspection_schedules_v1(company_id,id)
);

ALTER TABLE auditar_sst.cipa_inspection_schedules_v1 ENABLE ROW LEVEL SECURITY;

ALTER TABLE auditar_sst.cipa_inspection_schedule_events_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_inspection_schedules_v1,auditar_sst.cipa_inspection_schedule_events_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_inspection_schedules_v1(c uuid,m uuid,mode text,sid uuid DEFAULT NULL,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; l auditar_sst.cipa_member_links%ROWTYPE; md auditar_sst.cipa_mandates_v1%ROWTYPE; old auditar_sst.cipa_inspection_schedules_v1%ROWTYPE; saved auditar_sst.cipa_inspection_schedules_v1%ROWTYPE; obs auditar_sst.cipa_member_observations%ROWTYPE; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; b bigint; member uuid; sector_in text; due date; nt text; loc text; det text; items jsonb;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS DISTINCT FROM 'list' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT staff OR mode='submit' THEN
  l:=auditar_sst.cipa_member_scope();
  IF l.company_id<>c OR l.mandate_id<>m THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.due_on,x.id),'[]'::jsonb) INTO items FROM (
   SELECT s.id,s.member_id,s.sector,s.due_on,s.note,s.status,s.observation_id,s.revision,o.status AS observation_status,
   (s.status='scheduled' AND s.due_on<today) AS overdue
   FROM auditar_sst.cipa_inspection_schedules_v1 s LEFT JOIN auditar_sst.cipa_member_observations o ON o.id=s.observation_id AND o.company_id=s.company_id AND o.mandate_id=s.mandate_id AND o.member_id=s.member_id
   WHERE s.company_id=c AND s.mandate_id=m AND (staff OR s.member_id=l.id) ORDER BY s.due_on,s.id LIMIT 201
  ) x;
  IF jsonb_array_length(items)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF sid IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mode IS NULL OR mode NOT IN ('create','cancel','submit') THEN RAISE EXCEPTION 'invalid schedule' USING ERRCODE='22023'; END IF;
 IF jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 IF b>9007199254740990 THEN RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_inspection_schedules_v1 WHERE company_id=c AND id=sid;
 IF old.id IS NOT NULL AND old.mandate_id<>m THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='create' THEN
  IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF (p-ARRAY['baseVersion','memberId','sector','dueOn','note'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  member:=(p->>'memberId')::uuid; sector_in:=p->>'sector'; nt:=btrim(coalesce(p->>'note',''));
  IF member IS NULL OR sector_in IS NULL OR sector_in NOT IN ('Panificação','Cerâmica','Construção civil','Laticínios','Logística e depósitos','Limpeza urbana','Comércio e escritórios','Organização e circulação','Máquinas e equipamentos','Incêndio e emergência','Ambiente e proteção') OR length(nt)>180 OR coalesce(p->>'dueOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'invalid schedule fields' USING ERRCODE='22023'; END IF;
  due:=(p->>'dueOn')::date;
  IF old.id IS NOT NULL THEN
   IF old.member_id=member AND old.sector=sector_in AND old.due_on=due AND old.note=nt THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514';
  END IF;
  IF b<>0 OR md.status<>'active' OR due<today OR due>today+185 OR due NOT BETWEEN md.starts_on AND md.ends_on THEN RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514'; END IF;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links ml JOIN auditar_sst.identities i ON i.id=ml.identity_id AND i.active WHERE ml.company_id=c AND ml.mandate_id=m AND ml.id=member AND ml.active AND today BETWEEN ml.starts_on AND ml.ends_on AND due BETWEEN ml.starts_on AND ml.ends_on) THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='42501'; END IF;
  IF (SELECT count(*) FROM auditar_sst.cipa_inspection_schedules_v1 WHERE company_id=c AND mandate_id=m)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_inspection_schedules_v1(company_id,mandate_id,id,member_id,sector,due_on,note,status,revision,updated_by) VALUES(c,m,sid,member,sector_in,due,nt,'scheduled',1,a) RETURNING * INTO saved;
 ELSE
  IF old.id IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF mode='cancel' THEN
   IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   IF old.status='cancelled' THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   IF old.status<>'scheduled' OR old.revision<>b THEN RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514'; END IF;
   UPDATE auditar_sst.cipa_inspection_schedules_v1 SET status='cancelled',revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=sid RETURNING * INTO saved;
  ELSE
   IF old.member_id<>l.id THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion','location','detail'])<>'{}'::jsonb OR jsonb_typeof(p->'location') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'detail') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   loc:=btrim(p->>'location');det:=btrim(p->>'detail');
   IF length(loc) NOT BETWEEN 2 AND 120 OR length(det) NOT BETWEEN 8 AND 1200 THEN RAISE EXCEPTION 'invalid report' USING ERRCODE='22023'; END IF;
   IF old.status='submitted' THEN
    SELECT * INTO obs FROM auditar_sst.cipa_member_observations WHERE id=old.observation_id AND company_id=c AND mandate_id=m AND member_id=l.id;
    IF obs.location=loc AND obs.detail=det THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
    RAISE EXCEPTION 'report conflict' USING ERRCODE='23514';
   END IF;
   IF old.status<>'scheduled' OR old.revision<>b OR md.status<>'active' THEN RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514'; END IF;
   -- Independent request UUID; no reuse of unrelated observations.
   INSERT INTO auditar_sst.cipa_member_observations(company_id,mandate_id,member_id,request_id,location,detail) VALUES(c,m,l.id,gen_random_uuid(),loc,det) RETURNING * INTO obs;
   UPDATE auditar_sst.cipa_inspection_schedules_v1 SET status='submitted',observation_id=obs.id,revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=sid RETURNING * INTO saved;
  END IF;
 END IF;
 INSERT INTO auditar_sst.cipa_inspection_schedule_events_v1(company_id,schedule_id,revision,actor_id,snapshot) VALUES(c,sid,saved.revision,a,to_jsonb(saved));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','updated_by']);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_inspection_schedules_v1(uuid,uuid,text,uuid,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_inspection_schedules_v1(uuid,uuid,text,uuid,jsonb) TO auditar_sst_api;
