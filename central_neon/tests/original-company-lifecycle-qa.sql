-- Execute on isolated cadastro homologation; all fixtures roll back.
DO $test$
DECLARE a uuid:=gen_random_uuid(); t uuid:=gen_random_uuid(); c uuid; old uuid; r jsonb; suffix text:=replace(gen_random_uuid()::text,'-','');
BEGIN
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA admin synthetic',true),(t,t::text,'QA tech synthetic',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-admin-'||suffix,'admin',true,true,'[]','{}'),(t,'qa-tech-'||suffix,'tecnico',true,false,'[]','{}');
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(a,'QA synthetic administrator','qa-admin-'||suffix||'@example.invalid',true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(a::text,'credential',a,'synthetic-not-a-valid-hash',now());
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_company_create_v2('qa-old-'||suffix,'QA historical',NULL,NULL,NULL);old:=(r->'company'->>'id')::uuid;
 BEGIN PERFORM auditar_sst.original_company_create_v3('qa-old-'||suffix,'QA historical',NULL,NULL,NULL);RAISE EXCEPTION 'historical enrollment allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_company_set_active_v1(old,false);RAISE EXCEPTION 'historical archive allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 r:=auditar_sst.original_company_create_v3('qa-new-'||suffix,'QA New',NULL,'Teresina','PI');c:=(r->'company'->>'id')::uuid;
 r:=auditar_sst.original_company_create_v3('qa-new-'||suffix,'QA New',NULL,'Teresina','PI');IF r->>'created'<>'false' THEN RAISE EXCEPTION 'duplicate enrollment';END IF;
 INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,t,'technician',true);
 BEGIN PERFORM auditar_sst.original_company_set_active_v1(c,false);RAISE EXCEPTION 'archive with active technical link allowed';EXCEPTION WHEN check_violation THEN NULL;END;
 PERFORM set_config('auditar.subject',t::text,true);
 BEGIN PERFORM auditar_sst.original_company_set_active_v1(c,false);RAISE EXCEPTION 'technician archived company';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_company_directory_v1(50,0);RAISE EXCEPTION 'technician listed administrative companies';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('auditar.subject',a::text,true);
 UPDATE auditar_sst.memberships SET active=false WHERE company_id=c AND identity_id=t;
 r:=auditar_sst.original_company_set_active_v1(c,false);IF r->>'active'<>'false' THEN RAISE EXCEPTION 'archive failed';END IF;
 r:=auditar_sst.device_session();IF EXISTS(SELECT 1 FROM jsonb_array_elements(r->'companies') v WHERE v->>'id'=c::text) THEN RAISE EXCEPTION 'archive visible in active session';END IF;
 r:=auditar_sst.original_company_directory_v1(100,0);IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'items') v WHERE v->>'id'=c::text AND v->>'active'='false' AND v->>'lifecycleEligible'='true') THEN RAISE EXCEPTION 'archived company not listed';END IF;
 r:=auditar_sst.original_company_set_active_v1(c,true);IF r->>'active'<>'true' THEN RAISE EXCEPTION 'restore failed';END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=c AND identity_id=t AND active) THEN RAISE EXCEPTION 'technical link restored automatically';END IF;
 RAISE EXCEPTION 'rollback synthetic' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id IN(c,old)) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,t)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id=a) OR EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 WHERE company_id=c) THEN RAISE EXCEPTION 'fixture leak';END IF;
END $test$;
