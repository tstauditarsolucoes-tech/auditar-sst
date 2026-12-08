CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_portal_reminders_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE d jsonb:=auditar_sst.cipa_member_portal_v2(); c uuid:=(d->'profile'->>'companyId')::uuid; md uuid:=(d->'profile'->>'mandateId')::uuid; l uuid:=(d->'profile'->>'memberId')::uuid; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; result jsonb; total int;
BEGIN
 WITH meetings AS (SELECT x AS j FROM jsonb_array_elements(d->'meetings') x),
 tasks AS (SELECT x AS j FROM jsonb_array_elements(d->'actions') x),
 inspections AS (SELECT x AS j FROM jsonb_array_elements(d->'scheduledInspections') x),
 observations AS (SELECT x AS j FROM jsonb_array_elements(d->'observations') x),
 documents AS (SELECT x AS j FROM jsonb_array_elements(d->'documents') x),
 candidates AS (
  SELECT 'meeting' AS kind,j->>'id' AS source,'Reunião próxima' AS title,j->>'title' AS description,
   ((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date AS due,
   CASE WHEN ((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date=today THEN 1 ELSE 3 END AS urgency
  FROM meetings WHERE j->>'status'='Agendada' AND (j->>'endsAt')::timestamptz>now() AND ((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date BETWEEN today AND today+7
  UNION ALL
  SELECT 'confirm-meeting',j->>'id','Confirmar realização da reunião',j->>'title',((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date,1
  FROM meetings WHERE j->>'status'='Agendada' AND j->'canValidate'='true'::jsonb AND (j->>'endsAt')::timestamptz<=now()
  UNION ALL
  SELECT 'minutes-draft',j->>'id','Concluir presença e ata',j->>'title',((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date,2
  FROM meetings WHERE j->>'status'='Realizada' AND j->'canValidate'='true'::jsonb
  AND NOT EXISTS(SELECT 1 FROM documents x WHERE x.j->>'id'=meetings.j->>'id' AND x.j->>'status'='Validada')
  UNION ALL
  SELECT 'inspection',j->>'id',CASE WHEN (j->>'dueDate')::date<today THEN 'Vistoria atrasada' ELSE 'Vistoria programada' END,j->>'title',(j->>'dueDate')::date,
   CASE WHEN (j->>'dueDate')::date<=today THEN 1 ELSE 3 END
  FROM inspections WHERE j->>'status'='Programada' AND (j->>'dueDate')::date<=today+7
  UNION ALL
  SELECT 'task',j->>'id',CASE WHEN (j->>'dueDate')::date<today THEN 'Tarefa atrasada' ELSE 'Prazo de tarefa próximo' END,j->>'title',(j->>'dueDate')::date,
   CASE WHEN (j->>'dueDate')::date<=today THEN 1 ELSE 3 END
  FROM tasks WHERE j->>'status' IN ('open','in_progress') AND (j->>'dueDate')::date<=today+7
  UNION ALL
  SELECT 'feedback',j->>'id','Nova orientação do técnico',j->>'title',NULL::date,2
  FROM observations WHERE j->>'status'='Orientado' AND j->'feedbackRead'='false'::jsonb AND j->'hasScheduledRecommendation'='true'::jsonb AND nullif(j->>'reviewId','') IS NOT NULL
  UNION ALL
  SELECT 'share-minutes',j->>'id','Ata validada para revisar compartilhamento',j->>'title',NULL::date,4
  FROM documents WHERE j->>'status'='Validada' AND j->'canManageShare'='true'::jsonb AND j->'shared'='false'::jsonb
  AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_minutes_shares_v1 s WHERE s.company_id=c AND s.meeting_id=(j->>'id')::uuid)
  UNION ALL
  SELECT CASE WHEN eligible.present THEN 'sign-minutes' ELSE 'read-minutes' END,j->>'id',
   CASE WHEN eligible.present THEN 'Ata aguardando sua assinatura' ELSE 'Ata aguardando sua ciência' END,j->>'title',NULL::date,2
  FROM documents
  JOIN auditar_sst.cipa_minutes_v1 v ON v.company_id=c AND v.meeting_id=(j->>'id')::uuid AND v.revision=(j->>'revision')::bigint AND v.status='validated'
  CROSS JOIN LATERAL (SELECT EXISTS(SELECT 1 FROM jsonb_array_elements(v.attendance_snapshot->'recorded') r WHERE r->>'member_id'=l::text AND r->>'status'='present') AS present) eligible
  WHERE j->>'status'='Validada' AND j->'shared'='true'::jsonb
  AND ((eligible.present AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_minutes_signatures_v1 s WHERE s.company_id=c AND s.meeting_id=v.meeting_id AND s.minutes_revision=v.revision AND s.member_id=l))
   OR (NOT eligible.present AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_minutes_receipts_v1 s WHERE s.company_id=c AND s.meeting_id=v.meeting_id AND s.minutes_revision=v.revision AND s.member_id=l)))
 ), ranked AS (
 SELECT *,row_number() OVER(ORDER BY urgency,due NULLS LAST,kind,source) AS rank_no FROM candidates
 )
 SELECT count(*)::int,coalesce(jsonb_agg(jsonb_build_object('id',md5('cipa-reminder-v1:'||kind||':'||source)::uuid,'companyId',c,'mandateId',md,'assignedMemberId',l,'title',title,'description',description,'dueDate',due,'status',CASE WHEN due<today THEN 'Atrasado' WHEN due=today THEN 'Hoje' ELSE 'Pendente' END,'kind',kind,'sourceId',source,'urgency',urgency) ORDER BY rank_no) FILTER(WHERE rank_no<=200),'[]'::jsonb) INTO total,result FROM ranked;
 RETURN d||jsonb_build_object('reminders',result,'remindersTotal',total,'remindersTruncated',total>200,'reminderDate',today,'reminderTimeZone','America/Fortaleza','pushConfigured',false);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_portal_reminders_v1() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_member_portal_reminders_v1() TO auditar_sst_api;
