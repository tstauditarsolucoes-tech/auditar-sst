-- QA candidate only. Do not enable SST_TECH_PUBLICATION_STAGE or apply to production.
-- Original data, not an arbitrary browser-supplied snapshot, is the authority.
-- Company lock is the existing synchronization lock. No backfill, no media exposure.
BEGIN;

CREATE FUNCTION auditar_sst.original_publication_time_v1(v text)
RETURNS text LANGUAGE plpgsql STABLE SET search_path TO pg_catalog,auditar_sst AS $fn$
DECLARE t timestamptz;
BEGIN
 IF v IS NULL OR v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,6})?(Z|[+-][0-9]{2}:[0-9]{2})?$' THEN
  RAISE EXCEPTION 'invalid original date' USING ERRCODE='23514';
 END IF;
 -- Original Flutter stores local ISO timestamps without an offset. The
 -- existing company follow-up date filters already use America/Fortaleza.
 IF v ~ '(Z|[+-][0-9]{2}:[0-9]{2})$' THEN t:=v::timestamptz;
 ELSE t:=v::timestamp AT TIME ZONE 'America/Fortaleza'; END IF;
 RETURN to_char(t AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format OR invalid_text_representation THEN
 RAISE EXCEPTION 'invalid original date' USING ERRCODE='23514';
END $fn$;
REVOKE ALL ON FUNCTION auditar_sst.original_publication_time_v1(text) FROM PUBLIC;

-- Read-only, explicit preview. Only the fields in the existing publication
-- contract leave this function, plus the derived NC status for staff review.
-- No source payload, signatures, private media identifiers or paths are returned.
CREATE FUNCTION auditar_sst.original_publication_projection_v1(c uuid, rec text, ver bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $fn$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.device_records%ROWTYPE;
 nc auditar_sst.device_records%ROWTYPE; ans auditar_sst.device_records%ROWTYPE;
 plan auditar_sst.device_records%ROWTYPE; data jsonb; items jsonb:='[]'; states jsonb:='{}';
 title_ text; site_ text; description_ text; recommendation_ text; priority_ text;
 state_ text; due_ text; plan_due text; qty integer:=0;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF rec IS NULL OR length(rec) NOT BETWEEN 1 AND 200 OR rec<>btrim(rec) OR ver IS NULL OR ver<1 THEN RAISE EXCEPTION 'invalid source' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO src FROM auditar_sst.device_records WHERE company_id=c AND table_name='inspections' AND record_id=rec AND NOT deleted;
 IF NOT FOUND OR src.server_version<>ver THEN RAISE EXCEPTION 'source version conflict' USING ERRCODE='23514'; END IF;
 IF src.payload->>'status' IS DISTINCT FROM 'Finalizada' THEN RAISE EXCEPTION 'inspection not finalized' USING ERRCODE='23514'; END IF;
 IF src.payload->>'company_id' IS DISTINCT FROM c::text OR src.payload->>'id' IS DISTINCT FROM rec THEN RAISE EXCEPTION 'source scope mismatch' USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=c AND legacy_id=rec) THEN RAISE EXCEPTION 'inspection already published' USING ERRCODE='23505'; END IF;
 title_:=btrim(src.payload->>'checklist_type'); site_:=btrim(src.payload->>'area');
 IF jsonb_typeof(src.payload->'checklist_type') IS DISTINCT FROM 'string' OR length(title_) NOT BETWEEN 1 AND 500 OR
    jsonb_typeof(src.payload->'area') IS DISTINCT FROM 'string' OR length(site_)>500 OR jsonb_typeof(src.payload->'date') IS DISTINCT FROM 'string'
 THEN RAISE EXCEPTION 'invalid original inspection' USING ERRCODE='23514'; END IF;
 data:=jsonb_build_object('title',title_,'site',site_,'inspectedAt',auditar_sst.original_publication_time_v1(src.payload->>'date'));

 FOR nc IN SELECT * FROM auditar_sst.device_records d WHERE d.company_id=c AND d.table_name='non_conformities' AND NOT d.deleted
  AND coalesce(d.payload->>'inspection_id',d.payload->>'inspectionId','')=rec ORDER BY d.record_id COLLATE "C"
 LOOP
  qty:=qty+1;
  IF qty>100 OR nc.server_version<1 OR length(nc.record_id) NOT BETWEEN 1 AND 200 OR nc.record_id<>btrim(nc.record_id) OR
   nc.payload->>'id' IS DISTINCT FROM nc.record_id OR nc.payload->>'inspection_id' IS DISTINCT FROM rec
  THEN RAISE EXCEPTION 'invalid original finding' USING ERRCODE='23514'; END IF;
  SELECT * INTO ans FROM auditar_sst.device_records WHERE company_id=c AND table_name='answers' AND record_id=nc.payload->>'answer_id' AND NOT deleted;
  IF NOT FOUND OR ans.payload->>'inspection_id' IS DISTINCT FROM rec OR ans.payload->>'id' IS DISTINCT FROM ans.record_id
  THEN RAISE EXCEPTION 'missing original answer' USING ERRCODE='23514'; END IF;
  -- Original checklist question is the stable title used for recurrence;
  -- original NC description and recommendation remain distinct.
  title_:=btrim(ans.payload->>'question_text');
  description_:=btrim(nc.payload->>'description');
  recommendation_:=coalesce(btrim(nc.payload->>'recommendation'),'');
  priority_:=CASE nc.payload->>'classification' WHEN 'Baixa' THEN 'low' WHEN 'Média' THEN 'medium' WHEN 'Alta' THEN 'high' WHEN 'Crítica' THEN 'critical' END;
  state_:=CASE nc.payload->>'status' WHEN 'Pendente' THEN 'open' WHEN 'Em andamento' THEN 'open' WHEN 'Vencida' THEN 'open'
   WHEN 'Aguardando verificação' THEN 'awaiting_validation' WHEN 'Concluída' THEN 'resolved' END;
  IF jsonb_typeof(ans.payload->'question_text') IS DISTINCT FROM 'string' OR length(title_) NOT BETWEEN 1 AND 500 OR
     jsonb_typeof(nc.payload->'description') IS DISTINCT FROM 'string' OR length(description_) NOT BETWEEN 1 AND 12000 OR
     (nc.payload->'recommendation' IS NOT NULL AND jsonb_typeof(nc.payload->'recommendation') NOT IN ('null','string')) OR length(recommendation_)>12000 OR
     priority_ IS NULL OR state_ IS NULL THEN RAISE EXCEPTION 'invalid original finding' USING ERRCODE='23514'; END IF;
  due_:='';
  -- Same semantics as original SQLite next_due_date: earliest open action,
  -- never a completed action or an action in another inspection/company.
  FOR plan IN SELECT * FROM auditar_sst.device_records d WHERE d.company_id=c AND d.table_name='action_plans' AND NOT d.deleted AND d.payload->>'nc_id'=nc.record_id LOOP
   IF plan.payload->>'inspection_id' IS DISTINCT FROM rec OR plan.payload->>'answer_id' IS DISTINCT FROM ans.record_id OR
      plan.payload->>'id' IS DISTINCT FROM plan.record_id OR plan.payload->>'status' IS NULL
   THEN RAISE EXCEPTION 'invalid original action link' USING ERRCODE='23514'; END IF;
   IF plan.payload->>'status'<>'Concluído' AND nullif(plan.payload->>'due_date','') IS NOT NULL THEN
    IF jsonb_typeof(plan.payload->'due_date') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid original date' USING ERRCODE='23514'; END IF;
    plan_due:=auditar_sst.original_publication_time_v1(plan.payload->>'due_date');
    IF due_='' OR plan_due<due_ THEN due_:=plan_due; END IF;
   END IF;
  END LOOP;
  items:=items||jsonb_build_array(jsonb_build_object('recordId',nc.record_id,'serverVersion',nc.server_version,'title',title_,
    'description',description_,'recommendation',recommendation_,'priority',priority_,'dueAt',due_));
  states:=states||jsonb_build_object(nc.record_id,state_);
 END LOOP;
 IF octet_length(data::text)+octet_length(items::text)>470000 THEN RAISE EXCEPTION 'publication too large' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'published',false,'request',jsonb_build_object('recordId',rec,'serverVersion',ver,'inspection',data,'findings',items),'findingStatuses',states);
