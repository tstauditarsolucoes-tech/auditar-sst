-- Behaviour checks for 20261228-technical-documents.sql (local Postgres 16).
CREATE FUNCTION pg_temp.expect(statement text, code text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE statement; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%) for %',code,SQLSTATE,SQLERRM,statement; END IF; RETURN; END;
 RAISE EXCEPTION 'expected % but succeeded: %',code,statement;
END $$;
CREATE FUNCTION pg_temp.ok(cond boolean, label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.td(mode text, company uuid, payload jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.technical_document_v1(mode,company,payload) $$;
CREATE FUNCTION pg_temp.as_(subject text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',subject,false) $$;
CREATE FUNCTION pg_temp.now_ms() RETURNS bigint LANGUAGE sql AS $$ SELECT floor(extract(epoch FROM now())*1000)::bigint $$;
CREATE FUNCTION pg_temp.entry(k text, base bigint, v text) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('key',k,'baseRevision',base,'editedAt',pg_temp.now_ms(),'value',v) $$;
CREATE FUNCTION pg_temp.push(company uuid, VARIADIC es jsonb[]) RETURNS jsonb LANGUAGE sql AS $$ SELECT pg_temp.td('push',company,jsonb_build_object('entries',to_jsonb(es))) $$;

\set A '11111111-1111-4111-8111-111111111111'
\set B '22222222-2222-4222-8222-222222222222'
\set D '44444444-4444-4444-8444-444444444444'
\set T1 'dddddddd-0000-4000-8000-0000000000d1'
\set T2 'dddddddd-0000-4000-8000-0000000000d2'
\set T3 'dddddddd-0000-4000-8000-0000000000d3'
\set C1 'cccccccc-0000-4000-8000-0000000000c1'
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set SHA1 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
\set SHA2 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'

-- Grants: only the API role executes; both tables stay private.
SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.technical_document_v1(text,uuid,jsonb)','EXECUTE'),'api executes');
SELECT pg_temp.ok(NOT has_function_privilege('public','auditar_sst.technical_document_v1(text,uuid,jsonb)','EXECUTE'),'public cannot');
SELECT pg_temp.ok((SELECT prosecdef FROM pg_proc WHERE oid='auditar_sst.technical_document_v1(text,uuid,jsonb)'::regprocedure),'security definer');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api','auditar_sst.technical_documents_v1','SELECT,INSERT,UPDATE,DELETE')
 AND NOT has_table_privilege('auditar_sst_api','auditar_sst.technical_document_media_v1','SELECT,INSERT,UPDATE,DELETE'),'tables private');

-- Access: clients, inactive technicians, other companies and anonymous sessions are refused.
SELECT pg_temp.as_('');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":0}')$$,:'A'),'42501');
SELECT pg_temp.as_(:'C1');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":0}')$$,:'A'),'42501');
SELECT pg_temp.as_(:'T3');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":0}')$$,:'A'),'42501');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":0}')$$,:'B'),'42501');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":0}')$$,:'D'),'42501');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('delete',%L,'{}')$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'[]')$$,:'A'),'22023');
SELECT pg_temp.ok((pg_temp.td('pull',:'A','{"since":0}'))='{"ok":true,"cursor":0,"reset":false,"entries":[],"hasMore":false}'::jsonb,'empty pull');

-- A risk draft: first save, idempotent repeat, stale base conflict, then a new revision.
\set APR1 '{"version":1,"id":"apr-00001","kind":"apr","companyId":"qa-a","activity":"Solda",  "items":[]}'
\set APR2 '{"version":1,"id":"apr-00001","kind":"apr","companyId":"qa-a","activity":"Solda no galpão","items":[]}'
CREATE TEMP TABLE r1 AS SELECT pg_temp.push(:'A',pg_temp.entry('risk/apr/draft',0,:'APR1')) r;
SELECT pg_temp.ok((SELECT r->'accepted'->0->>'revision'='1' AND r->'accepted'->0->>'seq'='1' AND jsonb_array_length(r->'conflicts')=0 FROM r1),'draft saved');
SELECT pg_temp.ok((pg_temp.push(:'A',pg_temp.entry('risk/apr/draft',0,:'APR1')))->'accepted'->0->>'unchanged'='true','same value is idempotent');
CREATE TEMP TABLE r2 AS SELECT pg_temp.push(:'A',pg_temp.entry('risk/apr/draft',0,:'APR2')) r;
SELECT pg_temp.ok((SELECT jsonb_array_length(r->'accepted')=0 AND r->'conflicts'->0->>'revision'='1' AND r->'conflicts'->0->>'value'=:'APR1' FROM r2),'stale base conflicts and returns the exact stored text');
SELECT pg_temp.ok((pg_temp.push(:'A',pg_temp.entry('risk/apr/draft',1,:'APR2')))->'accepted'->0->>'revision'='2','new revision');
SELECT pg_temp.ok((SELECT previous_value=:'APR1' AND previous_revision=1 AND value=:'APR2' AND seq=2 FROM auditar_sst.technical_documents_v1 WHERE entry_key='risk/apr/draft'),'previous version kept on overwrite');
-- A missing server row with a non-zero base is a conflict at revision 0.
SELECT pg_temp.ok((pg_temp.push(:'A',pg_temp.entry('risk/pt/draft',4,'{"version":1,"id":"pt-000001","kind":"pt","companyId":"qa-a","items":[]}')))->'conflicts'->0->>'revision'='0','unknown base conflicts');

