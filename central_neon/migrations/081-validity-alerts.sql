CREATE OR REPLACE FUNCTION auditar_sst.original_deadline_center_v1(c uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; result jsonb;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 WITH f AS (
 SELECT x.id,x.title,x.due_at,x.priority,coalesce(y.responsible,'') responsible FROM auditar_sst.findings x
 JOIN auditar_sst.inspections i ON i.company_id=x.company_id AND i.id=x.inspection_id AND i.status='published'
 LEFT JOIN auditar_sst.finding_action_assignments_v1 y ON y.company_id=x.company_id AND y.finding_id=x.id
 WHERE x.company_id=c AND x.status='open'
 ), items AS (
 SELECT 'action' kind,id,title,(due_at AT TIME ZONE 'America/Fortaleza')::date deadline,priority,responsible,NULL::timestamptz planned_at FROM f
 UNION ALL SELECT 'contract',id,label,ends,NULL::text,''::text,NULL::timestamptz FROM auditar_sst.original_visit_contracts_v1 WHERE company_id=c AND starts<=today+30
 UNION ALL SELECT 'visit',x.id,x.title,(x.ends_at AT TIME ZONE 'America/Fortaleza')::date,NULL::text,coalesce(i.display_name,''),x.starts_at FROM auditar_sst.original_visit_agenda_v1 x LEFT JOIN auditar_sst.identities i ON i.id=x.technician_id WHERE x.company_id=c AND x.status='scheduled'
 UNION ALL SELECT x.kind,x.id,x.title,x.expires_on,NULL::text,x.subject_label,NULL::timestamptz FROM auditar_sst.original_validity_register_v1 x WHERE x.company_id=c AND NOT x.archived
 ), classified AS (
 SELECT *,deadline-today days,CASE WHEN deadline IS NULL THEN 'no_date' WHEN deadline<today THEN 'overdue' WHEN deadline=today THEN 'today' WHEN deadline<=today+7 THEN 'week' WHEN deadline<=today+30 THEN 'month' ELSE 'later' END bucket FROM items
 ), counts AS (SELECT bucket,count(*) n FROM classified GROUP BY bucket),
 ranked AS (SELECT *,row_number() OVER(PARTITION BY bucket ORDER BY deadline NULLS LAST,kind,id) rn FROM classified)
 SELECT jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),'today',today,'counts',coalesce((SELECT jsonb_object_agg(bucket,n) FROM counts),'{}'::jsonb),'items',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY deadline NULLS LAST,kind,id) FROM (SELECT kind,id,title,deadline,priority,responsible,planned_at,days,bucket FROM ranked WHERE rn<=100)q),'[]'::jsonb),'limited',EXISTS(SELECT 1 FROM ranked WHERE rn>100)) INTO result;
 RETURN result;
END $function$;

