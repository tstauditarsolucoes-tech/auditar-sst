CREATE OR REPLACE FUNCTION auditar_sst.company_followup_v1(c uuid,params jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); role_ text:=auditar_sst.company_role(c); staff boolean; can_nc boolean; can_ind boolean; can_reports boolean; from_ date; to_ date; site_ text; priority_ text; status_ text; source_ text; lim int; off_ int; result jsonb;
BEGIN
 staff:=coalesce(role_ IN ('technician','auditar_admin'),false) AND auditar_sst.staff_access(a,c);
 SELECT staff OR coalesce(l.permissions->'naoConformidades'='true'::jsonb,false),staff OR coalesce(l.permissions->'indicadores'='true'::jsonb,false),staff OR coalesce(l.permissions->'relatorios'='true'::jsonb,false)
 INTO can_nc,can_ind,can_reports FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND (staff OR (l.legacy_role='cliente' AND role_ IN ('client','company_admin')));
 IF a IS NULL OR NOT coalesce(can_nc,false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(params) IS DISTINCT FROM 'object' OR (params-ARRAY['from','to','site','classification','status','source','limit','offset'])<>'{}'::jsonb OR octet_length(params::text)>4096 THEN RAISE EXCEPTION 'invalid filters' USING ERRCODE='22023'; END IF;
 IF (params?'from' AND coalesce(params->>'from','') !~ '^\d{4}-\d{2}-\d{2}$') OR (params?'to' AND coalesce(params->>'to','') !~ '^\d{4}-\d{2}-\d{2}$') THEN RAISE EXCEPTION 'invalid dates' USING ERRCODE='22023'; END IF;
 to_:=coalesce((params->>'to')::date,(now() AT TIME ZONE 'America/Fortaleza')::date);
 from_:=coalesce((params->>'from')::date,to_-364);
 IF to_<from_ OR to_-from_>730 THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
 site_:=nullif(lower(regexp_replace(btrim(coalesce(params->>'site','')),'[[:space:]]+',' ','g')),'');
 priority_:=auditar_sst.report_priority_v1(params->>'classification');
 status_:=params->>'status';source_:=params->>'source';
 IF length(site_)>500 OR (params?'classification' AND priority_ IS NULL) OR (params?'status' AND coalesce(status_,'') NOT IN ('open','awaiting_validation','resolved','overdue')) OR (params?'source' AND coalesce(source_,'') NOT IN ('inspection','external_report')) OR coalesce(params->>'limit','100') !~ '^[0-9]{1,3}$' OR coalesce(params->>'offset','0') !~ '^[0-9]{1,6}$' THEN RAISE EXCEPTION 'invalid filters' USING ERRCODE='22023'; END IF;
 lim:=coalesce((params->>'limit')::int,100);off_:=coalesce((params->>'offset')::int,0);
 IF lim NOT BETWEEN 1 AND 200 OR off_ NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid page' USING ERRCODE='22023'; END IF;
 WITH base AS MATERIALIZED (
  SELECT f.id,f.inspection_id,f.title,f.description,f.recommendation,f.priority,f.status,f.due_at,f.updated_at,i.site,i.inspected_at,
  lower(regexp_replace(btrim(coalesce(i.site,'')),'[[:space:]]+',' ','g')) site_key,
  lower(regexp_replace(btrim(f.title),'[[:space:]]+',' ','g')) title_key,
  CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i.id AND e.status='published') THEN 'external_report' ELSE 'inspection' END source
  FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
  WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND i.inspected_at >= (from_::timestamp AT TIME ZONE 'America/Fortaleza') AND i.inspected_at < ((to_+1)::timestamp AT TIME ZONE 'America/Fortaleza')
 ), history AS (
  SELECT site_key,title_key,count(DISTINCT inspection_id) visits FROM base WHERE site_key<>'' AND title_key<>'' GROUP BY site_key,title_key HAVING count(DISTINCT inspection_id)>1
 ), selected AS MATERIALIZED (
  SELECT b.*,coalesce(h.visits,0) possible_recurrence_visits FROM base b LEFT JOIN history h USING(site_key,title_key)
  WHERE (site_ IS NULL OR b.site_key=site_) AND (source_ IS NULL OR b.source=source_) AND (priority_ IS NULL OR b.priority=priority_) AND (status_ IS NULL OR b.status=status_ OR (status_='overdue' AND b.status='open' AND b.due_at<now()))
 ), page AS (
  SELECT id,inspection_id,title,description,recommendation,priority,CASE priority WHEN 'critical' THEN 'Imediata' WHEN 'high' THEN 'Alta' WHEN 'medium' THEN 'Média' WHEN 'low' THEN 'Baixa' END classification,status,due_at,updated_at,site,inspected_at,source,possible_recurrence_visits
  FROM selected ORDER BY updated_at DESC,id LIMIT lim OFFSET off_
 )
 SELECT jsonb_build_object('ok',true,'companyId',c,'protocol','company-followup-v1','from',from_,'to',to_,'total',(SELECT count(*) FROM selected),'limit',lim,'offset',off_,
  'items',(SELECT coalesce(jsonb_agg(to_jsonb(page) ORDER BY updated_at DESC,id),'[]') FROM page),
  'summary',CASE WHEN can_ind THEN (SELECT jsonb_build_object('total',count(*),'open',count(*) FILTER(WHERE status='open'),'awaitingValidation',count(*) FILTER(WHERE status='awaiting_validation'),'resolved',count(*) FILTER(WHERE status='resolved'),'overdue',count(*) FILTER(WHERE status='open' AND due_at<now()),'immediate',count(*) FILTER(WHERE priority='critical'),'high',count(*) FILTER(WHERE priority='high'),'medium',count(*) FILTER(WHERE priority='medium'),'low',count(*) FILTER(WHERE priority='low'),'possibleRecurrences',count(*) FILTER(WHERE possible_recurrence_visits>1),'external',count(*) FILTER(WHERE source='external_report')) FROM selected) ELSE NULL END,
  'reportPermission',can_reports,'recurrenceMethod','same normalized title and site, distinct published inspections in selected period; not confirmed') INTO result;
 RETURN result;
END $$;

REVOKE ALL ON FUNCTION auditar_sst.company_followup_v1(uuid,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.company_followup_v1(uuid,jsonb) TO auditar_sst_api;

CREATE INDEX IF NOT EXISTS inspections_followup_date_v1 ON auditar_sst.inspections(company_id,inspected_at,id) WHERE status='published';

CREATE INDEX IF NOT EXISTS findings_followup_parent_v1 ON auditar_sst.findings(company_id,inspection_id) WHERE status<>'archived';

CREATE INDEX IF NOT EXISTS external_reports_followup_parent_v1 ON auditar_sst.external_reports_v1(company_id,inspection_id) WHERE status='published';
