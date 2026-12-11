-- Verify device session with synthetic provider rows; no real sign-in or email.
DO $test$
DECLARE a uuid:=gen_random_uuid(); t uuid:=gen_random_uuid(); suffix text:=replace(gen_random_uuid()::text,'-',''); s uuid; r jsonb;
BEGIN
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA admin synthetic',true),(t,t::text,'QA tech synthetic',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-admin-'||suffix,'admin',true,true,'[]','{}'),(t,'qa-tech-'||suffix,'tecnico',true,false,'[]','{}');
 FOREACH s IN ARRAY ARRAY[a,t] LOOP
  PERFORM set_config('auditar.subject',s::text,true);
  BEGIN PERFORM auditar_sst.device_session();RAISE EXCEPTION 'missing provider accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
  INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(s,'QA synthetic','qa-'||s::text||'@example.invalid',false,false);
  INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
  BEGIN PERFORM auditar_sst.device_session();RAISE EXCEPTION 'unverified provider accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
  UPDATE neon_auth."user" SET "emailVerified"=true WHERE id=s;
  r:=auditar_sst.device_session();IF r->>'account'<>s::text OR r->>'role'<>(CASE WHEN s=a THEN 'admin' ELSE 'tecnico' END) THEN RAISE EXCEPTION 'verified profile failed';END IF;
  UPDATE neon_auth."user" SET banned=true WHERE id=s;
  BEGIN PERFORM auditar_sst.device_session();RAISE EXCEPTION 'provider banned user accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
  UPDATE neon_auth."user" SET banned=false WHERE id=s;
  UPDATE neon_auth.account SET password=NULL WHERE "userId"=s;
  BEGIN PERFORM auditar_sst.device_session();RAISE EXCEPTION 'missing credential accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 END LOOP;
 RAISE EXCEPTION 'rollback fixtures' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,t)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id IN(a,t)) THEN RAISE EXCEPTION 'fixture leak';END IF;
END $test$;
