-- Allow explicitly assigned clients to see their empty panel; restrict client membership roles.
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
AND ((l.legacy_role='admin' AND l.all_companies) OR (l.legacy_role='tecnico' AND l.all_companies) OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=c.id AND m.identity_id=a AND m.active AND (l.legacy_role<>'cliente' OR m.role IN ('client','company_admin'))))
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
;
