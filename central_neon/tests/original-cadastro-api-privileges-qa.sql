-- Transactional check on the dedicated registration database only.
-- Temporary grants and fixture changes are always rolled back.
DO $test$
DECLARE a uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); c uuid; t uuid; r jsonb; suffix text:=replace(gen_random_uuid()::text,'-',''); email text;
BEGIN
 email:='qa-'||suffix||'@example.invalid';
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA synthetic administrator',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-admin-'||suffix,'admin',true,true,'[]','{}');
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(s,'QA synthetic technician',email,true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_company_create_v2('qa-'||suffix,'QA Company',NULL,NULL,NULL);c:=(r->'company'->>'id')::uuid;
 GRANT EXECUTE ON FUNCTION auditar_sst.original_company_edit_v1(uuid,text,text,text,text),auditar_sst.original_technician_prepare_email_v1(text,text,uuid[]),auditar_sst.original_technician_detail_v1(uuid),auditar_sst.original_technician_edit_v1(uuid,text,uuid[],boolean) TO auditar_sst_api;
 SET LOCAL ROLE auditar_sst_api;
 IF current_user<>'auditar_sst_api' THEN RAISE EXCEPTION 'incorrect API role'; END IF;
 IF has_table_privilege(current_user,'auditar_sst.original_technician_enrollment_v1','SELECT,INSERT,UPDATE,DELETE') THEN RAISE EXCEPTION 'direct enrollment table access'; END IF;
 IF has_function_privilege(current_user,'auditar_sst.original_technician_prepare_v1(uuid,text,text,uuid[])','EXECUTE') THEN RAISE EXCEPTION 'subject enrollment exposed'; END IF;
 r:=auditar_sst.original_company_edit_v1(c,'QA Edited',NULL,'Parnaíba','PI'); IF r->'company'->>'name'<>'QA Edited' THEN RAISE EXCEPTION 'API company edit failed'; END IF;
 r:=auditar_sst.original_technician_prepare_email_v1(email,'QA Técnico',ARRAY[c]); t:=(r->>'id')::uuid;
 PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],true);
 r:=auditar_sst.original_technician_detail_v1(t); IF r->>'active'<>'true' THEN RAISE EXCEPTION 'API activation failed'; END IF;
 PERFORM set_config('auditar.subject',s::text,true);
 BEGIN PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],false); RAISE EXCEPTION 'self administration accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM auditar_sst.original_technician_prepare_email_v1(email,'QA Técnico',ARRAY[c]); RAISE EXCEPTION 'technician enrollment accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('auditar.subject',a::text,true);
 PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],false);
 RESET ROLE;
 RAISE EXCEPTION 'rollback fixtures and grants' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,t)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id=s) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) THEN RAISE EXCEPTION 'fixture leak'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON p.pronamespace=n.oid WHERE n.nspname='auditar_sst' AND p.proname IN ('original_company_edit_v1','original_technician_prepare_email_v1','original_technician_detail_v1','original_technician_edit_v1') AND has_function_privilege('auditar_sst_api',p.oid,'EXECUTE')) THEN RAISE EXCEPTION 'grant leak'; END IF;
END $test$;