END $fn$;
REVOKE ALL ON FUNCTION auditar_sst.original_publication_projection_v1(uuid,text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_publication_projection_v1(uuid,text,bigint) TO auditar_sst_api;

-- Existing transport: the reviewed request must exactly match a fresh
-- projection under the same lock. The old endpoint signature/grants remain.
CREATE OR REPLACE FUNCTION auditar_sst.publish_synced_inspection(p_company uuid, p_record text, p_version bigint, p_data jsonb, p_findings jsonb, p_operation uuid, p_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $fn$
DECLARE a uuid:=auditar_sst.actor_id(); prior auditar_sst.sync_operations%ROWTYPE; projected jsonb;
 f jsonb; iid uuid; result jsonb; qty integer:=0;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(p_company) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' OR jsonb_typeof(p_data) IS DISTINCT FROM 'object' OR jsonb_typeof(p_findings) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(p_findings)>100 OR octet_length(p_data::text)+octet_length(p_findings::text)>500000 THEN RAISE EXCEPTION 'invalid publication' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=p_company FOR UPDATE;
 IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(p_company) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,p_company),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=a AND operation_id=p_operation;
 IF FOUND THEN IF prior.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN prior.response; END IF;
 projected:=auditar_sst.original_publication_projection_v1(p_company,p_record,p_version);
 IF projected->'request'->'inspection' IS DISTINCT FROM p_data OR projected->'request'->'findings' IS DISTINCT FROM p_findings
 THEN RAISE EXCEPTION 'publication source changed' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.inspections(company_id,legacy_id,title,site,inspected_at,author_id,status)
 VALUES(p_company,p_record,p_data->>'title',nullif(p_data->>'site',''),(p_data->>'inspectedAt')::timestamptz,a,'published') RETURNING id INTO iid;
 FOR f IN SELECT value FROM jsonb_array_elements(p_findings) LOOP
  INSERT INTO auditar_sst.findings(company_id,inspection_id,legacy_id,title,description,recommendation,priority,due_at,status)
  VALUES(p_company,iid,f->>'recordId',f->>'title',f->>'description',nullif(f->>'recommendation',''),f->>'priority',nullif(f->>'dueAt','')::timestamptz,
    projected->'findingStatuses'->>(f->>'recordId'));
  qty:=qty+1;
 END LOOP;
 result:=jsonb_build_object('ok',true,'inspectionId',iid,'findings',qty,'status','published');
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(p_company,a,'inspection_published','inspection',iid,jsonb_build_object('sourceRecord',p_record,'sourceVersion',p_version,'findings',qty));
 INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(p_company,a,p_operation,p_hash,result);
 RETURN result;
END $fn$;
COMMIT;
