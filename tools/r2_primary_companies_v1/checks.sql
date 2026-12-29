-- Behaviour checks after 20261229-r2-primary-companies.sql on the local bed.
-- psql -v state=s0 (production-like start) or -v state=s1 (homologation-like start).
-- Expects public.expected(kind,name,md5) written by run.sh from build.py.
\set ON_ERROR_STOP on
\if :{?mutant}
\else
\set mutant 0
\endif
CREATE SCHEMA t;
CREATE TABLE t.results(n serial PRIMARY KEY, name text, ok boolean, detail text);
CREATE FUNCTION t.ok(name text, cond boolean, detail text DEFAULT NULL) RETURNS void LANGUAGE sql AS
 $$ INSERT INTO t.results(name,ok,detail) VALUES(name,coalesce(cond,false),detail) $$;
CREATE FUNCTION t.err(name text, stmt text, code text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE got text;
BEGIN
 BEGIN EXECUTE stmt; got:='no error';
 EXCEPTION WHEN OTHERS THEN got:=SQLSTATE; END;
 INSERT INTO t.results(name,ok,detail) VALUES(name,got=code,'expected '||code||', got '||got);
END $$;
-- Real bytes for every asset, so the way back can restore each one.
CREATE FUNCTION t.b(aid uuid, n integer) RETURNS bytea LANGUAGE sql IMMUTABLE AS
 $$ SELECT convert_to(rpad(aid::text,n,'.'),'UTF8') $$;
CREATE FUNCTION t.put(c uuid, aid uuid, n integer, mode text DEFAULT 'reserve') RETURNS jsonb LANGUAGE sql AS
 $$ SELECT auditar_sst.r2_primary_internal_v1(c,'insp-1','photo',aid,'image/jpeg',encode(sha256(t.b(aid,n)),'hex'),n,mode) $$;
CREATE FUNCTION t.md5(sig text) RETURNS text LANGUAGE sql AS
 $$ SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure(sig) $$;
SELECT set_config('test.actor','11111111-1111-4111-8111-111111111111',false),
       set_config('test.staff','on',false), set_config('test.media','on',false), set_config('test.role','technician',false);
\set A '''aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'''
\set B '''bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'''
\set Q '''edc46cd9-3b25-4b80-9a01-21218d7def89'''

-- Structure. Mutation runs (-v mutant=1) skip the hash check, which would catch every mutant.
SELECT t.ok('new function hashes', :'mutant'='1' OR ( t.md5('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)')=(SELECT md5 FROM public.expected WHERE kind='new' AND name='a')
 AND t.md5('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)')=(SELECT md5 FROM public.expected WHERE kind='new' AND name='b')
 AND t.md5('auditar_sst.r2_primary_enabled_v1(uuid)')=(SELECT md5 FROM public.expected WHERE kind='new' AND name='e')));
SELECT t.ok('three functions: definer, API may run, public may not', (SELECT count(*) FROM pg_proc WHERE oid IN (
  to_regprocedure('auditar_sst.r2_primary_internal_v1(uuid,text,text,uuid,text,text,integer,text)'),
  to_regprocedure('auditar_sst.r2_primary_internal_restore_v1(uuid,text,text,uuid,bytea)'),
  to_regprocedure('auditar_sst.r2_primary_enabled_v1(uuid)'))
 AND prosecdef AND has_function_privilege('auditar_sst_api',oid,'EXECUTE') AND NOT has_function_privilege('public',oid,'EXECUTE'))=3);
SELECT t.ok('both tables closed to API and public', NOT has_table_privilege('auditar_sst_api','auditar_sst.r2_primary_companies_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 AND NOT has_table_privilege('public','auditar_sst.r2_primary_companies_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 AND NOT has_table_privilege('auditar_sst_api','auditar_sst.r2_primary_settings_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
 AND NOT has_table_privilege('public','auditar_sst.r2_primary_settings_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'));
SELECT t.ok('row security on both tables', (SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN ('auditar_sst.r2_primary_companies_v1'::regclass,'auditar_sst.r2_primary_settings_v1'::regclass)));
SELECT t.ok('total quota starts at 512 MiB', (SELECT total_quota_bytes FROM auditar_sst.r2_primary_settings_v1)=536870912);
SELECT t.ok('list starts with the QA fixture only on homologation', CASE WHEN :'state'='s1'
 THEN (SELECT array_agg(company_id::text||':'||quota_bytes) FROM auditar_sst.r2_primary_companies_v1)=ARRAY[:Q||':31457280']
 ELSE NOT EXISTS(SELECT 1 FROM auditar_sst.r2_primary_companies_v1) END);
SELECT t.ok('copied functions as expected', (SELECT count(*) FROM public.expected e
 JOIN pg_proc p ON p.proname=e.name JOIN pg_namespace s ON s.oid=p.pronamespace AND s.nspname='auditar_sst'
 WHERE e.kind='after_'||:'state' AND md5(p.prosrc)=e.md5)=8);
SELECT t.ok('storage rule present', EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='auditar_sst.private_media_pilot_v1'::regclass AND conname='private_media_storage_v1'));
SELECT t.err('quota above 1 GiB refused', $$INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes) VALUES('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',1073741825)$$,'23514');
SELECT t.err('quota under 1 MiB refused', $$INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes) VALUES('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',1048575)$$,'23514');
SELECT t.err('total above 9 GiB refused', $$UPDATE auditar_sst.r2_primary_settings_v1 SET total_quota_bytes=9663676417$$,'23514');
SELECT t.err('second settings row refused', $$INSERT INTO auditar_sst.r2_primary_settings_v1 VALUES(false,1048576)$$,'23514');

