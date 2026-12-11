-- Candidate only: coordinator assigns migration number after review.
-- Requires verified provider account, explicit global ADM confirmation.
-- No general SST memberships, legacy role, password handling, or auto-grants.
CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_account_prepare_v1(c uuid,m uuid,member uuid,subject uuid,worker text,role_name text,rep text,job text,confirmed boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $fn$
DECLARE a uuid:=auditar_sst.require_global_admin(); i auditar_sst.identities%ROWTYPE;
 md auditar_sst.cipa_mandates_v1%ROWTYPE; l auditar_sst.cipa_member_links%ROWTYPE;
 display text; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; profile jsonb;
BEGIN
 IF confirmed IS DISTINCT FROM true OR c IS NULL OR m IS NULL OR member IS NULL OR subject IS NULL
 OR worker IS NULL OR worker<>btrim(worker) OR length(worker) NOT BETWEEN 1 AND 200
 OR role_name IS NULL OR role_name NOT IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado')
 OR rep IS NULL OR rep NOT IN ('Empregador','Empregados','Designado')
 OR (role_name='Membro designado') IS DISTINCT FROM (rep='Designado')
 OR job IS NULL OR length(job)>160 THEN RAISE EXCEPTION 'invalid confirmation' USING ERRCODE='22023'; END IF;
 -- Serialize identity setup and company-specific CIPA writes.
 PERFORM pg_advisory_xact_lock(471902603);
 PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=c AND identity_id=a AND active AND role='auditar_admin') THEN RAISE EXCEPTION 'company administrator membership required' USING ERRCODE='42501'; END IF;
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m AND status='active' AND today BETWEEN starts_on AND ends_on;
 IF NOT FOUND OR length(md.title)>200 THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
 -- Name is taken from the actual worker, never inferred from provider email.
 SELECT btrim(payload->>'name') INTO display FROM auditar_sst.device_records
 WHERE company_id=c AND table_name='workers' AND record_id=worker AND NOT deleted;
 IF display IS NULL OR length(display) NOT BETWEEN 1 AND 200 THEN RAISE EXCEPTION 'worker unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM neon_auth."user" u WHERE u.id=subject AND u."emailVerified" AND NOT coalesce(u.banned,false)
 AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0))
 THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 SELECT * INTO i FROM auditar_sst.identities WHERE auth_subject=subject::text FOR UPDATE;
 IF FOUND THEN
  IF i.id=a OR i.display_name IS DISTINCT FROM display
   OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=i.id)
   OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE identity_id=i.id)
  THEN RAISE EXCEPTION 'identity requires separate review' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO auditar_sst.identities(auth_subject,display_name,active) VALUES(subject::text,display,false) RETURNING * INTO i;
 END IF;
 SELECT * INTO l FROM auditar_sst.cipa_member_links WHERE id=member;
 IF FOUND THEN
  IF l.company_id<>c OR l.mandate_id<>m OR l.identity_id<>i.id OR l.cipa_role<>role_name
   OR l.starts_on<>md.starts_on OR l.ends_on<>md.ends_on OR l.mandate_title<>md.title OR NOT l.active
   OR NOT i.active OR NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_profiles_v1 p WHERE p.company_id=c AND p.mandate_id=m AND p.member_id=member AND p.worker_id=worker AND p.representation=rep AND p.job_title=btrim(job))
  THEN RAISE EXCEPTION 'existing link requires review' USING ERRCODE='23505'; END IF;
  IF EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links x WHERE x.identity_id=i.id AND x.id<>member AND x.active AND x.starts_on<=md.ends_on AND x.ends_on>=md.starts_on)
  THEN RAISE EXCEPTION 'overlapping member scope' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('ok',true,'memberId',member,'companyId',c,'mandateId',m,'active',true,'created',false);
 END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links x WHERE x.identity_id=i.id AND (x.company_id=c AND x.mandate_id=m OR x.active AND x.starts_on<=md.ends_on AND x.ends_on>=md.starts_on))
 OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_profiles_v1 p WHERE p.company_id=c AND p.mandate_id=m AND p.worker_id=worker)
 THEN RAISE EXCEPTION 'duplicate or overlapping link' USING ERRCODE='23505'; END IF;
 UPDATE auditar_sst.identities SET active=true WHERE id=i.id AND NOT active;
 INSERT INTO auditar_sst.cipa_member_links(id,company_id,identity_id,mandate_id,mandate_title,cipa_role,starts_on,ends_on,active)
 VALUES(member,c,i.id,m,md.title,role_name,md.starts_on,md.ends_on,true);
 profile:=auditar_sst.cipa_member_profiles_v1(c,m,'save',member,jsonb_build_object('baseVersion',0,'workerId',worker,'representation',rep,'jobTitle',btrim(job),'confirmed',true));
 IF profile->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'profile unavailable' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
 VALUES(c,a,'cipa_member_access_granted','cipa_member',member,jsonb_build_object('mandateId',m,'role',role_name));
 RETURN jsonb_build_object('ok',true,'memberId',member,'companyId',c,'mandateId',m,'active',true,'created',true);
END $fn$;
REVOKE ALL ON FUNCTION auditar_sst.cipa_member_account_prepare_v1(uuid,uuid,uuid,uuid,text,text,text,text,boolean) FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_access_revoke_v1(c uuid,m uuid,member uuid,reason text,confirmed boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $fn$
DECLARE a uuid:=auditar_sst.require_global_admin(); l auditar_sst.cipa_member_links%ROWTYPE;
BEGIN
 IF confirmed IS DISTINCT FROM true OR c IS NULL OR m IS NULL OR member IS NULL OR reason IS NULL OR length(btrim(reason)) NOT BETWEEN 8 AND 500 THEN RAISE EXCEPTION 'invalid confirmation' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=c AND identity_id=a AND active AND role='auditar_admin') THEN RAISE EXCEPTION 'company administrator membership required' USING ERRCODE='42501'; END IF;
 SELECT * INTO l FROM auditar_sst.cipa_member_links WHERE id=member AND company_id=c AND mandate_id=m FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='42501'; END IF;
 IF l.active THEN
  UPDATE auditar_sst.cipa_member_links SET active=false WHERE id=member AND company_id=c AND mandate_id=m AND active;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
  VALUES(c,a,'cipa_member_access_revoked','cipa_member',member,jsonb_build_object('mandateId',m,'reason',btrim(reason)));
 END IF;
 -- Keep identity, profile, signatures and historical records intact.
 RETURN jsonb_build_object('ok',true,'memberId',member,'companyId',c,'mandateId',m,'active',false);
END $fn$;
REVOKE ALL ON FUNCTION auditar_sst.cipa_member_access_revoke_v1(uuid,uuid,uuid,text,boolean) FROM PUBLIC,auditar_sst_api;
