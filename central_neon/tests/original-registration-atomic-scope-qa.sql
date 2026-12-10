-- Registration scope is locked and rechecked inside the same transaction.
DO $test$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid; d uuid; r jsonb; suffix text:=replace(gen_random_uuid()::text,'-','');
BEGIN
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA atomic A',true),(b,b::text,'QA atomic B',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'atomic-a-'||suffix,'admin',true,true,'[]','{}'),(b,'atomic-b-'||suffix,'admin',true,true,'[]','{}');
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_company_create_v3('atomic-a-'||suffix,'QA atomic A',NULL,NULL,NULL);c:=(r->'company'->>'id')::uuid;
 PERFORM set_config('auditar.subject',b::text,true);
 r:=auditar_sst.original_company_create_v3('atomic-b-'||suffix,'QA atomic B',NULL,NULL,NULL);d:=(r->'company'->>'id')::uuid;
 PERFORM set_config('auditar.subject',a::text,true);
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c],true);
 IF NOT EXISTS(SELECT 1 FROM pg_locks WHERE pid=pg_backend_pid() AND locktype='advisory' AND objid=471902603 AND granted) THEN RAISE EXCEPTION 'registration advisory lock absent';END IF;
 BEGIN PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c,d],true);RAISE EXCEPTION 'foreign scope accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_registration_lock_scope_v1(b,ARRAY[d],true);RAISE EXCEPTION 'foreign actor accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c,c],true);RAISE EXCEPTION 'duplicate scope accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 PERFORM auditar_sst.original_company_set_active_v1(c,false);
 BEGIN PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c],true);RAISE EXCEPTION 'archived scope accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c],false);
 UPDATE auditar_sst.memberships SET active=false WHERE identity_id=a AND company_id=c;
 BEGIN PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c],false);RAISE EXCEPTION 'revoked scope accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 UPDATE auditar_sst.memberships SET active=true WHERE identity_id=a AND company_id=c;
 UPDATE auditar_sst.legacy_user_access SET legacy_active=false WHERE identity_id=a;
 BEGIN PERFORM auditar_sst.original_registration_lock_scope_v1(a,ARRAY[c],false);RAISE EXCEPTION 'inactive admin accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 IF has_function_privilege('auditar_sst_api','auditar_sst.original_registration_lock_scope_v1(uuid,uuid[],boolean)','EXECUTE') OR has_function_privilege('public','auditar_sst.original_registration_lock_scope_v1(uuid,uuid[],boolean)','EXECUTE') THEN RAISE EXCEPTION 'helper exposed';END IF;
 RAISE EXCEPTION 'rollback fixtures' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,b)) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id IN(c,d)) THEN RAISE EXCEPTION 'fixture leak';END IF;
END $test$;
