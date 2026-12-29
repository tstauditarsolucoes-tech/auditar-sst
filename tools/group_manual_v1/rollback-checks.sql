-- Same disposable database, after checks.sql and rollback migration.
SELECT pg_temp.ok(to_regprocedure('auditar_sst.original_group_manual_v1(text,jsonb)') IS NULL,'manual function disabled');
SELECT pg_temp.ok((SELECT count(*)=8 FROM auditar_sst.original_group_manual_records_v1),'manual history retained');
SELECT pg_temp.ok((SELECT count(*)=8 FROM auditar_sst.original_group_manual_media_v1),'R2 manifests retained');
SELECT 'manual group rollback checks passed' AS result;
