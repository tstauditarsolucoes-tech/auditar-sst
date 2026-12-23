-- Retorno das migrações de publicação de 23/12/2026 (PR #115):
--   20261223-publication-finalized-guard.sql
--   20261223-publication-source-projection.sql
--   20261223-publication-media-share.sql
-- Restaura publish_synced_inspection exatamente como na instalação limpa de
-- 22/12/2026 (md5 de pg_get_functiondef b722ab085e5c067a3964f7df6945d279, o
-- mesmo da branch de verificação antes da migração) e remove as três funções
-- novas. Mantém dono e permissões. Não apaga publicações, compartilhamentos
-- nem auditoria. Antes de migrar a produção, confirmar que o md5 da produção
-- é o mesmo; se não for, gerar outro retorno a partir da definição dela.
BEGIN;
CREATE OR REPLACE FUNCTION auditar_sst.publish_synced_inspection(p_company uuid, p_record text, p_version bigint, p_data jsonb, p_findings jsonb, p_operation uuid, p_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(p_company); prior auditar_sst.sync_operations%ROWTYPE; src auditar_sst.device_records%ROWTYPE; f jsonb; fid text; ids text[]:='{}'; iid uuid; result jsonb; qty integer:=0;
BEGIN
IF a IS NULL OR r IS NULL OR r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_record IS NULL OR length(btrim(p_record)) NOT BETWEEN 1 AND 200 OR p_version IS NULL OR p_version<1 OR p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' OR jsonb_typeof(p_data) IS DISTINCT FROM 'object' OR jsonb_typeof(p_findings) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
IF jsonb_array_length(p_findings)>100 OR octet_length(p_data::text)+octet_length(p_findings::text)>500000 OR jsonb_typeof(p_data->'title') IS DISTINCT FROM 'string' OR length(btrim(p_data->>'title')) NOT BETWEEN 1 AND 500 OR coalesce(p_data->>'inspectedAt','') !~ '^\d{4}-\d{2}-\d{2}T' OR length(coalesce(p_data->>'site',''))>500 THEN RAISE EXCEPTION 'invalid inspection' USING ERRCODE='22023'; END IF;
PERFORM 1 FROM auditar_sst.companies WHERE id=p_company FOR UPDATE;
IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(p_company) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,p_company) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT * INTO prior FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=a AND operation_id=p_operation;
IF FOUND THEN IF prior.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN prior.response; END IF;
SELECT * INTO src FROM auditar_sst.device_records WHERE company_id=p_company AND table_name='inspections' AND record_id=p_record AND NOT deleted;
IF NOT FOUND OR src.server_version<>p_version THEN RAISE EXCEPTION 'source version conflict' USING ERRCODE='23514'; END IF;
IF EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=p_company AND legacy_id=p_record) THEN RAISE EXCEPTION 'inspection already published' USING ERRCODE='23505'; END IF;
INSERT INTO auditar_sst.inspections(company_id,legacy_id,title,site,inspected_at,author_id,status) VALUES(p_company,p_record,btrim(p_data->>'title'),nullif(btrim(p_data->>'site'),''),(p_data->>'inspectedAt')::timestamptz,a,'published') RETURNING id INTO iid;
FOR f IN SELECT value FROM jsonb_array_elements(p_findings) LOOP
fid:=f->>'recordId';
IF jsonb_typeof(f) IS DISTINCT FROM 'object' OR fid IS NULL OR length(btrim(fid)) NOT BETWEEN 1 AND 200 OR fid=ANY(ids) OR coalesce(f->>'serverVersion','') !~ '^[0-9]{1,16}$' OR jsonb_typeof(f->'title') IS DISTINCT FROM 'string' OR length(btrim(f->>'title')) NOT BETWEEN 1 AND 500 OR jsonb_typeof(f->'description') IS DISTINCT FROM 'string' OR length(btrim(f->>'description')) NOT BETWEEN 1 AND 12000 OR length(coalesce(f->>'recommendation',''))>12000 OR coalesce(f->>'priority','') NOT IN ('low','medium','high','critical') THEN RAISE EXCEPTION 'invalid finding' USING ERRCODE='22023'; END IF;
SELECT * INTO src FROM auditar_sst.device_records WHERE company_id=p_company AND table_name='non_conformities' AND record_id=fid AND NOT deleted;
IF NOT FOUND OR src.server_version<>(f->>'serverVersion')::bigint THEN RAISE EXCEPTION 'source version conflict' USING ERRCODE='23514'; END IF;
IF coalesce(src.payload->>'inspection_id',src.payload->>'inspectionId','')<>p_record THEN RAISE EXCEPTION 'source parent mismatch' USING ERRCODE='23514'; END IF;
INSERT INTO auditar_sst.findings(company_id,inspection_id,legacy_id,title,description,recommendation,priority,due_at) VALUES(p_company,iid,fid,btrim(f->>'title'),btrim(f->>'description'),nullif(btrim(f->>'recommendation'),''),f->>'priority',nullif(f->>'dueAt','')::timestamptz);
ids:=array_append(ids,fid);qty:=qty+1;
END LOOP;
-- Publication must represent every current, nondeleted finding of this inspection.
-- The same company lock serializes this check with device_sync_push.
IF EXISTS(SELECT 1 FROM auditar_sst.device_records d
 WHERE d.company_id=p_company AND d.table_name='non_conformities' AND NOT d.deleted
 AND coalesce(d.payload->>'inspection_id',d.payload->>'inspectionId','')=p_record
 AND NOT (d.record_id=ANY(ids))) THEN
 RAISE EXCEPTION 'incomplete finding selection' USING ERRCODE='23514';
END IF;
result:=jsonb_build_object('ok',true,'inspectionId',iid,'findings',qty,'status','published');
INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(p_company,a,'inspection_published','inspection',iid,jsonb_build_object('sourceRecord',p_record,'sourceVersion',p_version,'findings',qty));
INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(p_company,a,p_operation,p_hash,result);
RETURN result;
END $function$;

DROP FUNCTION IF EXISTS auditar_sst.original_publication_media_v1(uuid,uuid,text,text,uuid,text,text);
DROP FUNCTION IF EXISTS auditar_sst.original_publication_projection_v1(uuid,text,bigint);
DROP FUNCTION IF EXISTS auditar_sst.original_publication_time_v1(text);
DO $chk$ BEGIN
 IF md5(pg_get_functiondef('auditar_sst.publish_synced_inspection(uuid,text,bigint,jsonb,jsonb,uuid,text)'::regprocedure))<>'b722ab085e5c067a3964f7df6945d279'
 THEN RAISE EXCEPTION 'rollback did not restore the previous publish_synced_inspection'; END IF;
END $chk$;
COMMIT;
