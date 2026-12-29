-- Execute after stub.sql and the forward migration, on a disposable database.
CREATE FUNCTION pg_temp.ok(cond boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF cond IS NOT TRUE THEN RAISE EXCEPTION 'check failed: %',label; END IF; END $$;
CREATE FUNCTION pg_temp.expect(stmt text,code text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN EXECUTE stmt; EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>code THEN RAISE EXCEPTION 'expected % got % (%)',code,SQLSTATE,SQLERRM; END IF; RETURN;
 END;
 RAISE EXCEPTION 'expected % but succeeded',code;
END $$;
CREATE FUNCTION pg_temp.ag(mode text,p jsonb) RETURNS jsonb LANGUAGE sql AS $$ SELECT auditar_sst.original_group_manual_v1(mode,p) $$;
CREATE FUNCTION pg_temp.as_(s text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('auditar.subject',s,false) $$;
\set ADM 'aaaaaaaa-0000-4000-8000-000000000001'
\set U 'aaaaaaaa-0000-4000-8000-000000000001'
\set B 'bbbbbbbb-0000-4000-8000-000000000002'
\set UN 'bbbbbbbb-0000-4000-8000-000000000003'
\set VISIT 'dddddddd-0000-4000-8000-000000000001'
\set ACTION 'dddddddd-0000-4000-8000-000000000002'

SELECT pg_temp.ok(has_function_privilege('auditar_sst_api','auditar_sst.original_group_manual_v1(text,jsonb)','EXECUTE')
 AND NOT EXISTS(SELECT 1 FROM pg_proc f CROSS JOIN LATERAL aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE f.oid='auditar_sst.original_group_manual_v1(text,jsonb)'::regprocedure AND a.grantee=0 AND a.privilege_type='EXECUTE'),'private API grant');
SELECT pg_temp.ok(NOT has_table_privilege('auditar_sst_api','auditar_sst.original_group_manual_records_v1','SELECT,INSERT,UPDATE,DELETE')
 AND NOT has_table_privilege('auditar_sst_api','auditar_sst.original_group_manual_media_v1','SELECT,INSERT,UPDATE,DELETE'),'tables private');
SELECT pg_temp.as_('qa-client');
SELECT pg_temp.expect($$SELECT pg_temp.ag('list','{}')$$,'42501');
SELECT pg_temp.as_('qa-tech');
SELECT pg_temp.expect($$SELECT pg_temp.ag('list','{}')$$,'42501');
SELECT pg_temp.as_('qa-admin-limited');
SELECT pg_temp.expect($$SELECT pg_temp.ag('list','{}')$$,'42501');
SELECT pg_temp.as_(:'ADM');

CREATE TEMP TABLE visit_args AS SELECT jsonb_build_object('id',:'VISIT','unitId',:'U','date','2026-12-28','type','Vistoria fictícia','technician','QA','summary','Teste sem dados reais') p;
SELECT pg_temp.ok((SELECT pg_temp.ag('save_visit',p)->>'status'='draft' FROM visit_args),'visit is draft');
SELECT pg_temp.ok((SELECT pg_temp.ag('save_visit',p)->>'id'=:'VISIT' FROM visit_args),'same request idempotent');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('save_visit',%L)$$,(SELECT p||'{"type":"alterado"}' FROM visit_args)),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('save_visit',%L)$$,(SELECT p||jsonb_build_object('id',gen_random_uuid(),'date','2026-02-30') FROM visit_args)),'22023');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('publish_metadata',%L)$$,jsonb_build_object('id',:'VISIT','unitId',:'U')),'P0002');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('metadata',%L)$$,jsonb_build_object('id',:'VISIT','unitId',:'B','kind','report')),'P0002');
CREATE TEMP TABLE pdf_args AS SELECT jsonb_build_object('id',:'VISIT','unitId',:'U','kind','report','filename','qa.pdf','mime','application/pdf','sha256',repeat('a',64),'size',1024) p;
CREATE TEMP TABLE pdf_receipt AS SELECT pg_temp.ag('reserve',p) r FROM pdf_args;
SELECT pg_temp.ok((SELECT r->>'verified'='false' AND r->>'objectKey'='groups/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/units/'||:'U'||'/manual/'||:'VISIT'||'/report/'||repeat('a',64)||'.pdf' FROM pdf_receipt),'reservation only, exact key');
SELECT pg_temp.ok((SELECT pg_temp.ag('reserve',p)->>'mediaId'=(SELECT r->>'mediaId' FROM pdf_receipt) FROM pdf_args),'retry retains same reservation');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('reserve',%L)$$,(SELECT p||jsonb_build_object('sha256',repeat('b',64)) FROM pdf_args)),'23505');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('publish_metadata',%L)$$,jsonb_build_object('id',:'VISIT','unitId',:'U')),'P0002');
CREATE TEMP TABLE pdf_verify AS SELECT jsonb_build_object('id',:'VISIT','unitId',:'U','mediaId',r->>'mediaId','sha256',r->>'sha256') p FROM pdf_receipt;
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('verify',%L)$$,(SELECT p||jsonb_build_object('sha256',repeat('b',64)) FROM pdf_verify)),'P0002');
-- Simulates trusted application receipt; this test performs no R2 operations.
SELECT pg_temp.ok((SELECT pg_temp.ag('verify',p)->>'verified'='true' FROM pdf_verify),'verify receipt');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('metadata',%L)$$,jsonb_build_object('id',:'VISIT','unitId',:'U','kind','report')),'P0002');
SELECT pg_temp.ok((SELECT pg_temp.ag('publish',p)->>'status'='published' FROM pdf_verify),'publish only verified receipt');
SELECT pg_temp.ok((SELECT pg_temp.ag('publish',p)->>'status'='published' FROM pdf_verify),'publish idempotent');
SELECT pg_temp.ok(pg_temp.ag('metadata',jsonb_build_object('id',:'VISIT','unitId',:'U','kind','report'))->>'verified'='true','published metadata read');
SELECT pg_temp.ok((SELECT pg_temp.ag('list','{}')->'visits'->0->>'pdfRevision'=r->>'mediaId' FROM pdf_receipt),'list revision');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('reserve',%L)$$,(SELECT p||jsonb_build_object('sha256',repeat('b',64)) FROM pdf_args)),'23505');