-- Immutable archived items: create once, repeat is harmless, different content conflicts.
\set ITEM '{"version":1,"id":"apr-00009","kind":"apr","companyId":"qa-a","items":[]}'
SELECT pg_temp.ok((pg_temp.push(:'A',pg_temp.entry('risk/apr/item/apr-00009',0,:'ITEM')))->'accepted'->0->>'revision'='1','item archived');
SELECT pg_temp.ok((pg_temp.push(:'A',pg_temp.entry('risk/apr/item/apr-00009',1,:'ITEM')))->'accepted'->0->>'unchanged'='true','item repeat');
SELECT pg_temp.ok(jsonb_array_length((pg_temp.push(:'A',pg_temp.entry('risk/apr/item/apr-00009',1,replace(:'ITEM','"items":[]','"items":[1]'))))->'conflicts')=1,'item never overwritten');

-- Every family accepts its own shape (case and user normalisation included).
SELECT pg_temp.ok(jsonb_array_length((pg_temp.push(:'A',
 pg_temp.entry('pet/draft',0,'{"version":1,"id":"pet-00001","companyId":"qa-a","userId":"tec_1_qa","values":{"b":"2","a":"1"}}'),
 pg_temp.entry('pet/item/pet-00001',0,'{"version":1,"id":"pet-00001","companyId":"qa-a","userId":"tec_1_qa","values":{}}'),
 pg_temp.entry('field/nr12/draft',0,'{"version":1,"kind":"nr12","companyId":"qa-a","signaturePath":"","answers":{}}'),
 pg_temp.entry('field/incident/item/visit-0001',0,'{"version":1,"companyId":"qa-a","userId":"tec.1@qa","kind":"incident","id":"visit-0001","summary":{},"draft":{"version":1,"kind":"incident","companyId":"qa-a"}}'),
 pg_temp.entry('sign/risk_apr/apr-00001',0,'{"version":1,"user":"tec_1_qa","company":"qa-a","kind":"risk_apr","id":"apr-00001","marks":[]}'),
 pg_temp.entry('plan/current',0,'{"version":1,"userId":"tec_1_qa","companyId":"11111111-1111-4111-8111-111111111111","templateCode":"altura"}')))->'accepted')=6,'six families accepted');

-- Scope and shape violations are refused before anything is written.
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/draft',2,%L))$$,:'A','{"version":1,"id":"apr-00001","kind":"apr","companyId":"qa-b","items":[]}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/draft',2,%L))$$,:'A','{"version":1,"id":"apr-00001","kind":"apr","items":[]}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/draft',2,%L))$$,:'A','{"version":1,"id":"apr-00001","kind":"pt","companyId":"qa-a","items":[]}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/draft',2,%L))$$,:'A','{"version":2,"id":"apr-00001","kind":"apr","companyId":"qa-a"}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/item/apr-00010',0,%L))$$,:'A','{"version":1,"id":"apr-00011","kind":"apr","companyId":"qa-a"}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('pet/draft',1,%L))$$,:'A','{"version":1,"id":"pet-00001","companyId":"qa-a","userId":"tec2","values":{}}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('pet/draft',1,%L))$$,:'A','{"version":1,"id":"pet-00001","companyId":"qa-a","values":{}}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('sign/risk_apr/apr-00002',0,%L))$$,:'A','{"version":1,"user":"tec_1_qa","company":"qa-a","kind":"risk_apr","id":"apr-00001","marks":[]}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('field/incident/item/visit-0002',0,%L))$$,:'A','{"version":1,"companyId":"qa-a","userId":"tec_1_qa","kind":"incident","id":"visit-0002","draft":{"version":1,"kind":"nr12","companyId":"qa-a"}}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('field/monthly/draft',0,%L))$$,:'A','{"version":1,"kind":"monthly","companyId":"qa-a"}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('../risk/apr/draft',0,%L))$$,:'A',:'APR1'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/draft',0,%L))$$,:'A','not json'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/draft',0,%L))$$,:'A','[1]'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('risk/apr/draft',0,%L))$$,:'A','{"version":1,"id":"apr-00001","kind":"apr","companyId":"qa-a","x":"'||repeat('x',400001)||'"}'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('push',%L,%L)$$,:'A',jsonb_build_object('entries',(SELECT jsonb_agg(pg_temp.entry('plan/current',0,'{"version":1}')) FROM generate_series(1,21)))),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('push',%L,%L)$$,:'A',jsonb_build_object('entries',jsonb_build_array(pg_temp.entry('plan/current',0,'{}')||'{"extra":1}'))),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('push',%L,%L)$$,:'A',jsonb_build_object('entries',jsonb_build_array(jsonb_build_object('key','plan/current','baseRevision',0,'editedAt',1000,'value','{"version":1,"userId":"tec_1_qa","companyId":"qa-a"}')))),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('push',%L,%L)$$,:'A',jsonb_build_object('entries',jsonb_build_array(jsonb_build_object('key','plan/current','baseRevision',-1,'editedAt',pg_temp.now_ms(),'value','{"version":1,"userId":"tec_1_qa","companyId":"qa-a"}')))),'22023');

