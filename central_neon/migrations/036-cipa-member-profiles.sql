CREATE TABLE auditar_sst.cipa_member_profiles_v1(
 company_id uuid NOT NULL, mandate_id uuid NOT NULL, member_id uuid NOT NULL,
 worker_id text NOT NULL CHECK(length(worker_id) BETWEEN 1 AND 200),
 representation text NOT NULL CHECK(representation IN ('Empregador','Empregados','Designado')),
 job_title text NOT NULL DEFAULT '' CHECK(length(job_title)<=160),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 confirmed_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 confirmed_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,mandate_id,member_id), UNIQUE(company_id,mandate_id,worker_id),
 FOREIGN KEY(company_id,mandate_id,member_id) REFERENCES auditar_sst.cipa_member_links(company_id,mandate_id,id)
);

CREATE TABLE auditar_sst.cipa_member_profile_events_v1(
 company_id uuid NOT NULL, mandate_id uuid NOT NULL, member_id uuid NOT NULL, revision bigint NOT NULL,
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),snapshot jsonb NOT NULL,recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,mandate_id,member_id,revision),
 FOREIGN KEY(company_id,mandate_id,member_id) REFERENCES auditar_sst.cipa_member_profiles_v1(company_id,mandate_id,member_id)
);

ALTER TABLE auditar_sst.cipa_member_profiles_v1 ENABLE ROW LEVEL SECURITY;

