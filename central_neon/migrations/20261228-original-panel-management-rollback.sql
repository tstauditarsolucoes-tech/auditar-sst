-- Rollback of 20261228-original-panel-management.sql. Management records
-- saved in the panel are discarded; take a copy first if they must be kept.
BEGIN;
DROP FUNCTION IF EXISTS auditar_sst.treatment_inbox_v1(uuid);
DROP FUNCTION IF EXISTS auditar_sst.original_management_record_v1(text,uuid,jsonb);
DROP TABLE IF EXISTS auditar_sst.original_management_records_v1;
COMMIT;
