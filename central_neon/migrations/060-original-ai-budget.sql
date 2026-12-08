-- Homologation: reserve a conservative number of upstream attempts before AI.
-- No payload, image, document, token or API key is stored.
CREATE TABLE IF NOT EXISTS auditar_sst.original_ai_budget_v1(
 bucket text PRIMARY KEY CHECK(bucket='global' OR bucket ~ '^user:[0-9a-f-]{36}$'),
 day_utc date NOT NULL,
 attempts integer NOT NULL CHECK(attempts BETWEEN 0 AND 10000)
);
ALTER TABLE auditar_sst.original_ai_budget_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.original_ai_budget_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.original_ai_reserve_v1(
 p_company uuid,p_attempts integer,p_global_cap integer,p_user_cap integer
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid; p jsonb; w date:=(clock_timestamp() AT TIME ZONE 'UTC')::date;
 g integer; u integer; k text;
BEGIN
 IF p_company IS NULL OR p_attempts IS NULL OR p_attempts NOT BETWEEN 1 AND 4
 OR p_global_cap IS NULL OR p_global_cap NOT BETWEEN 1 AND 1000
 OR p_user_cap IS NULL OR p_user_cap NOT BETWEEN 1 AND 100
 OR p_attempts>p_global_cap OR p_attempts>p_user_cap THEN RETURN false; END IF;
 a:=auditar_sst.actor_id(); IF a IS NULL THEN RETURN false; END IF;
 p:=auditar_sst.device_session();
 IF p->>'role' NOT IN ('admin','tecnico') OR NOT EXISTS(
 SELECT 1 FROM jsonb_array_elements(p->'companies') AS c
 WHERE c->>'id'=p_company::text AND c->>'role' IN ('technician','auditar_admin')
 ) THEN RETURN false; END IF;
 k:='user:'||a::text;
 -- Global lock first, so simultaneous instances cannot overrun either cap.
 INSERT INTO auditar_sst.original_ai_budget_v1 VALUES('global',w,0) ON CONFLICT DO NOTHING;
 SELECT CASE WHEN day_utc=w THEN attempts ELSE 0 END INTO g
 FROM auditar_sst.original_ai_budget_v1 WHERE bucket='global' FOR UPDATE;
 IF g+p_attempts>p_global_cap THEN RETURN false; END IF;
 INSERT INTO auditar_sst.original_ai_budget_v1 VALUES(k,w,0) ON CONFLICT DO NOTHING;
 SELECT CASE WHEN day_utc=w THEN attempts ELSE 0 END INTO u
 FROM auditar_sst.original_ai_budget_v1 WHERE bucket=k FOR UPDATE;
 IF u+p_attempts>p_user_cap THEN RETURN false; END IF;
 UPDATE auditar_sst.original_ai_budget_v1 SET day_utc=w,attempts=g+p_attempts WHERE bucket='global';
 UPDATE auditar_sst.original_ai_budget_v1 SET day_utc=w,attempts=u+p_attempts WHERE bucket=k;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION auditar_sst.original_ai_reserve_v1(uuid,integer,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_ai_reserve_v1(uuid,integer,integer,integer) TO auditar_sst_api;
