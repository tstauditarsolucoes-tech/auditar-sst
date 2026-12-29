-- Disable the new feature without deleting records, reservations, receipts,
-- or private R2 objects. Reapply the forward migration to restore it.
BEGIN;
DROP FUNCTION IF EXISTS auditar_sst.original_group_manual_v1(text,jsonb);
COMMIT;
