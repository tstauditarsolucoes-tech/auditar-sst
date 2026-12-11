-- Only run on an isolated homologation database with migration 092 applied.
-- All synthetic rows, including provider fixtures, are rolled back by a subtransaction.
DO $test$
DECLARE a uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); t uuid; c1 uuid; c2 uuid; r jsonb; admin_subject text:=gen_random_uuid()::text; suffix text:=replace(gen_random_uuid()::text,'-','');
BEGIN
 BEGIN
 INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(a,admin_subject,'QA admin synthetic',true);
 INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES(a,'qa-admin-'||suffix,'admin',true,true,'[]','{}');
 PERFORM set_config('auditar.subject',admin_subject,true);
 r:=auditar_sst.original_company_create_v2('qa-a-'||suffix,'QA A',NULL,'Teresina','PI'); c1:=(r->'company'->>'id')::uuid;
 r:=auditar_sst.original_company_create_v2('qa-b-'||suffix,'QA B',NULL,NULL,NULL); c2:=(r->'company'->>'id')::uuid;
 r:=auditar_sst.original_company_edit_v1(c1,'QA A editada','98765432101234','Parnaíba','PI');
 IF r->'company'->>'name'<>'QA A editada' OR r->'company'->>'city'<>'Parnaíba' THEN RAISE EXCEPTION 'edit failed'; END IF;
 BEGIN PERFORM auditar_sst.original_company_edit_v1(c2,'QA B','98765432101234',NULL,NULL); RAISE EXCEPTION 'duplicate accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN PERFORM auditar_sst.original_technician_prepare_v1(s,'qa-tech-'||suffix,'QA Técnico',ARRAY[c1]); RAISE EXCEPTION 'unverified accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
 INSERT INTO neon_auth."user"(id,name,email,"emailVerified",banned) VALUES(s,'QA synthetic','qa-'||suffix||'@example.invalid',true,false);
 INSERT INTO neon_auth.account("accountId","providerId","userId",password,"updatedAt") VALUES(s::text,'credential',s,'synthetic-not-a-valid-hash',now());
 r:=auditar_sst.original_technician_prepare_v1(s,'qa-tech-'||suffix,'QA Técnico',ARRAY[c1]); t:=(r->>'id')::uuid;
 IF r->>'active'<>'false' OR r->>'created'<>'true' THEN RAISE EXCEPTION 'prepare failed'; END IF;
 r:=auditar_sst.original_technician_prepare_v1(s,'qa-tech-'||suffix,'QA Técnico',ARRAY[c1]); IF r->>'created'<>'false' THEN RAISE EXCEPTION 'idempotence failed'; END IF;
 PERFORM set_config('auditar.subject',s::text,true);
 BEGIN PERFORM auditar_sst.device_session(); RAISE EXCEPTION 'inactive allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('auditar.subject',admin_subject,true);
 r:=auditar_sst.original_technician_edit_v1(t,'QA Técnico atualizado',ARRAY[c1,c2],true);
 IF r->>'active'<>'true' THEN RAISE EXCEPTION 'activate failed'; END IF;
 PERFORM set_config('auditar.subject',s::text,true);
 r:=auditar_sst.device_session(); IF r->>'role'<>'tecnico' OR jsonb_array_length(r->'companies')<>2 THEN RAISE EXCEPTION 'scope failed'; END IF;
 BEGIN PERFORM auditar_sst.original_company_edit_v1(c1,'Unauthorized',NULL,NULL,NULL); RAISE EXCEPTION 'technician edited company'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM auditar_sst.original_technician_edit_v1(t,'Unauthorized',ARRAY[c1],true); RAISE EXCEPTION 'technician edited itself'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('auditar.subject',admin_subject,true);
 PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico atualizado',ARRAY[c2],true);
 PERFORM set_config('auditar.subject',s::text,true);
 r:=auditar_sst.device_session(); IF jsonb_array_length(r->'companies')<>1 OR r->'companies'->0->>'id'<>c2::text THEN RAISE EXCEPTION 'link revoke failed'; END IF;
 PERFORM set_config('auditar.subject',admin_subject,true);
 PERFORM auditar_sst.original_technician_edit_v1(t,'QA Técnico atualizado',ARRAY[c2],false);
 PERFORM set_config('auditar.subject',s::text,true);
 BEGIN PERFORM auditar_sst.device_session(); RAISE EXCEPTION 'revoked allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 RAISE EXCEPTION 'rollback synthetic fixtures' USING ERRCODE='Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=a OR id=t) OR EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id IN(c1,c2)) OR EXISTS(SELECT 1 FROM neon_auth."user" WHERE id=s) THEN RAISE EXCEPTION 'fixture leak'; END IF;
END $test$;
