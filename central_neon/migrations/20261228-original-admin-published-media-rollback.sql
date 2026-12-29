-- No data or grants on existing functions were changed.
BEGIN;
DROP FUNCTION IF EXISTS auditar_sst.original_admin_published_media_v1(uuid,uuid,text,text,uuid);
COMMIT;