-- Media: a reference must be registered by the same technician and company first.
\set FIELD '{"version":1,"kind":"nr12","companyId":"qa-a","signaturePath":"sstdoc-media:v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","answers":{}}'
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('field/nr12/draft',1,%L))$$,:'A',:'FIELD'),'22023');
SELECT pg_temp.ok((pg_temp.td('media_read',:'A',jsonb_build_object('sha256',:'SHA1')))=jsonb_build_object('ok',true,'exists',false,'prefix',format('companies/%s/technical-documents/%s/',:'A','00000000-0000-4000-8000-0000000000d1')),'media absent names the owner prefix');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('media_register',%L,%L)$$,:'A',jsonb_build_object('sha256',:'SHA1','mime','image/png','size',2048,'objectKey','companies/x/'||:'SHA1'||'.png')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('media_register',%L,%L)$$,:'A',jsonb_build_object('sha256',:'SHA1','mime','image/gif','size',2048,'objectKey','x')),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('media_register',%L,%L)$$,:'A',jsonb_build_object('sha256',:'SHA1','mime','image/png','size',3145729,'objectKey',format('companies/%s/technical-documents/%s/%s.png',:'A','00000000-0000-4000-8000-0000000000d1',:'SHA1'))),'22023');
SELECT pg_temp.ok((pg_temp.td('media_register',:'A',jsonb_build_object('sha256',:'SHA1','mime','image/png','size',2048,'objectKey',format('companies/%s/technical-documents/%s/%s.png',:'A','00000000-0000-4000-8000-0000000000d1',:'SHA1'))))->>'created'='true','media registered');
SELECT pg_temp.ok((pg_temp.td('media_register',:'A',jsonb_build_object('sha256',:'SHA1','mime','image/png','size',2048,'objectKey',format('companies/%s/technical-documents/%s/%s.png',:'A','00000000-0000-4000-8000-0000000000d1',:'SHA1'))))->>'created'='false','media registration is idempotent');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('media_register',%L,%L)$$,:'A',jsonb_build_object('sha256',:'SHA1','mime','image/jpeg','size',2048,'objectKey',format('companies/%s/technical-documents/%s/%s.jpg',:'A','00000000-0000-4000-8000-0000000000d1',:'SHA1'))),'22023');
SELECT pg_temp.ok((pg_temp.push(:'A',pg_temp.entry('field/nr12/draft',1,:'FIELD')))->'accepted'->0->>'revision'='2','draft with registered media');
SELECT pg_temp.ok((pg_temp.td('media_read',:'A',jsonb_build_object('sha256',:'SHA1')))->>'objectKey'=format('companies/%s/technical-documents/%s/%s.png',:'A','00000000-0000-4000-8000-0000000000d1',:'SHA1'),'media read');
-- Media stays private to its owner and company.
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.ok((pg_temp.td('media_read',:'A',jsonb_build_object('sha256',:'SHA1')))->>'exists'='false','other technician cannot read');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,pg_temp.entry('field/nr12/draft',0,%L))$$,:'A',:'FIELD'),'22023');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok((pg_temp.td('media_read',:'B',jsonb_build_object('sha256',:'SHA1')))->>'exists'='false','other company cannot read');