CREATE TEMP TABLE action_args AS SELECT jsonb_build_object('id',:'ACTION','unitId',:'U','title','Correção QA','description','Teste','recommendation','Corrigir','normative','NR','priority','alta','responsible','QA','due','2027-01-01') p;
SELECT pg_temp.ok((SELECT pg_temp.ag('save_action',p)->>'status'='em_aberto' FROM action_args),'create action');
CREATE TEMP TABLE photo_args AS SELECT jsonb_build_object('id',:'ACTION','unitId',:'U','kind','evidence','filename','qa.jpg','mime','image/jpeg','sha256',repeat('c',64),'size',1024) p;
CREATE TEMP TABLE photo_receipt AS SELECT pg_temp.ag('reserve',p) r FROM photo_args;
CREATE TEMP TABLE photo_verify AS SELECT jsonb_build_object('id',:'ACTION','unitId',:'U','mediaId',r->>'mediaId','sha256',r->>'sha256') p FROM photo_receipt;
SELECT pg_temp.ok((SELECT pg_temp.ag('verify',p)->>'verified'='true' FROM photo_verify),'evidence verified');
SELECT pg_temp.ok(pg_temp.ag('list','{}')->'actions'->0->>'evidenceStatus'='pending','pending review');
SELECT pg_temp.ok((SELECT pg_temp.ag('review',p||'{"verdict":"rejected"}')->>'evidenceStatus'='rejected' FROM photo_verify),'reject evidence');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('reserve',%L)$$,(SELECT p FROM photo_args)),'23505');
CREATE TEMP TABLE photo2_receipt AS SELECT pg_temp.ag('reserve',p||jsonb_build_object('sha256',repeat('d',64))) r FROM photo_args;
CREATE TEMP TABLE photo2_verify AS SELECT jsonb_build_object('id',:'ACTION','unitId',:'U','mediaId',r->>'mediaId','sha256',r->>'sha256') p FROM photo2_receipt;
SELECT pg_temp.ok((SELECT pg_temp.ag('verify',p)->>'verified'='true' FROM photo2_verify),'replacement evidence verified');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('review',%L)$$,(SELECT p||'{"verdict":"approved"}' FROM photo_verify)),'23505');
SELECT pg_temp.ok((SELECT pg_temp.ag('review',p||'{"verdict":"approved"}')->>'evidenceStatus'='approved' FROM photo2_verify),'approve current evidence');
SELECT pg_temp.ok((SELECT count(*)=2 AND count(*) FILTER(WHERE review_status='rejected')=1 AND count(*) FILTER(WHERE review_status='approved')=1 FROM auditar_sst.original_group_manual_media_v1 WHERE record_id=:'ACTION'),'both evidence reviews retained');

