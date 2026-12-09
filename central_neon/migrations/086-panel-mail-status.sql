CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_admin_v1(c uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.panel_session_v1()->>'role'; enabled_now boolean; result jsonb;
BEGIN
 IF a IS NULL OR r IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF c IS NOT NULL THEN PERFORM auditar_sst.original_visible_catalog_v1(c,false); IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF; END IF;
 IF p IS NOT NULL THEN
 IF c IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-'enabled')<>'{}'::jsonb OR jsonb_typeof(p->'enabled') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'invalid setting' USING ERRCODE='22023'; END IF;
 enabled_now:=(p->>'enabled')::boolean;
 INSERT INTO auditar_sst.panel_update_email_settings_v1(company_id,enabled,updated_by) VALUES(c,enabled_now,a) ON CONFLICT(company_id) DO UPDATE SET enabled=excluded.enabled,updated_by=a,updated_at=now();
 IF NOT enabled_now THEN UPDATE auditar_sst.panel_update_email_queue_v1 SET status='cancelled',updated_at=now() WHERE company_id=c AND status IN ('waiting_provider','failed'); END IF;
 INSERT INTO auditar_sst.panel_update_email_setting_events_v1(company_id,actor_id,enabled) VALUES(c,a,enabled_now);
 END IF;
 WITH allowed AS (SELECT co.id,co.name,coalesce(s.enabled,false) enabled FROM auditar_sst.companies co LEFT JOIN auditar_sst.panel_update_email_settings_v1 s ON s.company_id=co.id WHERE co.active AND (c IS NULL OR co.id=c) AND auditar_sst.staff_access(a,co.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=co.id AND z.archived)),
 scoped AS (SELECT q.id,q.company_id AS "companyId",co.name AS "companyName",q.kinds,q.event_count AS "eventCount",q.status,q.created_at AS "createdAt",q.available_at AS "availableAt",q.sent_at AS "sentAt" FROM allowed co JOIN auditar_sst.panel_update_email_queue_v1 q ON q.company_id=co.id),
 counts AS (SELECT status,count(*) n FROM scoped GROUP BY status)
 SELECT jsonb_build_object('ok',true,'deliveryConfigured',coalesce((SELECT h.smtp_verified_at>now()-interval '24 hours' AND h.last_result IN ('smtp_verified','processed','ready') FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),false),'deliveryLastCheckedAt',(SELECT h.checked_at FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),'deliveryLastVerifiedAt',(SELECT h.smtp_verified_at FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),'deliveryLastResult',coalesce((SELECT h.last_result FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),'not_checked'),'companyId',c,'companies',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name),'[]'::jsonb) FROM allowed x),'counts',coalesce((SELECT jsonb_object_agg(status,n) FROM counts),'{}'::jsonb),'items',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."createdAt" DESC),'[]'::jsonb) FROM (SELECT * FROM scoped ORDER BY "createdAt" DESC,id LIMIT 100)x)) INTO result;
 RETURN result;
END $function$;