-- Authorized company.
INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes,note) VALUES(:A,2097152,'teste local');
SELECT t.ok('enabled for a listed company with access', auditar_sst.r2_primary_enabled_v1(:A));
SELECT t.ok('not enabled outside the list', NOT auditar_sst.r2_primary_enabled_v1(:B));
SELECT set_config('test.staff',:B,false);
SELECT t.ok('not enabled without access to that company', NOT auditar_sst.r2_primary_enabled_v1(:A));
SELECT set_config('test.staff','on',false);

SELECT t.ok('first reservation creates an R2-only row', (SELECT r->>'legacy'='false' AND r->>'created'='true' AND r->>'verified'='false' AND r->>'provider'='cloudflare-r2'
 FROM t.put(:A,'a0000000-0000-4000-8000-000000000001',1000) r));
SELECT t.ok('repeating the reservation creates nothing', (SELECT r->>'created'='false' FROM t.put(:A,'a0000000-0000-4000-8000-000000000001',1000) r));
SELECT t.ok('verification recorded', (SELECT r->>'verified'='true' FROM t.put(:A,'a0000000-0000-4000-8000-000000000001',1000,'record_verified') r));
SELECT t.ok('row keeps only metadata', (SELECT data IS NULL AND r2_size_bytes=1000 FROM auditar_sst.private_media_pilot_v1 WHERE asset_id='a0000000-0000-4000-8000-000000000001'));
SELECT t.err('verification without reservation refused', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000002',1000,'record_verified')$$,'23514');
SELECT t.err('company outside the list cannot create', $$SELECT t.put('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','b0000000-0000-4000-8000-000000000001',1000)$$,'42501');
SELECT t.err('invalid mode', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000003',1000,'write')$$,'22023');
SELECT t.err('size zero', $$SELECT auditar_sst.r2_primary_internal_v1('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','insp-1','photo','a0000000-0000-4000-8000-000000000003','image/jpeg',repeat('a',64),0,'reserve')$$,'22023');
SELECT t.err('Ronda record refused', $$SELECT auditar_sst.r2_primary_internal_v1('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','ronda-x','photo','a0000000-0000-4000-8000-000000000003','image/jpeg',repeat('a',64),40,'reserve')$$,'22023');
SELECT set_config('test.actor','',false);
SELECT t.err('no actor', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000003',1000)$$,'42501');
SELECT set_config('test.actor','11111111-1111-4111-8111-111111111111',false), set_config('test.staff','',false);
SELECT t.err('no access to the company', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000003',1000)$$,'42501');
SELECT set_config('test.staff','on',false), set_config('test.media','',false);
SELECT t.err('media of that record not allowed', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000003',1000)$$,'42501');
SELECT set_config('test.media','on',false);
SELECT t.err('same asset with other size is a conflict', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000001',1001)$$,'23505');

-- Company quota (2 MiB = 2097152): 1000 used.
SELECT t.ok('reservation inside the quota', (SELECT r->>'created'='true' FROM t.put(:A,'a0000000-0000-4000-8000-000000000004',1500000) r));
SELECT t.err('reservation over the company quota', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000005',600000)$$,'54000');
SELECT t.ok('reservation up to the company quota', (SELECT r->>'created'='true' FROM t.put(:A,'a0000000-0000-4000-8000-000000000006',590000) r));
SELECT t.ok('reservation exactly to the company quota', (SELECT r->>'created'='true' FROM t.put(:A,'a0000000-0000-4000-8000-000000000008',6152) r));

-- Total quota: 3 MiB with A at 2097152.
UPDATE auditar_sst.r2_primary_settings_v1 SET total_quota_bytes=3145728;
INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes) VALUES(:B,2097152);
SELECT t.ok('second company inside the total', (SELECT r->>'created'='true' FROM t.put(:B,'b0000000-0000-4000-8000-000000000002',1000000) r));
SELECT t.ok('reservation exactly to the total quota', (SELECT r->>'created'='true' FROM t.put(:B,'b0000000-0000-4000-8000-000000000004',48576) r));
SELECT t.err('second company over the total, inside its own quota', $$SELECT t.put('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','b0000000-0000-4000-8000-000000000003',100000)$$,'54000');
DELETE FROM auditar_sst.r2_primary_settings_v1;
SELECT t.err('no total quota configured refuses new assets', $$SELECT t.put('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','b0000000-0000-4000-8000-000000000003',1000)$$,'54000');
INSERT INTO auditar_sst.r2_primary_settings_v1(singleton,total_quota_bytes) VALUES(true,9663676416);
SELECT t.ok('9 GiB total accepted', (SELECT r->>'created'='true' FROM t.put(:B,'b0000000-0000-4000-8000-000000000003',1000) r));

-- Bytes already in the database count against the company quota, Ronda included.
INSERT INTO auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id,mime,checksum,data,created_by)
 VALUES(:B,'insp-1','photo','b0000000-0000-4000-8000-000000000010','image/jpeg',encode(sha256(t.b('b0000000-0000-4000-8000-000000000010',40)),'hex'),
  t.b('b0000000-0000-4000-8000-000000000010',40),'11111111-1111-4111-8111-111111111111');
SELECT t.ok('legacy asset answers as legacy', (SELECT r->>'legacy'='true' FROM t.put(:B,'b0000000-0000-4000-8000-000000000010',40) r));
SELECT t.err('legacy asset is never verified as R2-only', $$SELECT t.put('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','b0000000-0000-4000-8000-000000000010',40,'record_verified')$$,'23514');
INSERT INTO auditar_sst.ronda_private_media_v1(company_id,record_id,asset_id,mime,checksum,data,created_by)
 VALUES(:B,'ronda-00000000-0000-4000-8000-000000000000','b0000000-0000-4000-8000-000000000011','image/jpeg',
  encode(sha256(t.b('b0000000-0000-4000-8000-000000000011',1000000)),'hex'),t.b('b0000000-0000-4000-8000-000000000011',1000000),'11111111-1111-4111-8111-111111111111');
SELECT t.err('Ronda bytes count against the company quota', $$SELECT t.put('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','b0000000-0000-4000-8000-000000000012',100000)$$,'54000');

-- Other R2 copies of the company (published reports, receipts without a media row) count too.
INSERT INTO auditar_sst.companies VALUES('cccccccc-cccc-4ccc-8ccc-cccccccccccc','Terceira empresa (teste local)');
INSERT INTO auditar_sst.r2_primary_companies_v1(company_id,quota_bytes) VALUES('cccccccc-cccc-4ccc-8ccc-cccccccccccc',1048576);
INSERT INTO auditar_sst.r2_shadow_receipts_v1(company_id,object_key,sha256,size_bytes,reserved_by)
 VALUES('cccccccc-cccc-4ccc-8ccc-cccccccccccc','companies/cccccccc-cccc-4ccc-8ccc-cccccccccccc/reports/published.pdf',repeat('c',64),3000000,'11111111-1111-4111-8111-111111111111');
SELECT t.err('other R2 copies count against the company quota', $$SELECT t.put('cccccccc-cccc-4ccc-8ccc-cccccccccccc','c0000000-0000-4000-8000-000000000001',1000)$$,'54000');

-- Leaving the list stops new assets only.
DELETE FROM auditar_sst.r2_primary_companies_v1 WHERE company_id=:A;
SELECT t.ok('not enabled after leaving the list', NOT auditar_sst.r2_primary_enabled_v1(:A));
SELECT t.err('no new asset after leaving the list', $$SELECT t.put('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','a0000000-0000-4000-8000-000000000007',1000)$$,'42501');
SELECT t.ok('a reserved asset can still be repeated', (SELECT r->>'created'='false' FROM t.put(:A,'a0000000-0000-4000-8000-000000000006',590000) r));
SELECT t.ok('a reserved asset can still be verified', (SELECT r->>'verified'='true' FROM t.put(:A,'a0000000-0000-4000-8000-000000000006',590000,'record_verified') r));

-- Way back for one asset.
SELECT t.err('only an administrator restores', $$SELECT auditar_sst.r2_primary_internal_restore_v1('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','insp-1','photo','a0000000-0000-4000-8000-000000000001',t.b('a0000000-0000-4000-8000-000000000001',1000))$$,'42501');
SELECT set_config('test.role','auditar_admin',false);
SELECT t.err('wrong bytes are not restored', $$SELECT auditar_sst.r2_primary_internal_restore_v1('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','insp-1','photo','a0000000-0000-4000-8000-000000000001',t.b('a0000000-0000-4000-8000-000000000009',1000))$$,'23514');
SELECT t.ok('restore works for a company that left the list', auditar_sst.r2_primary_internal_restore_v1(:A,'insp-1','photo','a0000000-0000-4000-8000-000000000001',t.b('a0000000-0000-4000-8000-000000000001',1000)));
SELECT t.ok('restored row has the bytes back', (SELECT data=t.b(asset_id,1000) AND r2_size_bytes IS NULL FROM auditar_sst.private_media_pilot_v1 WHERE asset_id='a0000000-0000-4000-8000-000000000001'));
SELECT t.ok('restoring again only compares', auditar_sst.r2_primary_internal_restore_v1(:A,'insp-1','photo','a0000000-0000-4000-8000-000000000001',t.b('a0000000-0000-4000-8000-000000000001',1000)));
SELECT t.ok('receipt kept after restore', EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=:A AND object_key LIKE '%/a0000000-0000-4000-8000-000000000001/%'));
SELECT set_config('test.actor','',false);
SELECT t.err('restore without actor', $$SELECT auditar_sst.r2_primary_internal_restore_v1('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','insp-1','photo','a0000000-0000-4000-8000-000000000004',t.b('a0000000-0000-4000-8000-000000000004',1500000))$$,'42501');
SELECT set_config('test.actor','11111111-1111-4111-8111-111111111111',false), set_config('test.role','technician',false);

SELECT n, name, ok, detail FROM t.results WHERE NOT ok ORDER BY n;
SELECT 'RESULT '||count(*) FILTER (WHERE ok)||'/'||count(*) AS result FROM t.results;
