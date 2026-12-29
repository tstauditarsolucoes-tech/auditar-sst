BEGIN;
-- Independent versioned worksite diary; no device_sync, publication or panel writes.
CREATE TABLE IF NOT EXISTS auditar_sst.technician_worksite_followup_v1(
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 record jsonb NOT NULL CHECK(jsonb_typeof(record)='object' AND char_length(record::text)<=84000),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id)
);
REVOKE ALL ON TABLE auditar_sst.technician_worksite_followup_v1 FROM PUBLIC,auditar_sst_api;
ALTER TABLE auditar_sst.technician_worksite_followup_v1 ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION auditar_sst.technician_worksite_followup_v1(op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); actor_legacy text; company_legacy text; c uuid; matches bigint;
 row_ auditar_sst.technician_worksite_followup_v1%ROWTYPE; current_version bigint; base numeric; state jsonb;
 raw jsonb; clean jsonb:='{}'; logs jsonb; entry jsonb; clean_logs jsonb:='[]'; value_ text; field_ text; max_ integer;
 phase_ text; status_ text; progress_ numeric; at_ text; type_ text; note_ text;
 denied constant jsonb:=jsonb_build_object('ok',false,'code','FORBIDDEN','message','Sem permissão para esta obra.');
 bad_version constant jsonb:=jsonb_build_object('ok',false,'code','BAD_VERSION','message','Revisão da obra inválida. Atualize e tente novamente.');
 invalid constant jsonb:=jsonb_build_object('ok',false,'code','INVALID_RECORD','message','Acompanhamento ou registro do diário inválido. Confira os campos e os limites.');
