CREATE TABLE IF NOT EXISTS auditar_sst.panel_update_email_oidc_runs_v1(run_key text PRIMARY KEY,started_at timestamptz NOT NULL DEFAULT now(),verified_at timestamptz,attempts integer NOT NULL DEFAULT 0 CHECK(attempts BETWEEN 0 AND 10),pending_id uuid,closed boolean NOT NULL DEFAULT false);

ALTER TABLE auditar_sst.panel_update_email_oidc_runs_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.panel_update_email_oidc_runs_v1 FROM PUBLIC,auditar_sst_api,auditar_panel_mail_worker,auditar_panel_mail_login;

CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_oidc_v1(r text,op text,p jsonb DEFAULT '{}'::jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
DECLARE v auditar_sst.panel_update_email_oidc_runs_v1%ROWTYPE; result jsonb; stage text; jid uuid; accepted boolean;
BEGIN
 IF r IS NULL OR r !~ '^[0-9]{1,20}:[0-9]{1,6}$' OR op NOT IN ('health','claim','finish') OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid worker request' USING ERRCODE='22023'; END IF;
 INSERT INTO auditar_sst.panel_update_email_oidc_runs_v1(run_key) VALUES(r) ON CONFLICT DO NOTHING;
 SELECT * INTO v FROM auditar_sst.panel_update_email_oidc_runs_v1 WHERE run_key=r FOR UPDATE;
 IF v.closed OR v.started_at<now()-interval '10 minutes' THEN RAISE EXCEPTION 'run closed' USING ERRCODE='42501'; END IF;
 IF op='health' THEN
  stage:=p->>'stage';
  IF stage IS NULL OR stage NOT IN ('ready','smtp_verified','processed','failed') OR (p-'stage')<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid stage' USING ERRCODE='22023'; END IF;
  IF stage='smtp_verified' THEN UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET verified_at=now() WHERE run_key=r;
  ELSIF stage='processed' THEN IF v.pending_id IS NOT NULL THEN RAISE EXCEPTION 'unfinished claim' USING ERRCODE='42501'; END IF; UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET closed=true WHERE run_key=r;
  ELSIF stage='failed' THEN UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET closed=true WHERE run_key=r; END IF;
  RETURN auditar_sst.panel_update_email_worker_check_v1(stage);
 ELSIF op='claim' THEN
  IF p<>'{}'::jsonb OR v.verified_at IS NULL OR v.verified_at<now()-interval '5 minutes' OR v.pending_id IS NOT NULL OR v.attempts>=10 THEN RAISE EXCEPTION 'claim not permitted' USING ERRCODE='42501'; END IF;
  result:=auditar_sst.panel_update_email_claim_v1();
  UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET attempts=attempts+1,pending_id=CASE WHEN result->>'state'='claimed' THEN (result->>'id')::uuid ELSE NULL END WHERE run_key=r;
  RETURN result;
 ELSE
  IF (p-ARRAY['id','accepted'])<>'{}'::jsonb OR jsonb_typeof(p->'accepted') IS DISTINCT FROM 'boolean' OR coalesce(p->>'id','') !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid completion' USING ERRCODE='22023'; END IF;
  jid:=(p->>'id')::uuid; accepted:=(p->>'accepted')::boolean;
  IF v.pending_id IS DISTINCT FROM jid THEN RAISE EXCEPTION 'claim not owned' USING ERRCODE='42501'; END IF;
  IF NOT auditar_sst.panel_update_email_finish_v1(jid,accepted,CASE WHEN accepted THEN 'auditar-panel-'||jid::text ELSE NULL END) THEN RAISE EXCEPTION 'claim unavailable' USING ERRCODE='42501'; END IF;
  UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET pending_id=NULL WHERE run_key=r;
  RETURN jsonb_build_object('ok',true);
 END IF;
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_oidc_v1(text,text,jsonb) FROM PUBLIC,auditar_sst_api;

GRANT EXECUTE ON FUNCTION auditar_sst.panel_update_email_oidc_v1(text,text,jsonb) TO auditar_panel_mail_worker;
