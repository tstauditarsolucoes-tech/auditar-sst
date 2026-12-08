-- Extend the existing sync protocol without creating a new data store.
-- Homologation only. No company enabled and no operational record imported.
CREATE TABLE IF NOT EXISTS auditar_sst.web_sync_company_gate_v1(
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),
 enabled boolean NOT NULL DEFAULT false
);

ALTER TABLE auditar_sst.web_sync_company_gate_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.web_sync_company_gate_v1 FROM PUBLIC,auditar_sst_api;

ALTER TABLE auditar_sst.device_records DROP CONSTRAINT device_records_source_platform_check, ADD CONSTRAINT device_records_source_platform_check CHECK (source_platform IN ('android','windows','web'));

CREATE OR REPLACE FUNCTION auditar_sst.device_sync_push(p_company uuid, p_device text, p_platform text, p_operation uuid, p_hash text, p_changes jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(p_company); c jsonb; t text; k text; d boolean; base bigint; local_v bigint; pl jsonb; v bigint; current_row auditar_sst.device_records%ROWTYPE; prior auditar_sst.sync_operations%ROWTYPE; accepted jsonb:='[]'; conflicts jsonb:='[]'; result jsonb; legacy text;
BEGIN
IF a IS NULL OR r IS NULL OR r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_device IS NULL OR length(btrim(p_device)) NOT BETWEEN 1 AND 200 OR p_platform IS NULL OR p_platform NOT IN ('android','windows','web') OR p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' OR p_changes IS NULL OR jsonb_typeof(p_changes)<>'array' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
IF jsonb_array_length(p_changes)>250 OR octet_length(p_changes::text)>1000000 THEN RAISE EXCEPTION 'batch too large' USING ERRCODE='22023'; END IF;
-- Web writes remain denied unless a specific company is approved in this QA database.
IF p_platform='web' AND NOT EXISTS(SELECT 1 FROM auditar_sst.web_sync_company_gate_v1 WHERE company_id=p_company AND enabled) THEN RAISE EXCEPTION 'web sync not enabled' USING ERRCODE='42501'; END IF;
SELECT legacy_id INTO legacy FROM auditar_sst.companies WHERE id=p_company FOR UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT * INTO prior FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=a AND operation_id=p_operation;
IF FOUND THEN IF prior.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN prior.response; END IF;
SELECT coalesce(max(server_version),0) INTO v FROM auditar_sst.device_records WHERE company_id=p_company;
FOR c IN SELECT value FROM jsonb_array_elements(p_changes) LOOP
 t:=c->>'table'; k:=c->>'id'; pl:=c->'payload';
 IF jsonb_typeof(c)<>'object' OR t IS NULL OR t NOT IN ('companies','company_units','worksites','sectors','workers','training_controls','training_requirements','pgr_documents','company_roles','checklist_templates','checklist_items','cipa_elections','cipa_candidates','cipa_voters','inspections','answers','non_conformities','action_plans','sst_records','evidence_photos','completion_photos','media_assets') OR k IS NULL OR length(btrim(k)) NOT BETWEEN 1 AND 200 OR jsonb_typeof(c->'deleted') IS DISTINCT FROM 'boolean' OR coalesce(c->>'baseServerVersion','') !~ '^[0-9]{1,16}$' OR coalesce(c->>'localVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 d:=(c->>'deleted')::boolean; base:=(c->>'baseServerVersion')::bigint; local_v:=(c->>'localVersion')::bigint;
 IF base>9007199254740991 OR local_v>9007199254740991 OR (NOT d AND (jsonb_typeof(pl) IS DISTINCT FROM 'object' OR octet_length(pl::text)>45000)) THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 IF (c ? 'companyId' AND coalesce(c->>'companyId','') NOT IN (p_company::text,coalesce(legacy,p_company::text))) OR (NOT d AND pl ? 'company_id' AND coalesce(pl->>'company_id','') NOT IN (p_company::text,coalesce(legacy,p_company::text))) OR (NOT d AND pl ? 'companyId' AND coalesce(pl->>'companyId','') NOT IN (p_company::text,coalesce(legacy,p_company::text))) THEN RAISE EXCEPTION 'scope mismatch' USING ERRCODE='42501'; END IF;
 IF t='companies' AND k NOT IN (p_company::text,coalesce(legacy,p_company::text)) THEN RAISE EXCEPTION 'scope mismatch' USING ERRCODE='42501'; END IF;
 SELECT * INTO current_row FROM auditar_sst.device_records WHERE company_id=p_company AND table_name=t AND record_id=k;
 IF base<>coalesce(current_row.server_version,0) THEN
 conflicts:=conflicts||jsonb_build_array(jsonb_build_object('table',t,'id',k,'serverVersion',coalesce(current_row.server_version,0),'deleted',coalesce(current_row.deleted,false),'payload',current_row.payload,'localVersion',local_v,'baseServerVersion',base)); CONTINUE;
 END IF;
 v:=v+1;
 INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,server_version,deleted,payload,source_device,source_platform,updated_by) VALUES(p_company,t,k,v,d,CASE WHEN d THEN NULL ELSE pl END,p_device,p_platform,a)
 ON CONFLICT(company_id,table_name,record_id) DO UPDATE SET server_version=excluded.server_version,deleted=excluded.deleted,payload=excluded.payload,source_device=excluded.source_device,source_platform=excluded.source_platform,updated_at=now(),updated_by=excluded.updated_by;
 accepted:=accepted||jsonb_build_array(jsonb_build_object('table',t,'id',k,'localVersion',local_v,'serverVersion',v));
END LOOP;
result:=jsonb_build_object('ok',true,'accepted',jsonb_array_length(accepted),'processed',jsonb_array_length(p_changes),'version',v,'acceptedChanges',accepted,'conflicts',conflicts);
INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(p_company,a,p_operation,p_hash,result);
RETURN result;
END $function$;

REVOKE ALL ON FUNCTION auditar_sst.device_sync_push(uuid,text,text,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.device_sync_push(uuid,text,text,uuid,text,jsonb) TO auditar_sst_api;
