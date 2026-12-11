-- Exact central registration route grants (no company status or raw UUID preparation).
-- Temporary grants and all fixtures roll back. Actual server login is a separate check.
DO $test$
DECLARE f record; a uuid:=gen_random_uuid(); c uuid; s uuid:=gen_random_uuid(); r jsonb; inv uuid; tech uuid; suffix text:=replace(gen_random_uuid()::text,'-','');
BEGIN
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA host admin',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-host-'||suffix,'admin',true,true,'[]','{}');
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(a,'QA host admin','qa-admin-'||suffix||'@example.invalid',true,false),(s,'QA host tech','qa-tech-'||suffix||'@example.invalid',true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(a::text,'credential',a,'synthetic-not-a-valid-hash',now()),(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
 GRANT EXECUTE ON FUNCTION auditar_sst.original_company_create_v3(text,text,text,text,text),auditar_sst.original_company_edit_v1(uuid,text,text,text,text),auditar_sst.original_company_directory_v1(integer,integer),auditar_sst.original_technician_prepare_email_v1(text,text,uuid[]),auditar_sst.original_technician_detail_v1(uuid),auditar_sst.original_technician_edit_v1(uuid,text,uuid[],boolean),auditar_sst.original_technician_invite_v1(text,text,uuid[]),auditar_sst.original_technician_invites_v1(integer,integer),auditar_sst.original_technician_invite_finish_v1(uuid,text) TO auditar_sst_api;
 SET LOCAL ROLE auditar_sst_api;
 IF current_user<>'auditar_sst_api' OR has_table_privilege(current_user,'auditar_sst.original_technician_invites_v1','SELECT,INSERT,UPDATE,DELETE') OR has_table_privilege(current_user,'auditar_sst.original_company_enrollment_v1','SELECT,INSERT,UPDATE,DELETE') OR has_function_privilege(current_user,'auditar_sst.original_technician_prepare_v1(uuid,text,text,uuid[])','EXECUTE') OR has_function_privilege(current_user,'auditar_sst.original_registration_lock_scope_v1(uuid,uuid[],boolean)','EXECUTE') OR has_function_privilege(current_user,'auditar_sst.original_company_set_active_v1(uuid,boolean)','EXECUTE') OR has_table_privilege(current_user,'auditar_sst.original_technician_enrollment_v1','SELECT,INSERT,UPDATE,DELETE') THEN RAISE EXCEPTION 'unexpected privilege'; END IF;
 IF (SELECT count(*)<>10 OR NOT bool_and(has_function_privilege(current_user,p.oid,'EXECUTE') AND NOT has_function_privilege('public',p.oid,'EXECUTE')) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='auditar_sst' AND p.proname IN ('admin_users','original_company_create_v3','original_company_edit_v1','original_company_directory_v1','original_technician_prepare_email_v1','original_technician_detail_v1','original_technician_edit_v1','original_technician_invite_v1','original_technician_invites_v1','original_technician_invite_finish_v1')) THEN RAISE EXCEPTION 'central grants mismatch';END IF;
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.device_session();IF r->>'role'<>'admin' THEN RAISE EXCEPTION 'admin profile';END IF;
 r:=auditar_sst.original_company_create_v3('qa-host-co-'||suffix,'QA host company',NULL,NULL,NULL);c:=(r->'company'->>'id')::uuid;
 PERFORM auditar_sst.original_company_edit_v1(c,'QA host updated',NULL,'Teresina','PI');
 r:=auditar_sst.original_company_directory_v1(50,0);IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'items') v WHERE v->>'id'=c::text) THEN RAISE EXCEPTION 'directory missing';END IF;
 r:=auditar_sst.original_technician_invite_v1('qa-tech-'||suffix||'@example.invalid','QA host tech',ARRAY[c]);inv:=(r->>'id')::uuid;
 r:=auditar_sst.original_technician_invites_v1(50,0);IF jsonb_array_length(r->'items')<>1 THEN RAISE EXCEPTION 'invite list';END IF;
 r:=auditar_sst.original_technician_invite_finish_v1(inv,'complete');tech:=(r->>'identityId')::uuid;
 r:=auditar_sst.original_technician_detail_v1(tech);IF r->>'active'<>'false' THEN RAISE EXCEPTION 'invite auto activated';END IF;
 PERFORM auditar_sst.original_technician_edit_v1(tech,'QA host tech',ARRAY[c],true);
 PERFORM set_config('auditar.subject',s::text,true);
 r:=auditar_sst.device_session();IF r->>'role'<>'tecnico' OR jsonb_array_length(r->'companies')<>1 THEN RAISE EXCEPTION 'tech profile';END IF;
 BEGIN PERFORM auditar_sst.original_technician_invites_v1(50,0);RAISE EXCEPTION 'tech admin list';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('auditar.subject',a::text,true);
 PERFORM auditar_sst.original_technician_edit_v1(tech,'QA host tech',ARRAY[c],false);
 BEGIN PERFORM auditar_sst.original_company_set_active_v1(c,false);RAISE EXCEPTION 'status route unexpectedly granted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 RESET ROLE;
 RAISE EXCEPTION 'rollback fixtures and grants' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,tech)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id IN(a,s)) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) OR EXISTS(SELECT 1 FROM auditar_sst.original_technician_invites_v1 WHERE id=inv) THEN RAISE EXCEPTION 'fixture leak';END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='auditar_sst' AND p.proname IN ('original_company_create_v3','original_company_edit_v1','original_company_directory_v1','original_company_set_active_v1','original_technician_prepare_email_v1','original_technician_detail_v1','original_technician_edit_v1','original_technician_invite_v1','original_technician_invites_v1','original_technician_invite_finish_v1') AND has_function_privilege('auditar_sst_api',p.oid,'EXECUTE')) THEN RAISE EXCEPTION 'grant leak';END IF;
END $test$;
