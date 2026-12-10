-- Run only on the isolated registration QA database. All fixtures roll back.
DO $test$
DECLARE a uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); t uuid; c uuid; r jsonb; suffix text:=replace(gen_random_uuid()::text,'-',''); email text;
BEGIN
 email:='qa-'||suffix||'@example.invalid';
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,a::text,'QA synthetic admin',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-admin-'||suffix,'admin',true,true,'[]','{}');
 PERFORM set_config('auditar.subject',a::text,true);
 r:=auditar_sst.original_company_create_v2('qa-'||suffix,'QA Empresa',NULL,'Teresina','PI'); c:=(r->'company'->>'id')::uuid;
 BEGIN PERFORM auditar_sst.original_technician_prepare_email_v1(email,'QA Técnico',ARRAY[c]); RAISE EXCEPTION 'missing email accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(s,'QA synthetic',email,false,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
 BEGIN PERFORM auditar_sst.original_technician_prepare_email_v1(email,'QA Técnico',ARRAY[c]); RAISE EXCEPTION 'unverified accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
 UPDATE neon_auth."user" SET "emailVerified"=true WHERE id=s;
 r:=auditar_sst.original_technician_prepare_email_v1(email,'QA Técnico',ARRAY[c]); t:=(r->>'id')::uuid;
 IF r->>'active'<>'false' OR r->>'legacyId'<>'neon-'||replace(s::text,'-','') THEN RAISE EXCEPTION 'email enrollment failed'; END IF;
 r:=auditar_sst.original_technician_prepare_email_v1(email,'QA Técnico',ARRAY[c]); IF r->>'created'<>'false' THEN RAISE EXCEPTION 'duplicate'; END IF;
 r:=auditar_sst.original_technician_detail_v1(t); IF r->>'editable'<>'true' OR r->>'active'<>'false' OR r->'companyIds'->>0<>c::text THEN RAISE EXCEPTION 'detail failed'; END IF;
 r:=auditar_sst.original_technician_detail_v1(a); IF r->>'editable'<>'false' THEN RAISE EXCEPTION 'admin editable'; END IF;
 PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],true);
 PERFORM set_config('auditar.subject',s::text,true);
 BEGIN PERFORM auditar_sst.original_technician_detail_v1(t); RAISE EXCEPTION 'tech can access admin detail'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('auditar.subject',a::text,true);
 PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico',ARRAY[c],false);
 r:=auditar_sst.original_technician_detail_v1(t); IF r->>'active'<>'false' OR r->'companyIds'->>0<>c::text THEN RAISE EXCEPTION 'inactive links lost'; END IF;
 RAISE EXCEPTION 'rollback fixtures' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id IN(a,t)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id=s) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) THEN RAISE EXCEPTION 'fixture leak'; END IF;
END $test$;