-- Relinking, renaming a CNPJ, archival, and inactive group cannot transfer files.
UPDATE auditar_sst.business_units SET company_id=NULL WHERE id=:'U';
SELECT pg_temp.ok(jsonb_array_length(pg_temp.ag('list','{}')->'visits')=0,'relinked unit hidden');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('metadata',%L)$$,jsonb_build_object('id',:'VISIT','unitId',:'U','kind','report')),'P0002');
UPDATE auditar_sst.business_units SET company_id='11111111-1111-4111-8111-111111111111' WHERE id=:'U';
INSERT INTO auditar_sst.fixture_archived VALUES('11111111-1111-4111-8111-111111111111');
SELECT pg_temp.ok(jsonb_array_length(pg_temp.ag('list','{}')->'visits')=0,'archived company hidden');
SELECT pg_temp.expect(format($$SELECT pg_temp.ag('metadata',%L)$$,jsonb_build_object('id',:'VISIT','unitId',:'U','kind','report')),'42501');
DELETE FROM auditar_sst.fixture_archived;
SELECT pg_temp.ok(jsonb_array_length(pg_temp.ag('list','{}')->'visits')=1,'restored matching unit visible');
UPDATE auditar_sst.business_units SET cnpj='99999999999999' WHERE id=:'U';
SELECT pg_temp.ok(jsonb_array_length(pg_temp.ag('list','{}')->'visits')=0,'changed CNPJ cannot transfer records');
UPDATE auditar_sst.business_units SET cnpj='11111111111111' WHERE id=:'U';
UPDATE auditar_sst.business_groups SET active=false WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
SELECT pg_temp.ok(jsonb_array_length(pg_temp.ag('list','{}')->'visits')=0,'inactive group hidden');
UPDATE auditar_sst.business_groups SET active=true WHERE id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

-- Per-group reservation cap includes unfinished uploads (no external files).
DO $$
DECLARE rec uuid; unit_ uuid:='bbbbbbbb-0000-4000-8000-000000000003'; i int; p jsonb;
BEGIN
 FOR i IN 1..6 LOOP
  rec:=gen_random_uuid();
  PERFORM pg_temp.ag('save_visit',jsonb_build_object('id',rec,'unitId',unit_,'date','2026-12-28','type','Quota QA','technician','','summary',''));
  p:=jsonb_build_object('id',rec,'unitId',unit_,'kind','report','filename','qa.pdf','mime','application/pdf','sha256',repeat('e',64),'size',2097152);
  IF i<6 THEN PERFORM pg_temp.ag('reserve',p); ELSE
   PERFORM pg_temp.expect(format('SELECT pg_temp.ag(%L,%L)','reserve',p),'54000');
  END IF;
 END LOOP;
END $$;
SELECT 'group manual DB checks passed' AS result;
