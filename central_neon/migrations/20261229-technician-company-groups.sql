BEGIN;
-- App organisation only; deliberately independent of business_groups/business_units
-- (director/panel authority). The technician's favourites stay on the device.
CREATE TABLE IF NOT EXISTS auditar_sst.technician_company_groups_v1(
 company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),
 group_name text NOT NULL CHECK(char_length(group_name)<=80 AND group_name<>'*'),
 company_type text NOT NULL CHECK(company_type IN ('','Padaria','Obra','Indústria','Outros')),
 unit_alias text NOT NULL CHECK(char_length(unit_alias)<=120),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id)
);
REVOKE ALL ON TABLE auditar_sst.technician_company_groups_v1 FROM PUBLIC,auditar_sst_api;
ALTER TABLE auditar_sst.technician_company_groups_v1 ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION auditar_sst.technician_company_groups_v1(p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); actor_legacy text; c uuid; matches bigint; legacy_ text; group_ text; type_ text; alias_ text;
 changes jsonb; item jsonb; clean jsonb:='[]'; seen uuid[]:=ARRAY[]::uuid[]; base numeric; current_version bigint; conflict_ boolean:=false; items jsonb;
 denied constant jsonb:=jsonb_build_object('ok',false,'code','FORBIDDEN','message','Empresa não autorizada neste acesso.');
 invalid constant jsonb:=jsonb_build_object('ok',false,'code','INVALID_INPUT','message','Dados de organização inválidos. Confira o grupo, tipo, apelido e revisão.');
BEGIN
 SELECT l.legacy_user_id INTO actor_legacy FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
  WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico');
 IF a IS NULL OR actor_legacy IS NULL OR actor_legacy='' THEN RETURN jsonb_build_object('ok',false,'code','AUTH_REQUIRED','message','Entre como usuário autorizado da Auditar.'); END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>512000 THEN RETURN invalid; END IF;
 changes:=coalesce(nullif(p->'changes','null'::jsonb),'[]'::jsonb);
 IF jsonb_typeof(changes) IS DISTINCT FROM 'array' THEN RETURN invalid; END IF;
 IF jsonb_array_length(changes)>250 THEN RETURN invalid; END IF;
 -- Validate and resolve the whole batch before acquiring locks or writing.
 FOR item IN SELECT value FROM jsonb_array_elements(changes) LOOP
  IF jsonb_typeof(item) IS DISTINCT FROM 'object' OR jsonb_typeof(item->'companyId') IS DISTINCT FROM 'string' THEN RETURN invalid; END IF;
  legacy_:=btrim(item->>'companyId');
  IF char_length(legacy_) NOT BETWEEN 1 AND 200 THEN RETURN invalid; END IF;
  SELECT count(*),min(co.id::text)::uuid INTO matches,c FROM auditar_sst.companies co WHERE co.active AND co.legacy_id=legacy_;
  IF matches<>1 OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RETURN denied; END IF;
  IF c=ANY(seen) THEN RETURN jsonb_build_object('ok',false,'code','DUPLICATE_COMPANY','message','A mesma empresa aparece mais de uma vez no lote.'); END IF;
  seen:=array_append(seen,c);
  IF (item ? 'group' AND item->'group'<>'null'::jsonb AND jsonb_typeof(item->'group') IS DISTINCT FROM 'string')
   OR (item ? 'type' AND item->'type'<>'null'::jsonb AND jsonb_typeof(item->'type') IS DISTINCT FROM 'string')
   OR (item ? 'alias' AND item->'alias'<>'null'::jsonb AND jsonb_typeof(item->'alias') IS DISTINCT FROM 'string')
   OR jsonb_typeof(item->'baseVersion') IS DISTINCT FROM 'number' THEN RETURN invalid; END IF;
  group_:=btrim(regexp_replace(coalesce(item->>'group',''),'[[:space:]]+',' ','g'));
  type_:=coalesce(item->>'type',''); alias_:=regexp_replace(coalesce(item->>'alias',''),'^[[:space:]]+|[[:space:]]+$','','g');
  base:=(item->>'baseVersion')::numeric;
  IF char_length(group_)>80 OR group_='*' OR char_length(alias_)>120 OR type_ NOT IN ('','Padaria','Obra','Indústria','Outros')
   OR base<>trunc(base) OR base<0 OR base>=9007199254740991 THEN RETURN invalid; END IF;
  clean:=clean||jsonb_build_array(jsonb_build_object('id',c,'legacy',legacy_,'group',group_,'type',type_,'alias',alias_,'version',base::bigint));
 END LOOP;
 -- Deterministic company lock order protects absent rows, overlapping batches,
 -- and prevents a partial write on a stale revision. Recheck scope after locks.
 FOR item IN SELECT value FROM jsonb_array_elements(clean) ORDER BY (value->>'id')::uuid LOOP
  c:=(item->>'id')::uuid;
  PERFORM 1 FROM auditar_sst.companies co WHERE co.id=c AND co.active AND co.legacy_id=item->>'legacy' FOR UPDATE;
  IF NOT FOUND OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RETURN denied; END IF;
  SELECT revision INTO current_version FROM auditar_sst.technician_company_groups_v1 WHERE company_id=c;
  IF coalesce(current_version,0)<>(item->>'version')::bigint THEN conflict_:=true; END IF;
 END LOOP;
 -- Recheck the complete batch after all locks, before any writes.
 IF EXISTS(SELECT 1 FROM unnest(seen) AS ids(id) WHERE NOT coalesce(auditar_sst.staff_access(a,ids.id),false)) THEN RETURN denied; END IF;
 IF NOT conflict_ THEN
  FOR item IN SELECT value FROM jsonb_array_elements(clean) LOOP
   INSERT INTO auditar_sst.technician_company_groups_v1(company_id,group_name,company_type,unit_alias,revision,updated_at,updated_by)
   VALUES((item->>'id')::uuid,item->>'group',item->>'type',item->>'alias',(item->>'version')::bigint+1,clock_timestamp(),a)
   ON CONFLICT(company_id) DO UPDATE SET group_name=excluded.group_name,company_type=excluded.company_type,unit_alias=excluded.unit_alias,
    revision=excluded.revision,updated_at=excluded.updated_at,updated_by=excluded.updated_by;
  END LOOP;
 END IF;
 -- Returned dataset is limited to current staff scope, including on conflict.
 SELECT coalesce(jsonb_agg(jsonb_build_object('companyId',co.legacy_id,'group',g.group_name,'type',g.company_type,'alias',g.unit_alias,'version',g.revision)
   ORDER BY co.legacy_id),'[]'::jsonb) INTO items
 FROM auditar_sst.technician_company_groups_v1 g JOIN auditar_sst.companies co ON co.id=g.company_id AND co.active
 WHERE co.legacy_id IS NOT NULL AND coalesce(auditar_sst.staff_access(a,g.company_id),false);
 IF conflict_ THEN RETURN jsonb_build_object('ok',false,'code','GROUP_CONFLICT','message','A organização foi alterada em outro aparelho. Revise antes de substituir.','items',items); END IF;
 RETURN jsonb_build_object('ok',true,'items',items);
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.technician_company_groups_v1(jsonb) FROM PUBLIC,auditar_sst_api;
GRANT EXECUTE ON FUNCTION auditar_sst.technician_company_groups_v1(jsonb) TO auditar_sst_api;
COMMIT;
