CREATE TABLE auditar_sst.cipa_minutes_shares_v1(
 company_id uuid NOT NULL, meeting_id uuid NOT NULL, minutes_revision bigint NOT NULL,
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 shared boolean NOT NULL, changed_by uuid NOT NULL REFERENCES auditar_sst.identities(id), changed_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,meeting_id),
 FOREIGN KEY(company_id,meeting_id,minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id,meeting_id,revision)
);

CREATE TABLE auditar_sst.cipa_minutes_share_events_v1(
 company_id uuid NOT NULL,meeting_id uuid NOT NULL,revision bigint NOT NULL,minutes_revision bigint NOT NULL,
 shared boolean NOT NULL,actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,meeting_id,revision),
 FOREIGN KEY(company_id,meeting_id) REFERENCES auditar_sst.cipa_minutes_shares_v1(company_id,meeting_id)
);

ALTER TABLE auditar_sst.cipa_minutes_shares_v1 ENABLE ROW LEVEL SECURITY;

ALTER TABLE auditar_sst.cipa_minutes_share_events_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_minutes_shares_v1,auditar_sst.cipa_minutes_share_events_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_minutes_shared_for_v1(c uuid, m uuid, a uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
 SELECT EXISTS(
 SELECT 1 FROM auditar_sst.cipa_minutes_shares_v1 s
 JOIN auditar_sst.cipa_minutes_v1 v ON v.company_id=s.company_id AND v.meeting_id=s.meeting_id AND v.revision=s.minutes_revision AND v.status='validated'
 JOIN auditar_sst.cipa_meetings_v1 mt ON mt.company_id=s.company_id AND mt.id=s.meeting_id
 JOIN auditar_sst.cipa_mandates_v1 md ON md.company_id=mt.company_id AND md.id=mt.mandate_id AND md.status='active'
 JOIN auditar_sst.cipa_member_links l ON l.company_id=mt.company_id AND l.mandate_id=mt.mandate_id AND l.identity_id=a AND l.active
 JOIN auditar_sst.identities i ON i.id=a AND i.active JOIN auditar_sst.companies co ON co.id=c AND co.active
 WHERE s.company_id=c AND s.meeting_id=m AND s.shared
 AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on
 AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN md.starts_on AND md.ends_on
 AND (mt.starts_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(v.attendance_snapshot->'roster') r WHERE r->>'member_id'=l.id::text)
 )
$function$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_shared_for_v1(uuid,uuid,uuid) FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_minutes_publication_v1(c uuid, m uuid, mode text, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; validator boolean; v auditar_sst.cipa_minutes_v1%ROWTYPE; mt auditar_sst.cipa_meetings_v1%ROWTYPE; old auditar_sst.cipa_minutes_shares_v1%ROWTYPE; saved auditar_sst.cipa_minutes_shares_v1%ROWTYPE; b bigint; want boolean; roster jsonb;
BEGIN
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('read','share') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='share' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 validator:=auditar_sst.cipa_is_attendance_validator_v1(c,m,a);
 IF NOT staff AND NOT validator AND (mode<>'read' OR NOT auditar_sst.cipa_minutes_shared_for_v1(c,m,a)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO mt FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND id=m;
 SELECT * INTO v FROM auditar_sst.cipa_minutes_v1 WHERE company_id=c AND meeting_id=m AND status='validated' ORDER BY revision DESC LIMIT 1;
 IF v.revision IS NULL THEN RAISE EXCEPTION 'validated minutes required' USING ERRCODE='23514'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_minutes_shares_v1 WHERE company_id=c AND meeting_id=m;
 IF mode='share' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['baseVersion','shared','confirmedPrivacyReview'])<>'{}'::jsonb OR jsonb_typeof(p->'shared') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid publication' USING ERRCODE='22023'; END IF;
  b:=(p->>'baseVersion')::bigint;want:=(p->>'shared')::boolean;
  IF b>9007199254740990 OR (want AND p->'confirmedPrivacyReview' IS DISTINCT FROM 'true'::jsonb) THEN RAISE EXCEPTION 'privacy review required' USING ERRCODE='22023'; END IF;
  IF want AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_mandates_v1 md WHERE md.company_id=c AND md.id=mt.mandate_id AND md.status='active' AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN md.starts_on AND md.ends_on) THEN RAISE EXCEPTION 'mandate not active' USING ERRCODE='23514'; END IF;
  IF old.revision IS NOT NULL AND old.shared=want AND old.minutes_revision=v.revision THEN RETURN jsonb_build_object('ok',true,'shared',old.shared,'shareRevision',old.revision); END IF;
  IF b<>coalesce(old.revision,0) THEN RAISE EXCEPTION 'publication conflict' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_minutes_shares_v1(company_id,meeting_id,minutes_revision,revision,shared,changed_by) VALUES(c,m,v.revision,b+1,want,a)
  ON CONFLICT(company_id,meeting_id) DO UPDATE SET minutes_revision=excluded.minutes_revision,revision=excluded.revision,shared=excluded.shared,changed_by=a,changed_at=now() RETURNING * INTO saved;
  INSERT INTO auditar_sst.cipa_minutes_share_events_v1(company_id,meeting_id,revision,minutes_revision,shared,actor_id) VALUES(c,m,saved.revision,v.revision,want,a);
  RETURN jsonb_build_object('ok',true,'shared',want,'shareRevision',saved.revision);
 END IF;
 -- Never disclose attendance justification text, identity IDs or private Meet URL in a shared copy.
 SELECT coalesce(jsonb_agg(jsonb_build_object('name',r->>'member_name','role',r->>'member_role','status',r->>'status','participation',r->>'participation') ORDER BY r->>'member_name',r->>'member_id'),'[]'::jsonb) INTO roster FROM jsonb_array_elements(v.attendance_snapshot->'recorded') r;
 RETURN jsonb_build_object('ok',true,'companyId',c,'meetingId',m,'mandateId',mt.mandate_id,'companyName',(SELECT name FROM auditar_sst.companies WHERE id=c),'mandateTitle',(SELECT title FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=mt.mandate_id),'title',v.attendance_snapshot->'meeting'->>'title','startsAt',v.attendance_snapshot->'meeting'->>'starts_at','endsAt',v.attendance_snapshot->'meeting'->>'ends_at','format',v.attendance_snapshot->'meeting'->>'format','kind',v.attendance_snapshot->'meeting'->>'kind','content',v.content,'revision',v.revision,'validatedBy',v.author_name,'validatedAt',v.recorded_at,'attendanceFingerprint',v.attendance_fingerprint,'participants',roster,'shared',coalesce(old.shared,false),'shareRevision',coalesce(old.revision,0),'canManageShare',staff OR validator,'certifiedSignature',false,'attendanceNotesOmitted',true);
END $function$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_publication_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_minutes_publication_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;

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
 SELECT v.meeting_id AS id,v.recorded_at,jsonb_build_object('id',v.meeting_id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title','Ata: '||mt.title,'status',CASE v.status WHEN 'validated' THEN 'Validada' ELSE 'Rascunho' END,'revision',v.revision,'date',v.recorded_at,'visibleToAllMembers',false,'canOpen',true,'shared',auditar_sst.cipa_minutes_shared_for_v1(l.company_id,mt.id,l.identity_id),'canManageShare',auditar_sst.cipa_is_attendance_validator_v1(l.company_id,mt.id,l.identity_id),'canExport',v.status='validated') AS item
 FROM auditar_sst.cipa_minutes_v1 v JOIN auditar_sst.cipa_meetings_v1 mt ON mt.company_id=v.company_id AND mt.id=v.meeting_id WHERE v.company_id=l.company_id AND mt.mandate_id=l.mandate_id AND (auditar_sst.cipa_is_attendance_validator_v1(l.company_id,mt.id,l.identity_id) OR (v.status='validated' AND auditar_sst.cipa_minutes_shared_for_v1(l.company_id,mt.id,l.identity_id))) AND v.revision=(SELECT max(z.revision) FROM auditar_sst.cipa_minutes_v1 z WHERE z.company_id=v.company_id AND z.meeting_id=v.meeting_id) ORDER BY v.recorded_at DESC,v.meeting_id LIMIT 201)x;
 IF greatest(jsonb_array_length(meetings),jsonb_array_length(actions),jsonb_array_length(schedules),jsonb_array_length(obs),jsonb_array_length(docs))>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'protocol','cipa-member-v2','profile',profile,'companyName',(SELECT name FROM auditar_sst.companies WHERE id=l.company_id),'mandateTitle',md.title,'meetings',meetings,'actions',actions,'scheduledInspections',schedules,'observations',obs,'documents',docs,'notices','[]'::jsonb,'trainings','[]'::jsonb,'reminders','[]'::jsonb,'partial',true,'memberOnly',true);
END $function$;
