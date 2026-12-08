-- Preserve existing per-company staff permissions; permit already-authorized global administrators.
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.company_followup_v1(c uuid, params jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); role_ text:=auditar_sst.company_role(c); staff boolean; can_nc boolean; can_ind boolean; can_reports boolean; from_ date; to_ date; site_ text; priority_ text; status_ text; source_ text; lim int; off_ int; result jsonb;
BEGIN
 staff:=(coalesce(role_ IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) AND auditar_sst.staff_access(a,c);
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
END $function$
;
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.external_report_v1(c uuid, rid uuid, mode text, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); row_ auditar_sst.external_reports_v1%ROWTYPE; raw bytea; h text; fname text; iid uuid; f jsonb; priority text; idx int:=0; fids jsonb:='[]'; result jsonb;
BEGIN
 IF a IS NULL OR NOT (coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) OR NOT auditar_sst.staff_access(a,c) OR mode IS NULL OR mode NOT IN ('list','read','file','upload','publish') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('upload','publish') THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT FOUND OR NOT (coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  -- An already authorized global admin may lack an audit FK reference. An inactive
  -- membership is used only to preserve attribution; it never grants company access.
  IF EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies) THEN
   INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING;
  END IF;
 END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC,x.id),'[]') INTO result FROM (SELECT id,filename,sha256,status,inspection_id,created_at,published_at FROM auditar_sst.external_reports_v1 WHERE company_id=c ORDER BY created_at DESC,id LIMIT 201)x;
  RETURN jsonb_build_object('ok',true,'items',CASE WHEN jsonb_array_length(result)>200 THEN result-200 ELSE result END,'truncated',jsonb_array_length(result)>200);
 END IF;
 IF rid IS NULL THEN RAISE EXCEPTION 'invalid report' USING ERRCODE='22023'; END IF;
 SELECT * INTO row_ FROM auditar_sst.external_reports_v1 WHERE company_id=c AND id=rid;
 IF mode='upload' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['filename','base64'])<>'{}' OR jsonb_typeof(p->'filename') IS DISTINCT FROM 'string' OR length(btrim(p->>'filename')) NOT BETWEEN 5 AND 200 OR p->>'filename' !~* '\.pdf$' OR p->>'filename' ~ '[[:cntrl:]/\\]' OR jsonb_typeof(p->'base64') IS DISTINCT FROM 'string' OR length(p->>'base64') NOT BETWEEN 24 AND 2796204 OR p->>'base64' !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid PDF' USING ERRCODE='22023'; END IF;
  fname:=btrim(p->>'filename');raw:=decode(p->>'base64','base64');h:=encode(sha256(raw),'hex');
  IF octet_length(raw) NOT BETWEEN 16 AND 2097152 OR substring(raw from 1 for 5)<>convert_to('%PDF-','UTF8') OR replace(encode(raw,'base64'),E'\n','')<>p->>'base64' THEN RAISE EXCEPTION 'invalid PDF bytes' USING ERRCODE='22023'; END IF;
  IF row_.id IS NOT NULL THEN
   IF row_.sha256<>h OR row_.filename<>fname THEN RAISE EXCEPTION 'report conflict' USING ERRCODE='23514'; END IF;
  ELSE
   IF EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 WHERE company_id=c AND sha256=h) THEN RAISE EXCEPTION 'duplicate report' USING ERRCODE='23505'; END IF;
   IF (SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.external_reports_v1 WHERE company_id=c)+octet_length(raw)>104857600 THEN RAISE EXCEPTION 'company limit' USING ERRCODE='54000'; END IF;
   INSERT INTO auditar_sst.external_reports_v1(company_id,id,filename,sha256,data,created_by) VALUES(c,rid,fname,h,raw,a) RETURNING * INTO row_;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_report_uploaded','external_report',rid,jsonb_build_object('sha256',h,'bytes',octet_length(raw)));
  END IF;
 END IF;
 IF row_.id IS NULL THEN RAISE EXCEPTION 'report unavailable' USING ERRCODE='P0002'; END IF;
 IF mode='file' THEN RETURN jsonb_build_object('ok',true,'id',rid,'sha256',row_.sha256,'base64',replace(encode(row_.data,'base64'),E'\n','')); END IF;
 IF mode='publish' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>400000 OR (p-ARRAY['sha256','title','site','inspectedAt','findings','reviewedForPrivacy','confirmed'])<>'{}' OR p->>'sha256' IS DISTINCT FROM row_.sha256 OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR p->'reviewedForPrivacy' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'title') IS DISTINCT FROM 'string' OR length(btrim(p->>'title')) NOT BETWEEN 1 AND 500 OR jsonb_typeof(p->'site') IS DISTINCT FROM 'string' OR length(btrim(p->>'site')) NOT BETWEEN 1 AND 500 OR coalesce(p->>'inspectedAt','') !~ '^\d{4}-\d{2}-\d{2}T' OR jsonb_typeof(p->'findings') IS DISTINCT FROM 'array' OR jsonb_array_length(p->'findings') NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'review required' USING ERRCODE='22023'; END IF;
  IF row_.status='published' THEN
   IF row_.review IS DISTINCT FROM p THEN RAISE EXCEPTION 'published report immutable' USING ERRCODE='23514'; END IF;
  ELSE
   INSERT INTO auditar_sst.inspections(company_id,title,site,inspected_at,author_id,status) VALUES(c,btrim(p->>'title'),btrim(p->>'site'),(p->>'inspectedAt')::timestamptz,a,'published') RETURNING id INTO iid;
   FOR f IN SELECT value FROM jsonb_array_elements(p->'findings') LOOP
    priority:=auditar_sst.report_priority_v1(f->>'classification');
    IF jsonb_typeof(f) IS DISTINCT FROM 'object' OR (f-ARRAY['title','description','recommendation','classification','sourcePage','dueAt'])<>'{}' OR priority IS NULL OR jsonb_typeof(f->'title') IS DISTINCT FROM 'string' OR length(btrim(f->>'title')) NOT BETWEEN 1 AND 500 OR jsonb_typeof(f->'description') IS DISTINCT FROM 'string' OR length(btrim(f->>'description')) NOT BETWEEN 1 AND 12000 OR jsonb_typeof(f->'recommendation') IS DISTINCT FROM 'string' OR length(btrim(f->>'recommendation')) NOT BETWEEN 1 AND 12000 OR jsonb_typeof(f->'sourcePage') IS DISTINCT FROM 'number' OR coalesce(f->>'sourcePage','') !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'invalid reviewed finding' USING ERRCODE='22023'; END IF;
    INSERT INTO auditar_sst.findings(company_id,inspection_id,title,description,recommendation,priority,due_at) VALUES(c,iid,btrim(f->>'title'),btrim(f->>'description'),btrim(f->>'recommendation'),priority,nullif(f->>'dueAt','')::timestamptz);
    idx:=idx+1;
   END LOOP;
   UPDATE auditar_sst.external_reports_v1 SET status='published',inspection_id=iid,review=p,published_by=a,published_at=now() WHERE company_id=c AND id=rid RETURNING * INTO row_;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_report_published','inspection',iid,jsonb_build_object('reportId',rid,'sha256',row_.sha256,'findings',idx));
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',rid,'filename',row_.filename,'sha256',row_.sha256,'status',row_.status,'inspectionId',row_.inspection_id,'review',row_.review,'createdAt',row_.created_at,'publishedAt',row_.published_at,'filePrivate',true);
END $function$
;
