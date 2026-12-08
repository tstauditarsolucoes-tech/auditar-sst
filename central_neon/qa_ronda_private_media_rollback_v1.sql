-- All fixture rows are rolled back. No real photo bytes or account data.
DO $qa$
DECLARE c uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); r uuid:=gen_random_uuid();
 asset1 uuid:=gen_random_uuid(); asset2 uuid:=gen_random_uuid(); other uuid:=gen_random_uuid();
 subject text:='qa-ronda-photo-'||a; b1 bytea:=decode('ffd8ff0102ffd9','hex'); b2 bytea:=decode('89504e470d0a1a0a0102','hex'); h1 text:=encode(sha256(b1),'hex'); h2 text:=encode(sha256(b2),'hex');
 manifest jsonb; rowdata jsonb; push_result jsonb;
BEGIN
 BEGIN
  INSERT INTO auditar_sst.companies(id,name) VALUES(c,'QA synthetic Ronda photo');
  INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES(a,subject,'QA synthetic');
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role) VALUES(c,a,'technician');
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(a,subject,'tecnico',true,false,jsonb_build_array(c),'{}');
  PERFORM set_config('auditar.subject',subject,true);
  manifest:=jsonb_build_array(jsonb_build_object('slot',1,'assetId',asset1,'mime','image/jpeg','sha256',h1,'size',7),
   jsonb_build_object('slot',2,'assetId',asset2,'mime','image/png','sha256',h2,'size',10));
  rowdata:=jsonb_build_object('company_id',c,'type','OBSERVACAO_SEGURANCA',
   'payload',jsonb_build_object('roundType','RONDA_EXPRESSA','roundId','qa-round','photoAssets',manifest)::text);
  IF auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset1,'image/jpeg',h1,7) THEN RAISE EXCEPTION 'unregistered record accepted'; END IF;
  push_result:=auditar_sst.device_sync_push(c,'qa-android','android',gen_random_uuid(),repeat('c',64),
   jsonb_build_array(jsonb_build_object('table','sst_records','id',r,'companyId',c,'deleted',false,'baseServerVersion',0,'localVersion',1,'payload',rowdata)));
  IF push_result->>'accepted'<>'1' THEN RAISE EXCEPTION 'fixture sync rejected'; END IF;
  IF NOT auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset1,'image/jpeg',h1,7)
   OR NOT auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset2,'image/png',h2,10) THEN RAISE EXCEPTION 'correct reference rejected'; END IF;
  IF auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,other,'image/jpeg',h1,7)
   OR auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset1,'image/png',h1,7)
   OR auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset1,'image/jpeg',h2,7)
   OR auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset1,'image/jpeg',h1,8)
   OR auditar_sst.ronda_photo_allowed_v1(other,'ronda-'||r,asset1,'image/jpeg',h1,7)
   OR auditar_sst.ronda_photo_allowed_v1(c,r::text,asset1,'image/jpeg',h1,7) THEN RAISE EXCEPTION 'mismatched reference accepted'; END IF;
  IF auditar_sst.private_media_allowed_v1(c,'ronda-'||r) THEN RAISE EXCEPTION 'conventional route authorized Ronda'; END IF;
  IF auditar_sst.ronda_photo_put_v1(c,'ronda-'||r,asset1,'image/jpeg',h1,b1)<>'created'
   OR auditar_sst.ronda_photo_put_v1(c,'ronda-'||r,asset2,'image/png',h2,b2)<>'created' THEN RAISE EXCEPTION 'write failed'; END IF;
  IF auditar_sst.ronda_photo_put_v1(c,'ronda-'||r,asset1,'image/jpeg',h1,b1)<>'exists' THEN RAISE EXCEPTION 'retry duplicated'; END IF;
  IF decode(auditar_sst.ronda_photo_get_v1(c,'ronda-'||r,asset1)->>'base64','base64')<>b1
   OR decode(auditar_sst.ronda_photo_get_v1(c,'ronda-'||r,asset2)->>'base64','base64')<>b2
   OR (SELECT count(*) FROM auditar_sst.ronda_private_media_v1 WHERE company_id=c)<>2 THEN RAISE EXCEPTION 'photo integrity or count mismatch'; END IF;
  BEGIN
   PERFORM auditar_sst.ronda_photo_put_v1(c,'ronda-'||r,asset1,'image/jpeg',h2,b1);
   RAISE EXCEPTION 'bad checksum accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  UPDATE auditar_sst.memberships SET active=false WHERE company_id=c AND identity_id=a;
  IF auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset1,'image/jpeg',h1,7) THEN RAISE EXCEPTION 'revoked membership accepted'; END IF;
  BEGIN
   PERFORM auditar_sst.ronda_photo_get_v1(c,'ronda-'||r,asset1);
   RAISE EXCEPTION 'revoked read accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE auditar_sst.memberships SET active=true WHERE company_id=c AND identity_id=a;
  UPDATE auditar_sst.device_records SET deleted=true,payload=NULL WHERE company_id=c AND record_id=r::text;
  IF auditar_sst.ronda_photo_allowed_v1(c,'ronda-'||r,asset1,'image/jpeg',h1,7) THEN RAISE EXCEPTION 'deleted Ronda accepted'; END IF;
  RAISE EXCEPTION USING ERRCODE='ZQ002',MESSAGE='synthetic authorization passed; rollback';
 EXCEPTION WHEN SQLSTATE 'ZQ002' THEN NULL; END;
 IF EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c) OR EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=a)
 OR EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c) OR EXISTS(SELECT 1 FROM auditar_sst.ronda_private_media_v1 WHERE company_id=c) THEN RAISE EXCEPTION 'rollback failed'; END IF;
END $qa$;
