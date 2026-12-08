CREATE OR REPLACE FUNCTION auditar_sst.original_deadline_center_v1(c uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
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
 ), classified AS (
 SELECT *,deadline-today days,CASE WHEN deadline IS NULL THEN 'no_date' WHEN deadline<today THEN 'overdue' WHEN deadline=today THEN 'today' WHEN deadline<=today+7 THEN 'week' WHEN deadline<=today+30 THEN 'month' ELSE 'later' END bucket FROM items
 ), counts AS (SELECT bucket,count(*) n FROM classified GROUP BY bucket),
 ranked AS (SELECT *,row_number() OVER(PARTITION BY bucket ORDER BY deadline NULLS LAST,kind,id) rn FROM classified)
 SELECT jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),'today',today,'counts',coalesce((SELECT jsonb_object_agg(bucket,n) FROM counts),'{}'::jsonb),'items',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY deadline NULLS LAST,kind,id) FROM (SELECT kind,id,title,deadline,priority,responsible,planned_at,days,bucket FROM ranked WHERE rn<=100)q),'[]'::jsonb),'limited',EXISTS(SELECT 1 FROM ranked WHERE rn>100)) INTO result;
 RETURN result;
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.original_deadline_center_v1(uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.original_deadline_center_v1(uuid) TO auditar_sst_api;
