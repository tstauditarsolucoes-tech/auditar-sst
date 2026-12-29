-- Run in the same psql session AFTER stub.sql, original migration, archive migration,
-- and checks.sql. Disposable local Postgres only, never on real data.
SELECT pg_temp.as_(:'ADM');
CREATE TEMP TABLE archive_target AS
 SELECT id,company_id,type,updated_at,created_at,created_by,title,
  jsonb_build_object('id',id,'type',type,'updatedAt',updated_at) AS payload
 FROM auditar_sst.original_management_records_v1 WHERE type='document';
SELECT pg_temp.ok((SELECT count(*)=1 FROM archive_target),'archive fixture is unique');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('archive',%L,%L)$$,:'B',(SELECT payload FROM archive_target)),'P0002');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('archive',%L,%L)$$,:'A',(SELECT payload||'{"type":"agenda"}' FROM archive_target)),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('archive',%L,%L)$$,:'A',(SELECT payload||'{"updatedAt":"2000-01-01T00:00:00Z"}' FROM archive_target)),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('archive',%L,%L)$$,:'A',(SELECT payload||'{"updatedAt":"invalid"}' FROM archive_target)),'22023');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('archive',%L,%L)$$,:'A',(SELECT payload FROM archive_target)),'42501');
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.ok((SELECT pg_temp.mr('archive',company_id,payload)->>'changed'='true' FROM archive_target),'archive accepted');
SELECT pg_temp.ok((SELECT pg_temp.mr('archive',company_id,payload)->>'changed'='false' FROM archive_target),'repeat is idempotent');
SELECT pg_temp.ok((SELECT m.archived_at IS NOT NULL AND m.archived_by=auditar_sst.actor_id()
 AND m.updated_at=t.updated_at AND m.created_at=t.created_at AND m.created_by=t.created_by AND m.title=t.title
 FROM auditar_sst.original_management_records_v1 m JOIN archive_target t USING(id)),'record and attribution retained');
SELECT pg_temp.ok(jsonb_array_length(pg_temp.mr('read_many',NULL,jsonb_build_array(:'A'))->'records'->:'A'->'documents')=0,'archived hidden from admin');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('save',%L,%L)$$,:'A',jsonb_build_object('id',(SELECT id FROM archive_target),'type','document','title','Cannot edit','description','','status','aberto','priority','','dueDate','')),'P0002');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.ok(jsonb_array_length(pg_temp.mr('read_many',NULL,jsonb_build_array(:'A'))->'records'->:'A'->'documents')=0,'archived hidden from client');
-- Archiving client requests cannot reset the daily quota.
DO $$
DECLARE c uuid:='11111111-1111-4111-8111-111111111111'; i integer; a uuid;
BEGIN
 a:=auditar_sst.actor_id();
 FOR i IN 1..19 LOOP PERFORM pg_temp.mr('request',c,jsonb_build_object('title','Solicitação '||i,'description','','priority','normal')); END LOOP;
END $$;
SELECT pg_temp.as_(:'ADM');
SELECT pg_temp.ok((SELECT bool_and((pg_temp.mr('archive',company_id,jsonb_build_object('id',id,'type',type,'updatedAt',updated_at))->>'archived')::boolean)
 FROM auditar_sst.original_management_records_v1 WHERE type='request' AND title LIKE 'Solicitação %'),'archive requests');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.expect(format($$SELECT pg_temp.mr('request',%L,%L)$$,:'A',jsonb_build_object('title','Limite','description','','priority','normal')),'23514');
SELECT 'management archive checks passed' AS result;