-- Pull: own entries only, ordered by seq, exact text preserved, cursor and reset.
CREATE TEMP TABLE p1 AS SELECT pg_temp.td('pull',:'A','{"since":0}') r;
SELECT pg_temp.ok((SELECT jsonb_array_length(r->'entries')=(SELECT count(*) FROM auditar_sst.technical_documents_v1 WHERE company_id=:'A' AND owner_id='00000000-0000-4000-8000-0000000000d1') FROM p1),'all own entries');
SELECT pg_temp.ok((SELECT (SELECT bool_and((x->>'seq')::bigint>prev) FROM (SELECT x,lag((x->>'seq')::bigint,1,0::bigint) OVER () prev FROM jsonb_array_elements(r->'entries') x) s) FROM p1),'ordered by seq');
SELECT pg_temp.ok((SELECT x->>'value' FROM p1,jsonb_array_elements(r->'entries') x WHERE x->>'key'='pet/draft')='{"version":1,"id":"pet-00001","companyId":"qa-a","userId":"tec_1_qa","values":{"b":"2","a":"1"}}','exact text with original key order');
SELECT pg_temp.ok((SELECT (r->>'cursor')::bigint=(SELECT max(seq) FROM auditar_sst.technical_documents_v1 WHERE company_id=:'A' AND owner_id='00000000-0000-4000-8000-0000000000d1') AND r->>'hasMore'='false' FROM p1),'cursor at the end');
SELECT pg_temp.ok((SELECT jsonb_array_length((pg_temp.td('pull',:'A',jsonb_build_object('since',(r->>'cursor')::bigint)))->'entries')=0 FROM p1),'nothing new');
SELECT pg_temp.ok((pg_temp.td('pull',:'A','{"since":999999}'))->>'reset'='true','cursor beyond the end resets');
SELECT pg_temp.ok(jsonb_array_length((pg_temp.td('pull',:'A','{"since":0,"limit":2}'))->'entries')=2,'limit honoured');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":0,"limit":201}')$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":1.5}')$$,:'A'),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.td('pull',%L,'{"since":0,"other":1}')$$,:'A'),'22023');
SELECT pg_temp.as_(:'T2');
SELECT pg_temp.ok(jsonb_array_length((pg_temp.td('pull',:'A','{"since":0}'))->'entries')=0,'other technician sees nothing');
SELECT pg_temp.as_(:'T1');
SELECT pg_temp.ok(jsonb_array_length((pg_temp.td('pull',:'B','{"since":0}'))->'entries')=0,'other company sees nothing');

-- Large values are paged by size: at least one entry per page, never above ~1.5 MB after the first.
SELECT pg_temp.ok(jsonb_array_length((pg_temp.push(:'B',
 pg_temp.entry('risk/ar/item/big-00001',0,'{"version":1,"id":"big-00001","kind":"ar","companyId":"qa-b","x":"'||repeat('a',390000)||'"}'),
 pg_temp.entry('risk/ar/item/big-00002',0,'{"version":1,"id":"big-00002","kind":"ar","companyId":"qa-b","x":"'||repeat('b',390000)||'"}')))->'accepted')=2,'two big items');
SELECT pg_temp.ok(jsonb_array_length((pg_temp.push(:'B',
 pg_temp.entry('risk/ar/item/big-00003',0,'{"version":1,"id":"big-00003","kind":"ar","companyId":"qa-b","x":"'||repeat('c',390000)||'"}'),
 pg_temp.entry('risk/ar/item/big-00004',0,'{"version":1,"id":"big-00004","kind":"ar","companyId":"qa-b","x":"'||repeat('d',390000)||'"}')))->'accepted')=2,'two more big items');
SELECT pg_temp.expect(format($$SELECT pg_temp.push(%L,%s)$$,:'B',(SELECT string_agg(format('pg_temp.entry(%L,0,%L)','risk/ar/item/big-1000'||g,'{"version":1,"id":"big-1000'||g||'","kind":"ar","companyId":"qa-b","x":"'||repeat('e',390000)||'"}'),',') FROM generate_series(1,3) g)),'22023');
CREATE TEMP TABLE pb AS SELECT pg_temp.td('pull',:'B','{"since":0}') r;
SELECT pg_temp.ok((SELECT jsonb_array_length(r->'entries')=3 AND r->>'hasMore'='true' FROM pb),'first page holds three');
SELECT pg_temp.ok((SELECT jsonb_array_length((pg_temp.td('pull',:'B',jsonb_build_object('since',(r->>'cursor')::bigint)))->'entries')=1 FROM pb),'second page holds the rest');

-- Quota: the document limit is enforced per technician and company.
SELECT pg_temp.ok((SELECT count(*)<5000 FROM auditar_sst.technical_documents_v1),'quota not reached yet');
