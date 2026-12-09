DO $role$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='auditar_panel_mail_worker') THEN CREATE ROLE auditar_panel_mail_worker NOLOGIN NOINHERIT; END IF; END $role$;

ALTER TABLE auditar_sst.panel_update_email_queue_v1 ADD COLUMN IF NOT EXISTS claimed_at timestamptz, ADD COLUMN IF NOT EXISTS provider_message_id text, ADD COLUMN IF NOT EXISTS delivery_note text;

CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_claim_v1() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
DECLARE q auditar_sst.panel_update_email_queue_v1%ROWTYPE; addr text;
BEGIN
 -- Never replay a message after an uncertain network or logging failure.
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status='failed',delivery_note='unconfirmed_no_retry',updated_at=now() WHERE status='sending' AND claimed_at<now()-interval '15 minutes';
 SELECT * INTO q FROM auditar_sst.panel_update_email_queue_v1 WHERE status='waiting_provider' AND available_at<=now() ORDER BY available_at,id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','empty'); END IF;
 -- Only send recent notices; do not flood clients with old backlog on activation.
 IF q.created_at<now()-interval '48 hours' THEN
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status='cancelled',delivery_note='expired_backlog',updated_at=now() WHERE id=q.id; RETURN jsonb_build_object('state','skipped'); END IF;
 SELECT n.email INTO addr FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role='cliente' JOIN auditar_sst.memberships m ON m.identity_id=i.id AND m.company_id=q.company_id AND m.active AND m.role IN ('client','company_admin') JOIN neon_auth."user" n ON n.id::text=i.auth_subject AND n."emailVerified" AND NOT coalesce(n.banned,false)
 JOIN auditar_sst.companies c ON c.id=q.company_id AND c.active JOIN auditar_sst.panel_update_email_settings_v1 s ON s.company_id=c.id AND s.enabled
 WHERE i.id=q.recipient_id AND i.active AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived)
 AND n.email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' AND n.email !~* '\.local$'
 AND EXISTS(SELECT 1 FROM unnest(q.kinds) k WHERE (k IN ('report','document') AND l.permissions->'relatorios'='true'::jsonb) OR (k IN ('finding','action','correction') AND l.permissions->'naoConformidades'='true'::jsonb) OR (k='message' AND l.permissions->'tratativas'='true'::jsonb AND l.permissions->'naoConformidades'='true'::jsonb));
 IF addr IS NULL THEN UPDATE auditar_sst.panel_update_email_queue_v1 SET status='cancelled',delivery_note='recipient_no_longer_eligible',updated_at=now() WHERE id=q.id; RETURN jsonb_build_object('state','skipped'); END IF;
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status='sending',claimed_at=now(),updated_at=now() WHERE id=q.id;
 RETURN jsonb_build_object('state','claimed','id',q.id,'to',addr);
END $fn$;

CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_finish_v1(k uuid,accepted boolean,provider_id text) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
BEGIN
 IF k IS NULL OR accepted IS NULL OR (accepted AND (provider_id IS NULL OR provider_id !~ '^[a-zA-Z0-9_-]{1,128}$')) OR (NOT accepted AND provider_id IS NOT NULL) THEN RAISE EXCEPTION 'invalid result' USING ERRCODE='22023'; END IF;
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status=CASE WHEN accepted THEN 'sent' ELSE 'failed' END,provider_message_id=provider_id,delivery_note=CASE WHEN accepted THEN 'provider_accepted' ELSE 'unconfirmed_no_retry' END,sent_at=CASE WHEN accepted THEN now() ELSE NULL END,updated_at=now() WHERE id=k AND status='sending';
 RETURN FOUND;
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_claim_v1(),auditar_sst.panel_update_email_finish_v1(uuid,boolean,text) FROM PUBLIC,auditar_sst_api;

GRANT USAGE ON SCHEMA auditar_sst TO auditar_panel_mail_worker;

GRANT EXECUTE ON FUNCTION auditar_sst.panel_update_email_claim_v1(),auditar_sst.panel_update_email_finish_v1(uuid,boolean,text) TO auditar_panel_mail_worker;
