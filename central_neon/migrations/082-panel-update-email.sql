CREATE TABLE IF NOT EXISTS auditar_sst.panel_update_email_settings_v1(company_id uuid PRIMARY KEY REFERENCES auditar_sst.companies(id),enabled boolean NOT NULL DEFAULT false,updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id),updated_at timestamptz NOT NULL DEFAULT now());

CREATE TABLE IF NOT EXISTS auditar_sst.panel_update_email_queue_v1(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),recipient_id uuid NOT NULL REFERENCES auditar_sst.identities(id),bucket timestamptz NOT NULL,available_at timestamptz NOT NULL,kinds text[] NOT NULL,event_count integer NOT NULL DEFAULT 1 CHECK(event_count>0),status text NOT NULL DEFAULT 'waiting_provider' CHECK(status IN ('waiting_provider','sending','sent','failed','cancelled')),created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),sent_at timestamptz,UNIQUE(company_id,recipient_id,bucket));

ALTER TABLE auditar_sst.panel_update_email_settings_v1 ENABLE ROW LEVEL SECURITY;

ALTER TABLE auditar_sst.panel_update_email_queue_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.panel_update_email_settings_v1,auditar_sst.panel_update_email_queue_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_enqueue_v1(c uuid,k text,perm text,topic text DEFAULT 'GERAL') RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
DECLARE slot timestamptz:=date_bin('30 minutes',statement_timestamp(),'2000-01-01 00:00+00'::timestamptz);
BEGIN
 IF k NOT IN ('report','finding','action','correction','document','message') OR perm NOT IN ('relatorios','naoConformidades','tratativas') THEN RETURN; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.panel_update_email_settings_v1 s JOIN auditar_sst.companies co ON co.id=s.company_id AND co.active WHERE s.company_id=c AND s.enabled) OR EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c AND z.archived) THEN RETURN; END IF;
 INSERT INTO auditar_sst.panel_update_email_queue_v1 AS q(company_id,recipient_id,bucket,available_at,kinds)
 SELECT DISTINCT c,i.id,slot,slot+interval '30 minutes',ARRAY[k] FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role='cliente' JOIN auditar_sst.memberships m ON m.identity_id=i.id AND m.company_id=c AND m.active AND m.role IN ('client','company_admin') JOIN neon_auth."user" n ON n.id::text=i.auth_subject AND n."emailVerified" AND NOT coalesce(n.banned,false)
 WHERE i.active AND i.id IS DISTINCT FROM auditar_sst.actor_id() AND l.permissions->perm='true'::jsonb AND (perm<>'tratativas' OR topic='GERAL' OR l.permissions->'naoConformidades'='true'::jsonb) AND n.email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' AND n.email !~* '\.local$'
 ON CONFLICT(company_id,recipient_id,bucket) DO UPDATE SET kinds=ARRAY(SELECT DISTINCT x FROM unnest(q.kinds||excluded.kinds) x ORDER BY x),event_count=q.event_count+1,updated_at=clock_timestamp() WHERE q.status='waiting_provider';
END $fn$;

CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_trigger_v1() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
DECLARE f uuid; p uuid;
BEGIN
 IF TG_TABLE_NAME='inspections' THEN
  IF NEW.status='published' AND (TG_OP='INSERT' OR ROW(NEW.status,NEW.title,NEW.site,NEW.inspected_at) IS DISTINCT FROM ROW(OLD.status,OLD.title,OLD.site,OLD.inspected_at)) THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'report','relatorios'); END IF;
 ELSIF TG_TABLE_NAME='findings' THEN
  IF NEW.status<>'archived' AND (TG_OP='INSERT' OR ROW(NEW.title,NEW.description,NEW.recommendation,NEW.priority,NEW.status,NEW.due_at) IS DISTINCT FROM ROW(OLD.title,OLD.description,OLD.recommendation,OLD.priority,OLD.status,OLD.due_at)) AND EXISTS(SELECT 1 FROM auditar_sst.inspections i WHERE i.company_id=NEW.company_id AND i.id=NEW.inspection_id AND i.status='published') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'finding','naoConformidades'); END IF;
 ELSIF TG_TABLE_NAME='finding_action_assignments_v1' THEN
  IF (TG_OP='INSERT' OR ROW(NEW.responsible,NEW.action_text) IS DISTINCT FROM ROW(OLD.responsible,OLD.action_text)) AND EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=NEW.company_id AND f.id=NEW.finding_id AND f.status<>'archived') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'action','naoConformidades'); END IF;
 ELSIF TG_TABLE_NAME='corrections' THEN
  IF NEW.status IN ('approved','rejected') AND (TG_OP='INSERT' OR NEW.status IS DISTINCT FROM OLD.status) AND EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=NEW.company_id AND f.id=NEW.finding_id AND f.status<>'archived') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'correction','naoConformidades'); END IF;
 ELSIF TG_TABLE_NAME='portal_media_links_v1' THEN
  IF NEW.kind IN ('pdf','report_pdf') AND EXISTS(SELECT 1 FROM auditar_sst.inspections i WHERE i.company_id=NEW.company_id AND i.id=NEW.inspection_id AND i.status='published') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'document','relatorios'); END IF;
 ELSIF TG_TABLE_NAME='treatment_events' THEN
  IF NEW.actor_role IN ('admin','tecnico') AND NEW.event->>'type' IN ('mensagem','resposta_tecnica','solicitar_verificacao','revisao_tecnica','eficacia_confirmada') AND (NEW.topic_id='GERAL' OR EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=NEW.company_id AND f.id::text=NEW.topic_id AND f.status<>'archived')) THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'message','tratativas',NEW.topic_id); END IF;
 END IF;
 RETURN NEW;
END $fn$;

DROP TRIGGER IF EXISTS panel_update_email_v1 ON auditar_sst.inspections;

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.inspections FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();

DROP TRIGGER IF EXISTS panel_update_email_v1 ON auditar_sst.findings;

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.findings FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();

DROP TRIGGER IF EXISTS panel_update_email_v1 ON auditar_sst.finding_action_assignments_v1;

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.finding_action_assignments_v1 FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();

DROP TRIGGER IF EXISTS panel_update_email_v1 ON auditar_sst.corrections;

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.corrections FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();

DROP TRIGGER IF EXISTS panel_update_email_v1 ON auditar_sst.portal_media_links_v1;

CREATE TRIGGER panel_update_email_v1 AFTER INSERT ON auditar_sst.portal_media_links_v1 FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();

DROP TRIGGER IF EXISTS panel_update_email_v1 ON auditar_sst.treatment_events;

CREATE TRIGGER panel_update_email_v1 AFTER INSERT ON auditar_sst.treatment_events FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();

CREATE TABLE IF NOT EXISTS auditar_sst.panel_update_email_setting_events_v1(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),enabled boolean NOT NULL,created_at timestamptz NOT NULL DEFAULT now());
ALTER TABLE auditar_sst.panel_update_email_setting_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.panel_update_email_setting_events_v1 FROM PUBLIC,auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.panel_update_email_admin_v1(c uuid DEFAULT NULL,p jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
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
 SELECT jsonb_build_object('ok',true,'deliveryConfigured',false,'companyId',c,'companies',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name),'[]'::jsonb) FROM allowed x),'counts',coalesce((SELECT jsonb_object_agg(status,n) FROM counts),'{}'::jsonb),'items',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."createdAt" DESC),'[]'::jsonb) FROM (SELECT * FROM scoped ORDER BY "createdAt" DESC,id LIMIT 100)x)) INTO result;
 RETURN result;
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_enqueue_v1(uuid,text,text,text),auditar_sst.panel_update_email_trigger_v1(),auditar_sst.panel_update_email_admin_v1(uuid,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.panel_update_email_admin_v1(uuid,jsonb) TO auditar_sst_api;