BEGIN
 SELECT l.legacy_user_id INTO actor_legacy FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
  WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico');
 IF a IS NULL OR actor_legacy IS NULL OR actor_legacy='' THEN RETURN denied; END IF;
 IF op IS NULL OR op NOT IN ('read','save') THEN RETURN jsonb_build_object('ok',false,'code','INVALID_MODE','message','Operação de acompanhamento da obra inválida.'); END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>300000 THEN RETURN invalid; END IF;
 IF jsonb_typeof(p->'companyId') IS DISTINCT FROM 'string' THEN RETURN denied; END IF;
 company_legacy:=btrim(p->>'companyId');
 IF char_length(company_legacy) NOT BETWEEN 1 AND 200 THEN RETURN denied; END IF;
 SELECT count(*),min(co.id::text)::uuid INTO matches,c FROM auditar_sst.companies co WHERE co.active AND co.legacy_id=company_legacy;
 IF matches<>1 OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RETURN denied; END IF;
 IF op='save' THEN
  IF jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' THEN RETURN bad_version; END IF;
  base:=(p->>'baseVersion')::numeric;
  IF base<>trunc(base) OR base<0 OR base>=9007199254740991 THEN RETURN bad_version; END IF;
  raw:=p->'record';
  IF jsonb_typeof(raw) IS DISTINCT FROM 'object' THEN RETURN invalid; END IF;
  -- Allow missing/null optional text as the old contract does; reject objects,
  -- arrays and numbers instead of coercing them into misleading text.
  FOR field_,max_ IN SELECT * FROM (VALUES ('phase',30),('status',30),('responsible',120),('nextVisit',10),('targetDate',10),('notes',1000)) AS limits(k,n) LOOP
   IF raw ? field_ AND raw->field_ <> 'null'::jsonb AND jsonb_typeof(raw->field_) IS DISTINCT FROM 'string' THEN RETURN invalid; END IF;
   value_:=regexp_replace(coalesce(raw->>field_,''),'^[[:space:]]+|[[:space:]]+$','','g');
   IF char_length(value_)>max_ THEN RETURN invalid; END IF;
   IF field_ IN ('nextVisit','targetDate') AND value_<>'' THEN
    IF value_ !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN invalid; END IF;
    BEGIN PERFORM value_::date; EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN RETURN invalid; END;
   END IF;
   clean:=clean||jsonb_build_object(field_,value_);
  END LOOP;
  phase_:=clean->>'phase'; status_:=clean->>'status';
  IF phase_ NOT IN ('Planejamento','Fundação','Estrutura','Alvenaria','Instalações','Acabamento','Entrega','Outros')
   OR status_ NOT IN ('Não iniciada','Em andamento','Pausada','Concluída') THEN RETURN invalid; END IF;
  IF jsonb_typeof(raw->'progress') IS DISTINCT FROM 'number' THEN RETURN invalid; END IF;
  progress_:=(raw->>'progress')::numeric;
  IF progress_<>trunc(progress_) OR progress_<0 OR progress_>100 THEN RETURN invalid; END IF;
  logs:=coalesce(nullif(raw->'log','null'::jsonb),'[]'::jsonb);
  IF jsonb_typeof(logs) IS DISTINCT FROM 'array' THEN RETURN invalid; END IF;
  IF jsonb_array_length(logs)>80 THEN RETURN invalid; END IF;
  FOR entry IN SELECT value FROM jsonb_array_elements(logs) LOOP
   IF jsonb_typeof(entry) IS DISTINCT FROM 'object' OR jsonb_typeof(entry->'at') IS DISTINCT FROM 'string'
    OR jsonb_typeof(entry->'type') IS DISTINCT FROM 'string' OR jsonb_typeof(entry->'note') IS DISTINCT FROM 'string' THEN RETURN invalid; END IF;
   at_:=regexp_replace(entry->>'at','^[[:space:]]+|[[:space:]]+$','','g');
   type_:=regexp_replace(entry->>'type','^[[:space:]]+|[[:space:]]+$','','g');
   note_:=regexp_replace(entry->>'note','^[[:space:]]+|[[:space:]]+$','','g');
   IF char_length(at_)>40 OR at_ !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T' OR type_ NOT IN ('Visita','Orientação','Avanço','Pendência','Outro')
    OR char_length(note_) NOT BETWEEN 1 AND 800 THEN RETURN invalid; END IF;
   BEGIN PERFORM at_::timestamptz; EXCEPTION WHEN invalid_datetime_format OR datetime_field_overflow THEN RETURN invalid; END;
   clean_logs:=clean_logs||jsonb_build_array(jsonb_build_object('at',at_,'type',type_,'note',note_));
  END LOOP;
  clean:=clean||jsonb_build_object('schemaVersion',1,'progress',progress_::integer,'log',clean_logs);
  IF char_length(clean::text)>84000 THEN RETURN invalid; END IF;
  -- Lock the existing company, even on the first save (no diary row yet).
  -- Recheck access after waiting; a revoked/relinked company cannot be saved.
  PERFORM 1 FROM auditar_sst.companies co WHERE co.id=c AND co.active AND co.legacy_id=company_legacy FOR UPDATE;
  IF NOT FOUND OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RETURN denied; END IF;
 END IF;
 SELECT * INTO row_ FROM auditar_sst.technician_worksite_followup_v1 WHERE company_id=c;
 current_version:=coalesce(row_.revision,0);
 state:=jsonb_build_object('companyId',company_legacy,'version',current_version,'record',row_.record,
  'updatedAt',coalesce(to_char(row_.updated_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),''),
  'updatedBy',coalesce((SELECT l.legacy_user_id FROM auditar_sst.legacy_user_access l WHERE l.identity_id=row_.updated_by),''));
 IF op='read' THEN RETURN jsonb_build_object('ok',true)||state; END IF;
 IF base<>current_version THEN RETURN jsonb_build_object('ok',false,'code','WORKSITE_CONFLICT',
  'message','A obra mudou em outro aparelho. Nenhuma alteração foi substituída.')||state; END IF;
 INSERT INTO auditar_sst.technician_worksite_followup_v1(company_id,revision,record,updated_at,updated_by)
 VALUES(c,current_version+1,clean,clock_timestamp(),a)
 ON CONFLICT(company_id) DO UPDATE SET revision=excluded.revision,record=excluded.record,updated_at=excluded.updated_at,updated_by=excluded.updated_by
 RETURNING * INTO row_;
 RETURN jsonb_build_object('ok',true,'companyId',company_legacy,'version',row_.revision,'record',row_.record,
  'updatedAt',to_char(row_.updated_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'updatedBy',actor_legacy);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.technician_worksite_followup_v1(text,jsonb) FROM PUBLIC,auditar_sst_api;
GRANT EXECUTE ON FUNCTION auditar_sst.technician_worksite_followup_v1(text,jsonb) TO auditar_sst_api;
COMMIT;
