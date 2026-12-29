BEGIN;

-- Reverses 20261229-technician-agenda.sql. Refuses while any task exists, so no
-- agenda data is lost silently: export and clear the tasks first.
DO $$BEGIN
 IF to_regclass('auditar_sst.technician_agenda_v1') IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.technician_agenda_v1) THEN
  RAISE EXCEPTION 'technician agenda still has tasks' USING ERRCODE='55000';
 END IF;
END$$;
DROP FUNCTION IF EXISTS auditar_sst.technician_agenda_v1(text,jsonb);
DROP FUNCTION IF EXISTS auditar_sst.technician_agenda_public_v1(uuid);
DROP TABLE IF EXISTS auditar_sst.technician_agenda_events_v1;
DROP TABLE IF EXISTS auditar_sst.technician_agenda_v1;

COMMIT;
