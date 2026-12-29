BEGIN;
-- Refuse destructive rollback if any shared records remain; export/review first.
DO $$BEGIN
 IF to_regclass('auditar_sst.technician_worksite_followup_v1') IS NOT NULL THEN
  IF EXISTS(SELECT 1 FROM auditar_sst.technician_worksite_followup_v1) THEN
   RAISE EXCEPTION 'technician_worksite_followup_v1 still has shared records' USING ERRCODE='55000';
  END IF;
 END IF;
END$$;
DROP FUNCTION IF EXISTS auditar_sst.technician_worksite_followup_v1(text,jsonb);
DROP TABLE IF EXISTS auditar_sst.technician_worksite_followup_v1;
COMMIT;
