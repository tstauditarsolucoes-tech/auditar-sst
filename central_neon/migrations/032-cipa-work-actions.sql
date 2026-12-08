CREATE TABLE auditar_sst.cipa_work_actions_v1(
 company_id uuid NOT NULL, mandate_id uuid NOT NULL, id uuid NOT NULL,
 meeting_id uuid NOT NULL, minutes_revision bigint NOT NULL,
 title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 300),
 description text NOT NULL CHECK(length(btrim(description)) BETWEEN 1 AND 6000),
 responsible text NOT NULL CHECK(length(btrim(responsible)) BETWEEN 1 AND 200),
 due_on date NOT NULL, priority text NOT NULL CHECK(priority IN ('low','medium','high','urgent')),
 status text NOT NULL CHECK(status IN ('open','in_progress','review_requested','verified','cancelled')),
 evidence_note text NOT NULL DEFAULT '' CHECK(length(evidence_note)<=4000),
 review_note text NOT NULL DEFAULT '' CHECK(length(review_note)<=4000),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id), updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,id), FOREIGN KEY(company_id,mandate_id) REFERENCES auditar_sst.cipa_mandates_v1(company_id,id),
 FOREIGN KEY(company_id,meeting_id,minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id,meeting_id,revision)
);

CREATE TABLE auditar_sst.cipa_work_action_events_v1(
 company_id uuid NOT NULL, action_id uuid NOT NULL, revision bigint NOT NULL,
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id), event_type text NOT NULL,
 snapshot jsonb NOT NULL, recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,action_id,revision),
 FOREIGN KEY(company_id,action_id) REFERENCES auditar_sst.cipa_work_actions_v1(company_id,id)
);

ALTER TABLE auditar_sst.cipa_work_actions_v1 ENABLE ROW LEVEL SECURITY;

