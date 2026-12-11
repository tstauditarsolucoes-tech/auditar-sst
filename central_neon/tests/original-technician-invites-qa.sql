-- Invitation state machine, scope and provider verification; rollback all fixtures.
DO $test$
DECLARE a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); c uuid; d uuid; inv uuid; other_inv uuid; tech uuid; r jsonb; suffix text:=replace(gen_random_uuid()::text,'-',''); email text;
BEGIN
 email:='qa-'||suffix||'@example.invalid';
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA admin A',true),(b,b::text,'QA admin B',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-a-'||suffix,'admin',true,true,'[]','{}'),(b,'qa-b-'||suffix,'admin',true,true,'[]','{}');
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_company_create_v3('qa-a-'||suffix,'QA A',NULL,NULL,NULL);c:=(r->'company'->>'id')::uuid;
 PERFORM set_config('auditar.subject',b::text,true);
 r:=auditar_sst.original_company_create_v3('qa-b-'||suffix,'QA B',NULL,NULL,NULL);d:=(r->'company'->>'id')::uuid;
 BEGIN PERFORM auditar_sst.original_technician_invite_v1(email,'QA Técnico',ARRAY[c]);RAISE EXCEPTION 'foreign company accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_technician_invite_v1(email,'QA Técnico',ARRAY[c]);inv:=(r->>'id')::uuid;
 IF r->>'status'<>'pending' OR r->>'emailSent'<>'false' THEN RAISE EXCEPTION 'false delivery status';END IF;
 r:=auditar_sst.original_technician_invite_v1(email,'QA Técnico',ARRAY[c]);IF r->>'id'<>inv::text THEN RAISE EXCEPTION 'duplicate invite';END IF;
 BEGIN PERFORM auditar_sst.original_technician_invite_finish_v1(inv,'complete');RAISE EXCEPTION 'missing provider accepted';EXCEPTION WHEN check_violation THEN NULL;END;
 PERFORM set_config('auditar.subject',b::text,true);
 r:=auditar_sst.original_technician_invites_v1(100,0);IF jsonb_array_length(r->'items')<>0 THEN RAISE EXCEPTION 'foreign list disclosed';END IF;
 BEGIN PERFORM auditar_sst.original_technician_invite_finish_v1(inv,'cancel');RAISE EXCEPTION 'foreign cancellation accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM set_config('auditar.subject',a::text,true);
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(s,'QA synthetic',email,false,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
 BEGIN PERFORM auditar_sst.original_technician_invite_finish_v1(inv,'complete');RAISE EXCEPTION 'unverified provider accepted';EXCEPTION WHEN check_violation THEN NULL;END;
 UPDATE neon_auth."user" SET "emailVerified"=true WHERE id=s;
 r:=auditar_sst.original_technician_invite_finish_v1(inv,'complete');tech:=(r->>'identityId')::uuid;
 IF r->>'status'<>'completed' OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=tech AND active) THEN RAISE EXCEPTION 'invitation activated account';END IF;
 r:=auditar_sst.original_technician_invite_finish_v1(inv,'complete');IF r->>'identityId'<>tech::text THEN RAISE EXCEPTION 'repeat completion';END IF;
 BEGIN PERFORM auditar_sst.original_technician_invite_finish_v1(inv,'cancel');RAISE EXCEPTION 'completed invite cancelled';EXCEPTION WHEN unique_violation THEN NULL;END;
 BEGIN PERFORM auditar_sst.original_technician_invite_v1(email,'QA Técnico',ARRAY[c]);RAISE EXCEPTION 'registered user invited again';EXCEPTION WHEN unique_violation THEN NULL;END;
 r:=auditar_sst.original_technician_invite_v1('other-'||email,'QA Outro',ARRAY[c]);other_inv:=(r->>'id')::uuid;
 UPDATE auditar_sst.original_technician_invites_v1 SET expires_at=now()-interval '1 second' WHERE id=other_inv;
 BEGIN PERFORM auditar_sst.original_technician_invite_finish_v1(other_inv,'complete');RAISE EXCEPTION 'expired completed';EXCEPTION WHEN unique_violation THEN NULL;END;
 r:=auditar_sst.original_technician_invite_finish_v1(other_inv,'cancel');IF r->>'status'<>'cancelled' THEN RAISE EXCEPTION 'cancel failed';END IF;
 PERFORM set_config('auditar.subject',s::text,true);
 BEGIN PERFORM auditar_sst.device_session();RAISE EXCEPTION 'inactive technician allowed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 RAISE EXCEPTION 'rollback' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.original_technician_invites_v1 WHERE id IN(inv,other_inv)) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,b,tech)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id=s) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id IN(c,d)) THEN RAISE EXCEPTION 'fixture leak';END IF;
END $test$;
