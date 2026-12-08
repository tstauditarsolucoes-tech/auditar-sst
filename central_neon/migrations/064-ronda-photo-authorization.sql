-- Staged Ronda photo authorization; do not enable upload routes until tested.
-- Keep conventional inspection authorization unchanged. Namespace isolates Ronda.
CREATE OR REPLACE FUNCTION auditar_sst.ronda_photo_allowed_v1(c uuid,r text,a uuid,m text,h text,n integer)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,auditar_sst AS $$
DECLARE p jsonb; refs jsonb;
BEGIN
 IF c IS NULL OR a IS NULL OR r IS NULL OR r !~ '^ronda-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
 OR m IS NULL OR m NOT IN ('image/jpeg','image/png') OR h IS NULL OR h !~ '^[a-f0-9]{64}$'
 OR n IS NULL OR n NOT BETWEEN 4 AND 3145728 THEN RETURN false; END IF;
 IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=auditar_sst.actor_id()
 AND l.legacy_active AND l.legacy_role IN ('admin','tecnico')) THEN RETURN false; END IF;
 SELECT d.payload INTO p FROM auditar_sst.device_records d WHERE d.company_id=c AND d.table_name='sst_records'
 AND d.record_id=substring(r from 7) AND NOT d.deleted;
 IF p IS NULL OR p->>'type' IS DISTINCT FROM 'OBSERVACAO_SEGURANCA' OR jsonb_typeof(p->'payload') IS DISTINCT FROM 'string' THEN RETURN false; END IF;
 p:=(p->>'payload')::jsonb;
 IF p->>'roundType' IS DISTINCT FROM 'RONDA_EXPRESSA' THEN RETURN false; END IF;
 refs:=p->'photoAssets';
 IF jsonb_typeof(refs) IS DISTINCT FROM 'array' OR jsonb_array_length(refs)>2 THEN RETURN false; END IF;
 RETURN EXISTS(SELECT 1 FROM jsonb_array_elements(refs) x WHERE x->>'assetId'=a::text
 AND x->>'mime'=m AND x->>'sha256'=h AND x->>'size'=n::text AND x->>'slot' IN ('1','2'));
EXCEPTION WHEN invalid_text_representation OR invalid_parameter_value THEN RETURN false;
END $$;
REVOKE ALL ON FUNCTION auditar_sst.ronda_photo_allowed_v1(uuid,text,uuid,text,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.ronda_photo_allowed_v1(uuid,text,uuid,text,text,integer) TO auditar_sst_api;
