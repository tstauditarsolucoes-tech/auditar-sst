CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_portal_v2()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE l auditar_sst.cipa_member_links:=auditar_sst.cipa_member_scope(); md auditar_sst.cipa_mandates_v1%ROWTYPE; profile jsonb; meetings jsonb; actions jsonb; schedules jsonb; obs jsonb; docs jsonb; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=l.company_id AND id=l.mandate_id AND status='active' AND today BETWEEN starts_on AND ends_on;
 IF NOT FOUND THEN RAISE EXCEPTION 'active mandate not mapped' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('userId',l.identity_id,'companyId',l.company_id,'mandateId',l.mandate_id,'memberId',l.id,'fullName',i.display_name,'cipaRole',l.cipa_role,'workerId',NULL,'representation',NULL,'jobTitle',NULL) INTO profile FROM auditar_sst.identities i WHERE i.id=l.identity_id AND i.active;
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
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_portal_v2() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_member_portal_v2() TO auditar_sst_api;
