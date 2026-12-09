-- Test administrator scope and revocation, without retaining synthetic data.
DO $test$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); c uuid; d uuid; t uuid; r jsonb; suffix text:=replace(gen_random_uuid()::text,'-','');
BEGIN
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA admin A',true),(b,b::text,'QA admin B',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-a-'||suffix,'admin',true,true,'[]','{}'),(b,'qa-b-'||suffix,'admin',true,true,'[]','{}');
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(s,'QA tech','qa-'||suffix||'@example.invalid',true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_company_create_v3('qa-a-co-'||suffix,'QA A',NULL,NULL,NULL);c:=(r->'company'->>'id')::uuid;
 PERFORM set_config('auditar.subject',b::text,true);
 r:=auditar_sst.original_company_create_v3('qa-b-co-'||suffix,'QA B',NULL,NULL,NULL);d:=(r->'company'->>'id')::uuid;
 BEGIN PERFORM auditar_sst.original_technician_prepare_v1(s,'qa-tech-'||suffix,'QA Técnico',ARRAY[c]);RAISE EXCEPTION 'cross scope registration';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_technician_prepare_v1(s,'qa-tech-'||suffix,'QA Técnico',ARRAY[c]);t:=(r->>'id')::uuid;
 PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],true);
 BEGIN PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[d],true);RAISE EXCEPTION 'cross scope edit';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('auditar.subject',b::text,true);
 r:=auditar_sst.original_technician_detail_v1(t);IF r->>'editable'<>'false' THEN RAISE EXCEPTION 'cross scope detail';END IF;
 BEGIN PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[d],false);RAISE EXCEPTION 'cross scope revoke';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('auditar.subject',a::text,true);
 -- Simulate an external archive that preceded the new lifecycle policy.
 UPDATE auditar_sst.companies SET active=false WHERE id=c;
 BEGIN PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],true);RAISE EXCEPTION 'archived company activated';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 r:=auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],false);
 IF r->>'active'<>'false' OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE identity_id=t AND active) THEN RAISE EXCEPTION 'revocation failed';END IF;
 RAISE EXCEPTION 'rollback' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,b,t)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id=s) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id IN(c,d)) THEN RAISE EXCEPTION 'fixture leak';END IF;
END $test$;
