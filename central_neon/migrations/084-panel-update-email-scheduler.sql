CREATE TABLE IF NOT EXISTS auditar_sst.panel_update_email_worker_health_v1(singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),checked_at timestamptz NOT NULL,smtp_verified_at timestamptz,last_result text NOT NULL CHECK(last_result IN ('ready','smtp_verified','processed','failed')));

ALTER TABLE auditar_sst.panel_update_email_worker_health_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.panel_update_email_worker_health_v1 FROM PUBLIC,auditar_sst_api,auditar_panel_mail_worker,auditar_panel_mail_login;

CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_worker_check_v1(stage text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
DECLARE due bigint; verified timestamptz;
BEGIN
 IF stage NOT IN ('ready','smtp_verified','processed','failed') OR stage IS NULL THEN RAISE EXCEPTION 'invalid worker stage' USING ERRCODE='22023'; END IF;
 INSERT INTO auditar_sst.panel_update_email_worker_health_v1(singleton,checked_at,smtp_verified_at,last_result) VALUES(true,now(),CASE WHEN stage='smtp_verified' THEN now() ELSE NULL END,stage)
 ON CONFLICT(singleton) DO UPDATE SET checked_at=excluded.checked_at,smtp_verified_at=CASE WHEN stage='smtp_verified' THEN now() WHEN stage='failed' THEN NULL ELSE auditar_sst.panel_update_email_worker_health_v1.smtp_verified_at END,last_result=excluded.last_result;
 SELECT count(*) INTO due FROM auditar_sst.panel_update_email_queue_v1 WHERE (status='waiting_provider' AND available_at<=now()) OR (status='sending' AND claimed_at<now()-interval '15 minutes');
 SELECT smtp_verified_at INTO verified FROM auditar_sst.panel_update_email_worker_health_v1 WHERE singleton;
 RETURN jsonb_build_object('ok',true,'due',due,'smtpVerifiedRecently',coalesce(verified>now()-interval '24 hours',false));
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_worker_check_v1(text) FROM PUBLIC,auditar_sst_api;

GRANT EXECUTE ON FUNCTION auditar_sst.panel_update_email_worker_check_v1(text) TO auditar_panel_mail_worker;
