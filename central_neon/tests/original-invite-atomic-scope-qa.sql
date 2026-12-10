-- Invitation changes must retain the same authority used for technical enrollment.
DO $test$
DECLARE a uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); c uuid; inv uuid; inv2 uuid; r jsonb; suffix text:=replace(gen_random_uuid()::text,'-',''); email text;
BEGIN
 email:='qa-atomic-invite-'||suffix||'@example.invalid';
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA invite admin',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-invite-'||suffix,'admin',true,true,'[]','{}');
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_company_create_v3('qa-invite-'||suffix,'QA invite company',NULL,NULL,NULL);c:=(r->'company'->>'id')::uuid;
 r:=auditar_sst.original_technician_invite_v1(email,'QA Técnico',ARRAY[c]);inv:=(r->>'id')::uuid;
 IF r->>'emailSent'<>'false' THEN RAISE EXCEPTION 'unverified delivery';END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_locks WHERE pid=pg_backend_pid() AND locktype='advisory' AND objid=471902603 AND granted) THEN RAISE EXCEPTION 'registration lock absent';END IF;
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(s,'QA synthetic',email,true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
 PERFORM auditar_sst.original_company_set_active_v1(c,false);
 BEGIN PERFORM auditar_sst.original_technician_invite_finish_v1(inv,'complete');RAISE EXCEPTION 'archived company completion accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 IF (SELECT status FROM auditar_sst.original_technician_invites_v1 WHERE id=inv)<>'pending' THEN RAISE EXCEPTION 'failed completion changed invitation';END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE auth_subject=s::text) THEN RAISE EXCEPTION 'failed completion created identity';END IF;
 BEGIN PERFORM auditar_sst.original_technician_invite_v1('other-'||email,'QA Outro',ARRAY[c]);RAISE EXCEPTION 'archived company invitation accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 UPDATE auditar_sst.memberships SET active=false WHERE identity_id=a AND company_id=c;
 BEGIN PERFORM auditar_sst.original_technician_invite_finish_v1(inv,'cancel');RAISE EXCEPTION 'revoked admin link accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 UPDATE auditar_sst.memberships SET active=true WHERE identity_id=a AND company_id=c;
 r:=auditar_sst.original_technician_invite_finish_v1(inv,'cancel');
 IF r->>'status'<>'cancelled' OR r->>'identityId' IS NOT NULL THEN RAISE EXCEPTION 'archived cancellation failed';END IF;
 PERFORM auditar_sst.original_company_set_active_v1(c,true);
 r:=auditar_sst.original_technician_invite_v1(email,'QA Técnico',ARRAY[c]);inv2:=(r->>'id')::uuid;
 IF inv2=inv OR r->>'status'<>'pending' THEN RAISE EXCEPTION 'new invitation invalid';END IF;
 IF has_function_privilege('public','auditar_sst.original_technician_invite_v1(text,text,uuid[])','EXECUTE') OR has_function_privilege('auditar_sst_api','auditar_sst.original_technician_invite_finish_v1(uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'unexpected grant';END IF;
 RAISE EXCEPTION 'rollback fixtures' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=a OR auth_subject=s::text) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id=s) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) OR EXISTS(SELECT 1 FROM auditar_sst.original_technician_invites_v1 WHERE id IN(inv,inv2)) THEN RAISE EXCEPTION 'fixture leak';END IF;
END $test$;