CREATE OR REPLACE FUNCTION auditar_sst.original_alert_center_v1(c uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); r text; perms jsonb; result jsonb;
BEGIN
 SELECT legacy_role,permissions INTO r,perms FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
 IF r IS NULL OR r NOT IN ('admin','tecnico','cliente') OR (c IS NULL AND r<>'admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF c IS NOT NULL THEN
  PERFORM auditar_sst.original_visible_catalog_v1(c,false);
  IF (r='cliente' AND NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false)) OR (r<>'cliente' AND NOT auditar_sst.staff_access(a,c)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 END IF;
 WITH companies AS (
  SELECT x.id,x.name FROM auditar_sst.companies x WHERE x.active AND (c IS NULL OR x.id=c) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=x.id AND z.archived)
  AND CASE WHEN r='cliente' THEN x.id=c ELSE auditar_sst.staff_access(a,x.id) END
 ), findings AS (
  SELECT f.*,co.name company_name FROM auditar_sst.findings f JOIN companies co ON co.id=f.company_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.status<>'archived'
 ), alerts AS (
  SELECT 'overdue' kind, f.company_id,f.company_name,f.id::text topic,f.title,f.due_at at,1::bigint quantity FROM findings f WHERE f.status='open' AND (f.due_at AT TIME ZONE 'America/Fortaleza')::date < (now() AT TIME ZONE 'America/Fortaleza')::date AND (r<>'cliente' OR perms->'naoConformidades'='true'::jsonb)
  UNION ALL SELECT 'critical',f.company_id,f.company_name,f.id::text,f.title,f.updated_at,1 FROM findings f WHERE f.status IN ('open','awaiting_validation') AND f.priority='critical' AND (r<>'cliente' OR perms->'naoConformidades'='true'::jsonb)
  UNION ALL SELECT 'validation',f.company_id,f.company_name,f.id::text,f.title,k.created_at,1 FROM findings f JOIN auditar_sst.corrections k ON k.company_id=f.company_id AND k.finding_id=f.id AND k.status='pending' WHERE r<>'cliente'
  UNION ALL SELECT 'reviewed',f.company_id,f.company_name,f.id::text,f.title||CASE k.status WHEN 'approved' THEN ' — correção validada' ELSE ' — correção devolvida' END,k.reviewed_at,1 FROM findings f JOIN auditar_sst.corrections k ON k.company_id=f.company_id AND k.finding_id=f.id AND k.status IN ('approved','rejected') WHERE r='cliente' AND k.submitted_by=a AND perms->'acoesCorretivas'='true'::jsonb AND perms->'naoConformidades'='true'::jsonb AND k.reviewed_at>=now()-interval '30 days'
 ), actual AS (
  SELECT * FROM alerts
  UNION ALL SELECT x.kind||'_expiry',co.id,co.name,x.id::text,x.title,(x.expires_on::timestamp AT TIME ZONE 'America/Fortaleza'),1 FROM companies co JOIN auditar_sst.original_validity_register_v1 x ON x.company_id=co.id WHERE r<>'cliente' AND NOT x.archived AND x.expires_on<=(now() AT TIME ZONE 'America/Fortaleza')::date+30
  UNION ALL SELECT 'visit',co.id,co.name,v.id::text,v.title,v.starts_at,1 FROM companies co JOIN auditar_sst.original_visit_agenda_v1 v ON v.company_id=co.id WHERE v.status='scheduled' AND v.starts_at>=now() AND v.starts_at<now()+interval '7 days' AND (r='admin' OR (r='tecnico' AND v.technician_id=a))
  UNION ALL SELECT 'report',co.id,co.name,i.id::text,i.title,i.updated_at,1 FROM companies co JOIN auditar_sst.inspections i ON i.company_id=co.id AND i.status='published' WHERE r='cliente' AND perms->'relatorios'='true'::jsonb AND i.updated_at>=now()-interval '30 days'
  UNION ALL SELECT 'message',co.id,co.name,e.topic_id,coalesce(f.title,'Comunicação geral'),max(e.created_at),count(*) FROM companies co JOIN auditar_sst.treatment_events e ON e.company_id=co.id LEFT JOIN findings f ON f.company_id=e.company_id AND f.id::text=e.topic_id LEFT JOIN auditar_sst.original_conversation_seen_v1 s ON s.company_id=e.company_id AND s.identity_id=a AND s.topic_id=e.topic_id
  WHERE (e.topic_id='GERAL' OR f.id IS NOT NULL) AND e.actor_id<>a AND e.created_at>coalesce(s.seen_at,'-infinity'::timestamptz) AND (CASE WHEN r='cliente' THEN e.actor_role IN ('admin','tecnico') AND perms->'tratativas'='true'::jsonb AND (e.topic_id='GERAL' OR perms->'naoConformidades'='true'::jsonb) ELSE e.actor_role='cliente' END) GROUP BY co.id,co.name,e.topic_id,f.title
 ), identified AS (SELECT *,md5(company_id::text||'|'||kind||'|'||topic||'|'||coalesce(extract(epoch from at)::text,'')||'|'||quantity::text)::uuid notification_id FROM actual),
 ranked AS (SELECT i.*,CASE WHEN i.kind='message' THEN false ELSE EXISTS(SELECT 1 FROM auditar_sst.original_alert_receipts_v1 z WHERE z.identity_id=a AND z.company_id=i.company_id AND z.notification_id=i.notification_id) END AS is_read,row_number() OVER(PARTITION BY i.kind ORDER BY i.at DESC NULLS LAST,i.company_id,i.topic) rn FROM identified i),
 counts AS (SELECT kind,sum(quantity) n FROM actual GROUP BY kind)
 SELECT jsonb_build_object('ok',true,'generatedAt',now(),'counts',coalesce((SELECT jsonb_object_agg(kind,n) FROM counts),'{}'::jsonb),'items',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q.at DESC NULLS LAST) FROM (SELECT kind,company_id AS "companyId",company_name AS "companyName",topic,title,at,quantity,notification_id AS "notificationId",is_read AS "read" FROM ranked WHERE rn<=50)q),'[]'::jsonb),'unreadVisible',(SELECT count(*) FROM ranked WHERE rn<=50 AND NOT is_read),'limited',EXISTS(SELECT 1 FROM ranked WHERE rn>50)) INTO result;
 RETURN result;
END $function$;
