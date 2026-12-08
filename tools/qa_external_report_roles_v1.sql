DO $qa$
DECLARE t uuid:=gen_random_uuid(); admin_id uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); ca uuid:=gen_random_uuid(); foreign_t uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); rid uuid:=gen_random_uuid(); st text:='qa-tech-'||t; sa text:='qa-admin-'||admin_id; su text:='qa-client-'||u; sca text:='qa-company-admin-'||ca; sf text:='qa-foreign-'||foreign_t; subject_ text; mode_ text; r jsonb; upload jsonb:=jsonb_build_object('filename','QA.pdf','base64',replace(encode(convert_to(E'%PDF-1.4\nQA synthetic bytes\n%%EOF','UTF8'),'base64'),E'\n',''));
BEGIN
 BEGIN
  INSERT INTO auditar_sst.identities(id,auth_subject,display_name,active) VALUES(t,st,'QA technician',true),(admin_id,sa,'QA Auditar admin',true),(u,su,'QA client',true),(ca,sca,'QA company admin',true),(foreign_t,sf,'QA foreign technician',true);
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions) VALUES
  (t,st,'tecnico',true,false,'[]','{}'),(admin_id,sa,'admin',true,true,'[]','{}'),(u,su,'cliente',true,false,'[]','{"naoConformidades":true,"relatorios":true}'),(ca,sca,'cliente',true,true,'[]','{"naoConformidades":true,"relatorios":true,"enviarEvidencia":true}'),(foreign_t,sf,'tecnico',true,false,'[]','{}');
  INSERT INTO auditar_sst.companies(id,name) VALUES(c,'QA own'),(other,'QA foreign');
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role) VALUES(c,t,'technician'),(c,admin_id,'auditar_admin'),(c,u,'client'),(c,ca,'company_admin'),(other,foreign_t,'technician');
  PERFORM set_config('auditar.subject',st,true);
  r:=auditar_sst.external_report_v1(c,rid,'upload',upload);
  IF r->>'status'<>'draft' THEN RAISE EXCEPTION 'tech upload failed';END IF;
  PERFORM set_config('auditar.subject',sa,true);
  r:=auditar_sst.external_report_v1(c,rid,'read');
  IF r->>'status'<>'draft' THEN RAISE EXCEPTION 'admin read failed';END IF;
  PERFORM auditar_sst.external_report_v1(c,rid,'upload',upload);
  FOREACH subject_ IN ARRAY ARRAY[su,sca,sf] LOOP
   PERFORM set_config('auditar.subject',subject_,true);
   FOREACH mode_ IN ARRAY ARRAY['list','read','file','upload','publish'] LOOP
    BEGIN
     PERFORM auditar_sst.external_report_v1(c,CASE WHEN mode_='list' THEN NULL ELSE rid END,mode_,CASE WHEN mode_='upload' THEN upload ELSE '{}'::jsonb END);
     RAISE EXCEPTION 'unauthorized mode %',mode_;
    EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
   END LOOP;
  END LOOP;
  PERFORM set_config('auditar.subject',sca,true);
  r:=auditar_sst.client_findings_filter_v1(c);
  IF r->>'total'<>'0' THEN RAISE EXCEPTION 'draft leaked';END IF;
  UPDATE auditar_sst.memberships SET active=false WHERE company_id=c AND identity_id=t;
  PERFORM set_config('auditar.subject',st,true);
  BEGIN PERFORM auditar_sst.external_report_v1(c,rid,'upload',upload);RAISE EXCEPTION 'revoked upload allowed';EXCEPTION WHEN SQLSTATE '42501' THEN NULL;END;
  RAISE EXCEPTION 'rollback QA' USING ERRCODE='PZ001';
 EXCEPTION WHEN SQLSTATE 'PZ001' THEN NULL;
 END;
END $qa$;
