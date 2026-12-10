BEGIN;
SET LOCAL auditar.subject='qa-adm';
DO $$
DECLARE c uuid:='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; m uuid:='cccccccc-cccc-4ccc-8ccc-cccccccccccc'; member uuid:='ffffffff-ffff-4fff-8fff-ffffffffffff'; s uuid:='dddddddd-dddd-4ddd-8ddd-dddddddddddd'; bad uuid:='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee'; r jsonb;
BEGIN
 BEGIN PERFORM auditar_sst.cipa_member_account_prepare_v1(c,m,member,s,'qa-worker','Titular','Empregados','QA',false); RAISE EXCEPTION 'confirmation bypass'; EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
 BEGIN PERFORM auditar_sst.cipa_member_account_prepare_v1(c,m,member,bad,'qa-worker','Titular','Empregados','QA',true); RAISE EXCEPTION 'unverified bypass'; EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
 r:=auditar_sst.cipa_member_account_prepare_v1(c,m,member,s,'qa-worker','Titular','Empregados','QA',true);
 IF r->>'created' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'missing creation'; END IF;
 r:=auditar_sst.cipa_member_account_prepare_v1(c,m,member,s,'qa-worker','Titular','Empregados','QA',true);
 IF r->>'created' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'not idempotent'; END IF;
 BEGIN PERFORM auditar_sst.cipa_member_account_prepare_v1(c,m,gen_random_uuid(),s,'qa-worker','Titular','Empregados','QA',true); RAISE EXCEPTION 'duplicate bypass'; EXCEPTION WHEN SQLSTATE '23505' THEN NULL; END;
 IF EXISTS(SELECT 1 FROM auditar_sst.memberships x JOIN auditar_sst.identities i ON i.id=x.identity_id WHERE i.auth_subject=s::text) THEN RAISE EXCEPTION 'unexpected general permission'; END IF;
 PERFORM auditar_sst.cipa_member_access_revoke_v1(c,m,member,'Revogação QA',true);
 IF EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links WHERE id=member AND active) OR NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_profiles_v1 WHERE member_id=member) THEN RAISE EXCEPTION 'revocation damaged history'; END IF;
 PERFORM auditar_sst.cipa_member_access_revoke_v1(c,m,member,'Revogação QA',true);
 IF (SELECT count(*) FROM auditar_sst.audit_events WHERE entity_id=member)<>2 THEN RAISE EXCEPTION 'audit mismatch'; END IF;
 IF has_function_privilege('auditar_sst_api','auditar_sst.cipa_member_account_prepare_v1(uuid,uuid,uuid,uuid,text,text,text,text,boolean)','EXECUTE') THEN RAISE EXCEPTION 'candidate unexpectedly exposed'; END IF;
END $$;
ROLLBACK;
