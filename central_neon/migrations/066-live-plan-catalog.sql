-- Display live progress and assignment in existing catalog; retain source recommendation.
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.legacy_portal_catalog(p_company uuid DEFAULT NULL::uuid, p_full boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); l auditar_sst.legacy_user_access%ROWTYPE; profile jsonb; perms jsonb; result jsonb;
BEGIN
SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT jsonb_build_object('name',display_name,'role',l.legacy_role) INTO profile FROM auditar_sst.identities WHERE id=a;
perms:=CASE WHEN l.legacy_role='cliente' THEN l.permissions ELSE '{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":true,"tratativas":true}'::jsonb END;
WITH allowed AS (
SELECT c.* FROM auditar_sst.companies c WHERE c.active AND (p_company IS NULL OR c.id=p_company)
AND ((l.legacy_role='admin' AND l.all_companies) OR (l.legacy_role='tecnico' AND l.all_companies) OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=c.id AND m.identity_id=a AND m.active))
AND (l.legacy_role<>'cliente' OR EXISTS(SELECT 1 FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published'))
), rows AS (
SELECT c.id,c.name, jsonb_build_object('id',c.id,'name',c.name,'cnpj',coalesce(c.cnpj,''),'city','','uf','','permissions',perms,'dataLevel',CASE WHEN p_full THEN 'full' ELSE 'summary' END,'updatedAt',(SELECT max(i.updated_at) FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published'))
|| CASE WHEN perms->'indicadores'='true'::jsonb THEN jsonb_build_object('summary',jsonb_build_object('inspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published'),'openNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status IN ('open','awaiting_validation')),'overdueNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status='open' AND f.due_at<now()),'resolvedNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status='resolved')),'trainingSummary',jsonb_build_object('current',NULL,'expired',NULL,'pending',NULL,'total',NULL,'missing',NULL)) ELSE '{}'::jsonb END
|| CASE WHEN p_full AND perms->'naoConformidades'='true'::jsonb THEN jsonb_build_object('nonConformities',(SELECT coalesce(jsonb_agg(x),'[]'::jsonb) FROM (SELECT f.id,f.title,f.description,f.recommendation,f.priority,CASE f.status WHEN 'open' THEN CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.audit_events e WHERE e.company_id=f.company_id AND e.entity_type='finding' AND e.entity_id=f.id AND e.event_type='live_plan_started' AND e.created_at>coalesce((SELECT max(k.reviewed_at) FROM auditar_sst.corrections k WHERE k.company_id=f.company_id AND k.finding_id=f.id AND k.status='rejected'),'-infinity'::timestamptz)) THEN 'EM ANDAMENTO' ELSE 'PENDENTE' END WHEN 'awaiting_validation' THEN 'AGUARDANDO VALIDACAO' WHEN 'resolved' THEN 'RESOLVIDA' END AS status,f.due_at AS "dueDate",i.site,(SELECT z.responsible FROM auditar_sst.finding_action_assignments_v1 z WHERE z.company_id=f.company_id AND z.finding_id=f.id) responsible,(SELECT z.action_text FROM auditar_sst.finding_action_assignments_v1 z WHERE z.company_id=f.company_id AND z.finding_id=f.id) action FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status<>'archived' ORDER BY f.updated_at DESC,f.id LIMIT 200)x)) ELSE '{}'::jsonb END
|| CASE WHEN p_full AND perms->'relatorios'='true'::jsonb THEN jsonb_build_object('inspections',(SELECT coalesce(jsonb_agg(x),'[]'::jsonb) FROM (SELECT i.id,i.title,i.site,i.inspected_at AS date,i.status FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 200)x)) ELSE '{}'::jsonb END AS row
FROM allowed c)
SELECT coalesce(jsonb_agg(row ORDER BY name,id),'[]'::jsonb) INTO result FROM rows;
IF p_company IS NOT NULL THEN
 IF jsonb_array_length(result)=0 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'company',result->0);
END IF;
RETURN jsonb_build_object('ok',true,'partial',NOT p_full,'user',profile,'companies',result);
END $function$

-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_live_plan_v1(c uuid, fid uuid, mode text, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); f auditar_sst.findings%ROWTYPE; staff boolean; client boolean; may_submit boolean; role_ text; perms jsonb; row_ auditar_sst.finding_action_assignments_v1%ROWTYPE; progress text; hist jsonb; pending jsonb; result jsonb; op uuid; h text; prior auditar_sst.sync_operations%ROWTYPE; note text; decision text;
BEGIN
 SELECT legacy_role,permissions INTO role_,perms FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
 staff:=coalesce(role_ IN ('admin','tecnico') AND auditar_sst.staff_access(a,c) AND (auditar_sst.company_role(c) IN ('technician','auditar_admin') OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='admin' AND all_companies)),false);
 client:=coalesce(role_='cliente' AND auditar_sst.company_role(c) IN ('client','company_admin') AND perms->'naoConformidades'='true'::jsonb AND perms->'acoesCorretivas'='true'::jsonb,false);
 may_submit:=client AND coalesce(perms->'enviarEvidencia'='true'::jsonb,false);
 IF NOT(staff OR client) OR mode IS NULL OR mode NOT IN ('read','progress','submit','review','save','extension') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF mode<>'read' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>1410000 OR coalesce(p->>'operationId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
 END IF;
 SELECT x.* INTO f FROM auditar_sst.findings x JOIN auditar_sst.inspections i ON i.company_id=x.company_id AND i.id=x.inspection_id WHERE x.company_id=c AND x.id=fid AND x.status<>'archived' AND i.status='published';
 IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='save' THEN
  IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  PERFORM auditar_sst.finding_action_v1(c,fid,'save',p);
 ELSIF mode='submit' THEN
  IF NOT may_submit THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  IF p?'after' THEN PERFORM auditar_sst.finding_correction_evidence_v1(c,fid,'submit',p);
  ELSE
   IF (p-ARRAY['operationId','description','confirmed','reviewedForPrivacy'])<>'{}' OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR p->'reviewedForPrivacy' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'description') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
   PERFORM auditar_sst.submit_correction(c,fid,p->>'description',(p->>'operationId')::uuid,encode(sha256(convert_to(jsonb_build_array('live_plan_submit',fid,p)::text,'UTF8')),'hex'));
  END IF;
 ELSIF mode='review' THEN
  IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  IF (p-ARRAY['operationId','correctionId','decision','reason'])<>'{}' OR coalesce(p->>'correctionId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR NOT EXISTS(SELECT 1 FROM auditar_sst.corrections WHERE company_id=c AND finding_id=fid AND id=(p->>'correctionId')::uuid) THEN RAISE EXCEPTION 'invalid correction' USING ERRCODE='22023';END IF;
  PERFORM auditar_sst.review_correction(c,(p->>'correctionId')::uuid,p->>'decision',p->>'reason',(p->>'operationId')::uuid,encode(sha256(convert_to(jsonb_build_array('live_plan_review',fid,p)::text,'UTF8')),'hex'));
 ELSIF mode IN ('progress','extension') THEN
  IF NOT client THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  IF (p-ARRAY['operationId','note'])<>'{}' OR jsonb_typeof(p->'note') IS DISTINCT FROM 'string' OR length(btrim(p->>'note')) NOT BETWEEN 1 AND 4000 THEN RAISE EXCEPTION 'invalid note' USING ERRCODE='22023';END IF;
  op:=(p->>'operationId')::uuid;h:=encode(sha256(convert_to(jsonb_build_array('live_plan',mode,fid,p)::text,'UTF8')),'hex');
  PERFORM pg_advisory_xact_lock(hashtextextended(c::text||':'||a::text||':'||op::text,0));
  SELECT * INTO prior FROM auditar_sst.sync_operations WHERE company_id=c AND actor_id=a AND operation_id=op;
  IF FOUND THEN IF prior.request_hash<>h THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505';END IF;
  ELSE
   SELECT * INTO f FROM auditar_sst.findings WHERE company_id=c AND id=fid FOR UPDATE;
   IF f.status<>'open' THEN RAISE EXCEPTION 'finding not open' USING ERRCODE='23514';END IF;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,CASE mode WHEN 'progress' THEN 'live_plan_started' ELSE 'live_plan_extension_requested' END,'finding',fid,jsonb_build_object('note',btrim(p->>'note')));
   INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(c,a,op,h,'{"ok":true}');
  END IF;
 END IF;
 SELECT * INTO f FROM auditar_sst.findings WHERE company_id=c AND id=fid;
 SELECT * INTO row_ FROM auditar_sst.finding_action_assignments_v1 WHERE company_id=c AND finding_id=fid;
 progress:=CASE WHEN f.status='open' AND EXISTS(SELECT 1 FROM auditar_sst.audit_events e WHERE e.company_id=c AND e.entity_type='finding' AND e.entity_id=fid AND e.event_type='live_plan_started' AND e.created_at>coalesce((SELECT max(k.reviewed_at) FROM auditar_sst.corrections k WHERE k.company_id=c AND k.finding_id=fid AND k.status='rejected'),'-infinity'::timestamptz)) THEN 'doing' ELSE f.status END;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.at DESC),'[]') INTO hist FROM (SELECT e.created_at at,e.event_type kind,CASE WHEN e.event_type IN ('correction_approved','correction_rejected') THEN (SELECT k.review_reason FROM auditar_sst.corrections k WHERE k.company_id=c AND k.finding_id=fid AND k.id::text=e.metadata->>'correction_id') WHEN staff OR e.actor_id=a OR e.event_type='finding_action_updated' THEN coalesce(e.metadata->>'note',e.metadata->>'reason') END note,CASE WHEN staff THEN (SELECT i.display_name FROM auditar_sst.identities i WHERE i.id=e.actor_id) WHEN e.actor_id=a THEN 'Você' ELSE 'Equipe responsável' END actor FROM auditar_sst.audit_events e WHERE e.company_id=c AND e.entity_type='finding' AND e.entity_id=fid AND e.event_type IN ('live_plan_started','live_plan_extension_requested','finding_action_updated','correction_submitted','correction_approved','correction_rejected') ORDER BY e.created_at DESC LIMIT 40)x;
 IF staff THEN SELECT to_jsonb(x) INTO pending FROM (SELECT k.id,k.description,k.created_at,EXISTS(SELECT 1 FROM auditar_sst.finding_correction_photos_v1 z WHERE z.company_id=c AND z.correction_id=k.id AND z.kind='after') "hasPhoto" FROM auditar_sst.corrections k WHERE k.company_id=c AND k.finding_id=fid AND k.status='pending' ORDER BY k.created_at DESC LIMIT 1)x; END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'status',progress,'revision',f.revision,'responsible',row_.responsible,'action',row_.action_text,'recommendation',f.recommendation,'dueAt',f.due_at,'canEdit',staff AND f.status='open','canProgress',client AND f.status='open','canSubmit',may_submit AND f.status='open','canReview',staff AND f.status='awaiting_validation' AND pending IS NOT NULL,'pending',pending,'history',hist);
END $function$