ALTER TABLE auditar_sst.cipa_work_action_events_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_work_actions_v1,auditar_sst.cipa_work_action_events_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_work_actions_v1(c uuid,m uuid,mode text,aid uuid DEFAULT NULL,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; old auditar_sst.cipa_work_actions_v1%ROWTYPE; saved auditar_sst.cipa_work_actions_v1%ROWTYPE; mid uuid; mr bigint; b bigint; ttl text; descr text; resp text; due date; pri text; st text; note text; items jsonb; allowed boolean; event_kind text;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'list' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  IF NOT staff AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_meetings_v1 mt WHERE mt.company_id=c AND mt.mandate_id=m AND auditar_sst.cipa_is_attendance_validator_v1(c,mt.id,a)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.due_on,x.id),'[]'::jsonb) INTO items FROM (
   SELECT id,meeting_id,minutes_revision,title,description,responsible,due_on,priority,status,evidence_note,review_note,revision,
   (due_on<(now() AT TIME ZONE 'America/Fortaleza')::date AND status NOT IN ('verified','cancelled')) AS overdue
   FROM auditar_sst.cipa_work_actions_v1 WHERE company_id=c AND mandate_id=m AND (staff OR auditar_sst.cipa_is_attendance_validator_v1(c,meeting_id,a)) ORDER BY due_on,id LIMIT 201
  ) x;
  IF jsonb_array_length(items)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF aid IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mode NOT IN ('create','progress','review') THEN RAISE EXCEPTION 'invalid action' USING ERRCODE='22023'; END IF;
 IF jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 IF b>9007199254740990 THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_work_actions_v1 WHERE company_id=c AND id=aid;
 IF old.id IS NOT NULL AND old.mandate_id<>m THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='create' THEN
  IF (p-ARRAY['baseVersion','meetingId','minutesRevision','title','description','responsible','dueOn','priority'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  IF jsonb_typeof(p->'minutesRevision') IS DISTINCT FROM 'number' OR coalesce(p->>'minutesRevision','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid minutes version' USING ERRCODE='22023'; END IF;
  mid:=(p->>'meetingId')::uuid; mr:=(p->>'minutesRevision')::bigint;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_meetings_v1 mt JOIN auditar_sst.cipa_minutes_v1 ata ON ata.company_id=mt.company_id AND ata.meeting_id=mt.id WHERE mt.company_id=c AND mt.mandate_id=m AND mt.id=mid AND ata.revision=mr AND ata.status='validated') THEN RAISE EXCEPTION 'validated minutes required' USING ERRCODE='23514'; END IF;
  IF NOT staff AND NOT auditar_sst.cipa_is_attendance_validator_v1(c,mid,a) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  ttl:=btrim(p->>'title'); descr:=btrim(p->>'description'); resp:=btrim(p->>'responsible'); pri:=p->>'priority';
  IF ttl IS NULL OR length(ttl) NOT BETWEEN 1 AND 300 OR descr IS NULL OR length(descr) NOT BETWEEN 1 AND 6000 OR resp IS NULL OR length(resp) NOT BETWEEN 1 AND 200 OR pri IS NULL OR pri NOT IN ('low','medium','high','urgent') OR coalesce(p->>'dueOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'invalid action fields' USING ERRCODE='22023'; END IF;
  due:=(p->>'dueOn')::date;
  IF old.id IS NOT NULL THEN
   IF old.meeting_id=mid AND old.minutes_revision=mr AND old.title=ttl AND old.description=descr AND old.responsible=resp AND old.due_on=due AND old.priority=pri THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   RAISE EXCEPTION 'action exists' USING ERRCODE='23514';
  END IF;
  IF b<>0 OR (SELECT count(*) FROM auditar_sst.cipa_work_actions_v1 WHERE company_id=c AND mandate_id=m)>=200 THEN RAISE EXCEPTION 'conflict or limit' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_work_actions_v1(company_id,mandate_id,id,meeting_id,minutes_revision,title,description,responsible,due_on,priority,status,revision,updated_by)
  VALUES(c,m,aid,mid,mr,ttl,descr,resp,due,pri,'open',1,a) RETURNING * INTO saved;
  event_kind:='created';
 ELSE
  IF old.id IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF mode='progress' THEN
   IF NOT auditar_sst.cipa_is_attendance_validator_v1(c,old.meeting_id,a) THEN RAISE EXCEPTION 'designated member required' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion','status','evidenceNote'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   st:=p->>'status'; note:=btrim(coalesce(p->>'evidenceNote',''));
   IF st IS NULL OR st NOT IN ('in_progress','review_requested') OR length(note)>4000 OR (st='review_requested' AND note='') THEN RAISE EXCEPTION 'invalid progress' USING ERRCODE='22023'; END IF;
   IF old.status=st AND old.evidence_note=note THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   IF old.revision<>b OR old.status NOT IN ('open','in_progress') THEN RAISE EXCEPTION 'action conflict' USING ERRCODE='23514'; END IF;
   UPDATE auditar_sst.cipa_work_actions_v1 SET status=st,evidence_note=note,revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=aid RETURNING * INTO saved;
   event_kind:='member_progress';
  ELSE
   IF NOT staff THEN RAISE EXCEPTION 'technical review required' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion','decision','reviewNote'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   st:=CASE p->>'decision' WHEN 'verify' THEN 'verified' WHEN 'return' THEN 'in_progress' WHEN 'cancel' THEN 'cancelled' ELSE NULL END;
   note:=btrim(coalesce(p->>'reviewNote',''));
   IF st IS NULL OR length(note) NOT BETWEEN 1 AND 4000 THEN RAISE EXCEPTION 'review reason required' USING ERRCODE='22023'; END IF;
   IF old.status=st AND old.review_note=note AND old.revision=b+1 THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   IF old.revision<>b OR old.status IN ('verified','cancelled') OR (st<>'cancelled' AND old.status<>'review_requested') THEN RAISE EXCEPTION 'review conflict' USING ERRCODE='23514'; END IF;
   UPDATE auditar_sst.cipa_work_actions_v1 SET status=st,review_note=note,revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=aid RETURNING * INTO saved;
   event_kind:='technical_review';
  END IF;
 END IF;
 INSERT INTO auditar_sst.cipa_work_action_events_v1(company_id,action_id,revision,actor_id,event_type,snapshot)
 VALUES(c,aid,saved.revision,a,event_kind,to_jsonb(saved));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','updated_by']);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_work_actions_v1(uuid,uuid,text,uuid,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_work_actions_v1(uuid,uuid,text,uuid,jsonb) TO auditar_sst_api;