ALTER TABLE auditar_sst.cipa_member_profile_events_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_member_profiles_v1,auditar_sst.cipa_member_profile_events_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_profiles_v1(c uuid,m uuid,mode text,member uuid DEFAULT NULL,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); l auditar_sst.cipa_member_links%ROWTYPE; md auditar_sst.cipa_mandates_v1%ROWTYPE; old auditar_sst.cipa_member_profiles_v1%ROWTYPE; saved auditar_sst.cipa_member_profiles_v1%ROWTYPE; items jsonb; wid text; rep text; job text; b bigint;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='save' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 IF NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.member_id),'[]'::jsonb) INTO items FROM (
   SELECT ml.id AS member_id,i.display_name AS name,ml.cipa_role,ml.starts_on,ml.ends_on,ml.active,
   p.worker_id,p.representation,p.job_title,coalesce(p.revision,0) AS revision,
   (ml.active AND i.active AND p.worker_id IS NOT NULL AND w.record_id IS NOT NULL AND NOT w.deleted AND ml.cipa_role IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado')) AS profile_ready
   FROM auditar_sst.cipa_member_links ml JOIN auditar_sst.identities i ON i.id=ml.identity_id
   LEFT JOIN auditar_sst.cipa_member_profiles_v1 p ON p.company_id=ml.company_id AND p.mandate_id=ml.mandate_id AND p.member_id=ml.id
   LEFT JOIN auditar_sst.device_records w ON w.company_id=ml.company_id AND w.table_name='workers' AND w.record_id=p.worker_id
   WHERE ml.company_id=c AND ml.mandate_id=m ORDER BY i.display_name,ml.id LIMIT 201
  )x;
  IF jsonb_array_length(items)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF mode IS DISTINCT FROM 'save' OR member IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid profile' USING ERRCODE='22023'; END IF;
 IF (p-ARRAY['baseVersion','workerId','representation','jobTitle','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'explicit confirmation required' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 wid:=p->>'workerId'; rep:=p->>'representation';job:=btrim(coalesce(p->>'jobTitle',''));
 IF b>9007199254740990 OR jsonb_typeof(p->'workerId') IS DISTINCT FROM 'string' OR length(wid) NOT BETWEEN 1 AND 200 OR rep IS NULL OR rep NOT IN ('Empregador','Empregados','Designado') OR length(job)>160 THEN RAISE EXCEPTION 'invalid profile fields' USING ERRCODE='22023'; END IF;
 SELECT * INTO l FROM auditar_sst.cipa_member_links WHERE company_id=c AND mandate_id=m AND id=member AND active;
 IF NOT FOUND OR md.status='ended' OR NOT EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=l.identity_id AND active) THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='42501'; END IF;
 IF l.cipa_role NOT IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado') OR (l.cipa_role='Membro designado') IS DISTINCT FROM (rep='Designado') THEN RAISE EXCEPTION 'review role and representation' USING ERRCODE='22023'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='workers' AND record_id=wid AND NOT deleted AND length(btrim(coalesce(payload->>'name','')))>0) THEN RAISE EXCEPTION 'worker unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_member_profiles_v1 WHERE company_id=c AND mandate_id=m AND member_id=member;
 IF old.worker_id=wid AND old.representation=rep AND old.job_title=job THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','confirmed_by']); END IF;
 IF b<>coalesce(old.revision,0) THEN RAISE EXCEPTION 'profile conflict' USING ERRCODE='23514'; END IF;
 -- A changed worker is a new identity mapping; do not silently reassign an existing account.
 IF old.worker_id IS NOT NULL AND old.worker_id<>wid THEN RAISE EXCEPTION 'worker reassignment requires identity review' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.cipa_member_profiles_v1(company_id,mandate_id,member_id,worker_id,representation,job_title,revision,confirmed_by)
 VALUES(c,m,member,wid,rep,job,b+1,a)
 ON CONFLICT(company_id,mandate_id,member_id) DO UPDATE SET representation=excluded.representation,job_title=excluded.job_title,revision=excluded.revision,confirmed_by=a,confirmed_at=now() RETURNING * INTO saved;
 INSERT INTO auditar_sst.cipa_member_profile_events_v1(company_id,mandate_id,member_id,revision,actor_id,snapshot) VALUES(c,m,member,saved.revision,a,to_jsonb(saved));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','confirmed_by']);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_profiles_v1(uuid,uuid,text,uuid,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_member_profiles_v1(uuid,uuid,text,uuid,jsonb) TO auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_portal_v2()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE l auditar_sst.cipa_member_links:=auditar_sst.cipa_member_scope(); md auditar_sst.cipa_mandates_v1%ROWTYPE; profile jsonb; meetings jsonb; actions jsonb; schedules jsonb; obs jsonb; docs jsonb; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=l.company_id AND id=l.mandate_id AND status='active' AND today BETWEEN starts_on AND ends_on;
 IF NOT FOUND THEN RAISE EXCEPTION 'active mandate not mapped' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('userId',l.identity_id,'companyId',l.company_id,'mandateId',l.mandate_id,'memberId',l.id,'fullName',i.display_name,'cipaRole',l.cipa_role,'workerId',p.worker_id,'representation',p.representation,'jobTitle',p.job_title,'profileReady',p.worker_id IS NOT NULL AND l.cipa_role IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado')) INTO profile FROM auditar_sst.identities i LEFT JOIN auditar_sst.cipa_member_profiles_v1 p ON p.company_id=l.company_id AND p.mandate_id=l.mandate_id AND p.member_id=l.id AND EXISTS(SELECT 1 FROM auditar_sst.device_records w WHERE w.company_id=l.company_id AND w.table_name='workers' AND w.record_id=p.worker_id AND NOT w.deleted) WHERE i.id=l.identity_id AND i.active;
 IF profile IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.sort_at,x.id),'[]'::jsonb) INTO meetings FROM (
 SELECT mt.id,mt.starts_at AS sort_at,jsonb_build_object('id',mt.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title',mt.title,'date',mt.starts_at,'endsAt',mt.ends_at,'status',CASE mt.status WHEN 'scheduled' THEN 'Agendada' WHEN 'held' THEN 'Realizada' ELSE 'Cancelada' END,'description',mt.agenda,'format',mt.format,'location',mt.location,'meetUrl',CASE WHEN mt.status='scheduled' THEN mt.meet_url ELSE '' END,'canValidate',auditar_sst.cipa_is_attendance_validator_v1(l.company_id,mt.id,l.identity_id),'revision',mt.revision) AS item
 FROM auditar_sst.cipa_meetings_v1 mt WHERE mt.company_id=l.company_id AND mt.mandate_id=l.mandate_id AND (mt.starts_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on ORDER BY mt.starts_at,mt.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.due_on,x.id),'[]'::jsonb) INTO actions FROM (
 SELECT w.id,w.due_on,jsonb_build_object('id',w.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title',w.title,'description',w.description,'dueDate',w.due_on,'status',w.status,'responsible',w.responsible,'priority',w.priority,'revision',w.revision,'reviewNote',w.review_note,'evidenceNote',w.evidence_note,'overdue',w.due_on<today AND w.status NOT IN ('verified','cancelled')) AS item
 FROM auditar_sst.cipa_work_actions_v1 w WHERE w.company_id=l.company_id AND w.mandate_id=l.mandate_id AND auditar_sst.cipa_is_attendance_validator_v1(l.company_id,w.meeting_id,l.identity_id) ORDER BY w.due_on,w.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.due_on,x.id),'[]'::jsonb) INTO schedules FROM (
 SELECT s.id,s.due_on,jsonb_build_object('id',s.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title','Vistoria: '||s.sector,'description',s.note,'sector',s.sector,'dueDate',s.due_on,'status',CASE s.status WHEN 'scheduled' THEN 'Programada' WHEN 'submitted' THEN 'Relato enviado para análise' ELSE 'Cancelada' END,'revision',s.revision,'observationId',s.observation_id,'overdue',s.status='scheduled' AND s.due_on<today) AS item
 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=l.company_id AND s.mandate_id=l.mandate_id AND s.member_id=l.id ORDER BY s.due_on,s.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.created_at DESC,x.id),'[]'::jsonb) INTO obs FROM (
 SELECT o.id,o.created_at,jsonb_build_object('id',o.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title',o.location,'description',o.detail,'date',o.created_at,'status',o.status,'feedback',o.feedback,'reviewId',o.review_id,'feedbackRead',o.feedback_read,'hasScheduledRecommendation',EXISTS(SELECT 1 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=l.company_id AND s.observation_id=o.id)) AS item
 FROM auditar_sst.cipa_member_observations o WHERE o.company_id=l.company_id AND o.mandate_id=l.mandate_id AND o.member_id=l.id ORDER BY o.created_at DESC,o.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.recorded_at DESC,x.id),'[]'::jsonb) INTO docs FROM (
 SELECT v.meeting_id AS id,v.recorded_at,jsonb_build_object('id',v.meeting_id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title','Ata: '||mt.title,'status',CASE v.status WHEN 'validated' THEN 'Validada' ELSE 'Rascunho' END,'revision',v.revision,'date',v.recorded_at,'visibleToAllMembers',false,'canOpen',true) AS item
 FROM auditar_sst.cipa_minutes_v1 v JOIN auditar_sst.cipa_meetings_v1 mt ON mt.company_id=v.company_id AND mt.id=v.meeting_id WHERE v.company_id=l.company_id AND mt.mandate_id=l.mandate_id AND auditar_sst.cipa_is_attendance_validator_v1(l.company_id,mt.id,l.identity_id) AND v.revision=(SELECT max(z.revision) FROM auditar_sst.cipa_minutes_v1 z WHERE z.company_id=v.company_id AND z.meeting_id=v.meeting_id) ORDER BY v.recorded_at DESC,v.meeting_id LIMIT 201)x;
 IF greatest(jsonb_array_length(meetings),jsonb_array_length(actions),jsonb_array_length(schedules),jsonb_array_length(obs),jsonb_array_length(docs))>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'protocol','cipa-member-v2','profile',profile,'companyName',(SELECT name FROM auditar_sst.companies WHERE id=l.company_id),'mandateTitle',md.title,'meetings',meetings,'actions',actions,'scheduledInspections',schedules,'observations',obs,'documents',docs,'notices','[]'::jsonb,'trainings','[]'::jsonb,'reminders','[]'::jsonb,'partial',true,'memberOnly',true);
END $function$;
