CREATE TABLE IF NOT EXISTS auditar_sst.native_login_limits_v1(
 bucket text PRIMARY KEY CHECK(bucket ~ '^(ip|account|global):[a-f0-9]{64}$'),
 window_start timestamptz NOT NULL,
 attempts integer NOT NULL CHECK(attempts BETWEEN 1 AND 100001)
);
ALTER TABLE auditar_sst.native_login_limits_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.native_login_limits_v1 FROM PUBLIC,auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.native_login_allow_v1(p_ip text,p_account text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE k text; cap integer; n integer; w timestamptz:=date_bin(interval '10 minutes',clock_timestamp(),timestamptz '2020-01-01 00:00:00+00'); allowed boolean:=true;
BEGIN
 IF p_ip IS NULL OR p_ip !~ '^[a-f0-9]{64}$' OR p_account IS NULL OR p_account !~ '^[a-f0-9]{64}$' THEN RETURN false; END IF;
 -- Global first, bounding new bucket creation even under distributed abuse.
 FOR k,cap IN SELECT * FROM (VALUES ('global:'||repeat('0',64),300),('ip:'||p_ip,30),('account:'||p_account,10)) AS v(key,quota)
 LOOP
  INSERT INTO auditar_sst.native_login_limits_v1 AS l(bucket,window_start,attempts) VALUES(k,w,1)
  ON CONFLICT(bucket) DO UPDATE SET
   window_start=greatest(l.window_start,excluded.window_start),
   attempts=CASE WHEN l.window_start<excluded.window_start THEN 1 ELSE least(l.attempts+1,100001) END
  RETURNING attempts INTO n;
  IF n>cap THEN allowed:=false; EXIT; END IF;
 END LOOP;
 RETURN allowed;
END $$;
REVOKE ALL ON FUNCTION auditar_sst.native_login_allow_v1(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.native_login_allow_v1(text,text) TO auditar_sst_api;
