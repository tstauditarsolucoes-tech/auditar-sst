-- Same psql session after archive-checks.sql and archive rollback migration.
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.ok(jsonb_array_length(pg_temp.mr('read_many',NULL,jsonb_build_array(:'A'))->'records'->:'A'->'documents')=0,'rollback keeps archived records hidden');
SELECT pg_temp.ok((SELECT m.archived_at IS NOT NULL AND m.archived_by IS NOT NULL FROM auditar_sst.original_management_records_v1 m JOIN archive_target t USING(id)),'rollback retains history');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('archive',%L,%L)$$,:'A',(SELECT payload FROM archive_target)),'22023');
SELECT 'management archive rollback checks passed' AS result;
