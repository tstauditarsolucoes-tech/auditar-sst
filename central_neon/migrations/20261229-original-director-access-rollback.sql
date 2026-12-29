-- Disable access; preserve history/identity, no client or staff role was created.
BEGIN;
DROP FUNCTION IF EXISTS auditar_sst.original_director_v1(text,jsonb);
DELETE FROM auditar_sst.original_director_sessions_v1;
COMMIT;
