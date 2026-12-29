-- Minha CIPA: correções da revisão independente (docs/REVISAO_CHATGPT_CICLO_CIPA_20261229.md).
-- Troca cipa_member_invite_v1 (de dfc5adbc) e cipa_member_scope() (de c82b6fb7). Nenhuma tabela.
-- CICLO-01: o convite e a recondução travam empresa e mandato na ordem do salvamento do mandato,
--   e a área do integrante exige o mandato ativo e em vigor, não só o vínculo.
-- CICLO-03: encerrar o mandato encerra os convites pendentes dele (histórico e auditoria); um convite
--   pendente de mandato que já acabou não trava um convite novo.
-- CICLO-05: a consulta do primeiro acesso recusa e-mail com convite de cliente ou diretoria vigente.
-- CICLO-06: título de mandato de até 300 (o que o mandato aceita); a área mostra os primeiros 200 e
--   acompanha o título atual.
-- CICLO-08: a lista segue o mandato e separa "encerrado com o mandato" de "acesso encerrado".
BEGIN;
SELECT pg_advisory_xact_lock(471902603);
DO $guard$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)') AND md5(prosrc) IN ('dfc5adbcced6f9ec555a024acfe0d055','3b49205044d16d790186ed864a5a8375') AND prosecdef) THEN
  RAISE EXCEPTION 'unexpected definition: cipa_member_invite_v1(text,uuid,jsonb)';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=to_regprocedure('auditar_sst.cipa_member_scope()') AND md5(prosrc) IN ('c82b6fb7c0e4b40cabe1f44c778555d2','3bec0099f7decd091344bc216705a01d') AND prosecdef) THEN
  RAISE EXCEPTION 'unexpected definition: cipa_member_scope()';
 END IF;
END $guard$;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_invite_v1(p_mode text,p_company uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE
 uuid_re constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
 a uuid; s text; e text; w text; role_name text; rep text; job text; m uuid; ident uuid; provider uuid; busy boolean:=false;
 r auditar_sst.cipa_member_invites_v1%ROWTYPE; md auditar_sst.cipa_mandates_v1%ROWTYPE; lk auditar_sst.cipa_member_links%ROWTYPE;
 display text; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; stop date; ic uuid;
BEGIN
 IF p_mode IS NULL OR p_mode NOT IN ('save','cancel','list','pending','accept','revoke','sync') THEN
  RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023';
 END IF;

 IF p_mode='pending' THEN
  IF p_company IS NOT NULL OR p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' OR p_payload-'email'<>'{}'::jsonb
     OR jsonb_typeof(p_payload->'email') IS DISTINCT FROM 'string' THEN
   RAISE EXCEPTION 'invalid lookup' USING ERRCODE='22023';
  END IF;
  e:=p_payload->>'email';
  IF e<>lower(btrim(e)) OR length(e)>254 THEN RAISE EXCEPTION 'invalid lookup' USING ERRCODE='22023'; END IF;
  SELECT * INTO r FROM auditar_sst.cipa_member_invites_v1 WHERE email=e AND status='pending' AND expires_at>now();
  IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=r.company_id AND active)
     OR NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_mandates_v1 x WHERE x.company_id=r.company_id AND x.id=r.mandate_id AND x.status='active' AND today BETWEEN x.starts_on AND x.ends_on)
     OR (SELECT count(*) FROM neon_auth."user" u WHERE lower(u.email)=e)>1
     OR EXISTS(SELECT 1 FROM neon_auth."user" u WHERE lower(u.email)=e AND coalesce(u.banned,false))
     OR EXISTS(SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text WHERE lower(u.email)=e) THEN
   RETURN jsonb_build_object('ok',true,'available',false);
  END IF;
  -- Same rule as acceptance: never offer one profile while another invitation for the e-mail is live.
  IF to_regclass('auditar_sst.original_client_invites_v1') IS NOT NULL THEN
   EXECUTE 'SELECT EXISTS(SELECT 1 FROM auditar_sst.original_client_invites_v1 x WHERE x.email=$1 AND x.status=''pending'' AND x.expires_at>now())' INTO busy USING e;
  END IF;
  IF NOT busy AND to_regclass('auditar_sst.original_director_access_v1') IS NOT NULL THEN
   EXECUTE 'SELECT EXISTS(SELECT 1 FROM auditar_sst.original_director_access_v1 x WHERE x.email=$1 AND x.status=''pending'' AND x.expires_at>now())' INTO busy USING e;
  END IF;
  IF busy THEN RETURN jsonb_build_object('ok',true,'available',false); END IF;
  SELECT btrim(d.payload->>'name') INTO display FROM auditar_sst.device_records d
   WHERE d.company_id=r.company_id AND d.table_name='workers' AND d.record_id=r.worker_id AND NOT d.deleted;
  IF display IS NULL OR length(display) NOT BETWEEN 1 AND 200 THEN RETURN jsonb_build_object('ok',true,'available',false); END IF;
  SELECT u.id INTO provider FROM neon_auth."user" u WHERE lower(u.email)=e;
  RETURN jsonb_build_object('ok',true,'available',true,'name',display,'subject',provider::text);
 END IF;

 IF p_mode='accept' THEN
  IF p_company IS NOT NULL OR p_payload IS NOT NULL THEN RAISE EXCEPTION 'invalid acceptance' USING ERRCODE='22023'; END IF;
  s:=nullif(current_setting('auditar.subject',true),'');
  IF s IS NULL OR s !~ uuid_re THEN RAISE EXCEPTION 'subject unavailable' USING ERRCODE='42501'; END IF;
  -- Same lock as identity setup elsewhere: one account, one identity.
  PERFORM pg_advisory_xact_lock(471902603);
  IF EXISTS(SELECT 1 FROM auditar_sst.identities WHERE auth_subject=s) THEN RAISE EXCEPTION 'already registered' USING ERRCODE='23505'; END IF;
  SELECT lower(u.email) INTO e FROM neon_auth."user" u
   WHERE u.id=s::uuid AND u."emailVerified" AND NOT coalesce(u.banned,false)
    AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0);
  IF NOT FOUND THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
  -- A session opened before the password reset may belong to someone who
  -- created the account without controlling the mailbox.
  IF EXISTS(SELECT 1 FROM neon_auth.session ss WHERE ss."userId"=s::uuid AND ss."expiresAt">now()) THEN
   RAISE EXCEPTION 'provider session open' USING ERRCODE='23514';
  END IF;
  -- A pending client or director invitation for the same e-mail: never pick a profile for the person.
  IF to_regclass('auditar_sst.original_client_invites_v1') IS NOT NULL THEN
   EXECUTE 'SELECT EXISTS(SELECT 1 FROM auditar_sst.original_client_invites_v1 x WHERE x.email=$1 AND x.status=''pending'' AND x.expires_at>now())' INTO busy USING e;
  END IF;
  IF NOT busy AND to_regclass('auditar_sst.original_director_access_v1') IS NOT NULL THEN
   EXECUTE 'SELECT EXISTS(SELECT 1 FROM auditar_sst.original_director_access_v1 x WHERE x.email=$1 AND x.status=''pending'' AND x.expires_at>now())' INTO busy USING e;
  END IF;
  IF busy THEN RAISE EXCEPTION 'ambiguous invitation' USING ERRCODE='23505'; END IF;
  -- Lock order shared with the mandate save and its sync: company, invitation, mandate.
  SELECT x.company_id INTO ic FROM auditar_sst.cipa_member_invites_v1 x WHERE x.email=e AND x.status='pending' AND x.expires_at>now();
  IF NOT FOUND THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=ic AND active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
  SELECT * INTO r FROM auditar_sst.cipa_member_invites_v1 WHERE email=e AND status='pending' AND expires_at>now() FOR UPDATE;
  IF NOT FOUND OR r.company_id<>ic THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 x WHERE x.company_id=r.company_id AND x.id=r.mandate_id AND x.status='active' AND today BETWEEN x.starts_on AND x.ends_on FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
  -- The name comes from the registered worker, never from the e-mail.
  SELECT btrim(d.payload->>'name') INTO display FROM auditar_sst.device_records d
   WHERE d.company_id=r.company_id AND d.table_name='workers' AND d.record_id=r.worker_id AND NOT d.deleted;
  IF display IS NULL OR length(display) NOT BETWEEN 1 AND 200 THEN RAISE EXCEPTION 'worker unavailable' USING ERRCODE='42501'; END IF;
  IF EXISTS(SELECT 1 FROM auditar_sst.cipa_member_profiles_v1 p WHERE p.company_id=r.company_id AND p.mandate_id=r.mandate_id AND p.worker_id=r.worker_id)
     OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links x WHERE x.id=r.id) THEN
   RAISE EXCEPTION 'duplicate member' USING ERRCODE='23505';
  END IF;
  INSERT INTO auditar_sst.identities(auth_subject,display_name,active) VALUES(s,display,true) RETURNING id INTO ident;
  INSERT INTO auditar_sst.cipa_member_links(id,company_id,identity_id,mandate_id,mandate_title,cipa_role,starts_on,ends_on,active)
   VALUES(r.id,r.company_id,ident,r.mandate_id,left(md.title,200),r.cipa_role,md.starts_on,md.ends_on,true);
  INSERT INTO auditar_sst.cipa_member_profiles_v1(company_id,mandate_id,member_id,worker_id,representation,job_title,revision,confirmed_by)
   VALUES(r.company_id,r.mandate_id,r.id,r.worker_id,r.representation,r.job_title,1,r.requested_by);
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
   VALUES(r.company_id,r.requested_by,'cipa_member_access_granted','cipa_member',r.id,jsonb_build_object('mandateId',r.mandate_id,'role',r.cipa_role,'invite',true));
  UPDATE auditar_sst.cipa_member_invites_v1 SET status='accepted',identity_id=ident,accepted_at=now(),updated_at=now() WHERE id=r.id;
  RETURN jsonb_build_object('ok',true,'accepted',true,'name',display);
 END IF;

 -- Staff of this company: technician or ADM with access.
 a:=auditar_sst.actor_id();
 IF a IS NULL OR p_company IS NULL OR NOT auditar_sst.staff_access(a,p_company)
    OR NOT coalesce(auditar_sst.company_role(p_company) IN ('technician','auditar_admin'),false) THEN
  RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';
 END IF;
 IF p_payload IS NULL OR jsonb_typeof(p_payload)<>'object' THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;

 IF p_mode='list' THEN
  IF p_payload-'mandateId'<>'{}'::jsonb OR coalesce(p_payload->>'mandateId','') !~ uuid_re THEN RAISE EXCEPTION 'invalid list' USING ERRCODE='22023'; END IF;
  m:=(p_payload->>'mandateId')::uuid;
  SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=p_company AND id=m;
  RETURN jsonb_build_object('ok',true,'companyId',p_company,'mandateId',m,'invites',coalesce((SELECT jsonb_agg(jsonb_build_object(
    'id',x.id,'email',x.email,'workerId',x.worker_id,
    'workerName',(SELECT btrim(d.payload->>'name') FROM auditar_sst.device_records d WHERE d.company_id=x.company_id AND d.table_name='workers' AND d.record_id=x.worker_id AND NOT d.deleted),
    'role',x.cipa_role,'representation',x.representation,'jobTitle',x.job_title,'status',x.status,
    'expiresAt',x.expires_at,'expired',x.status='pending' AND x.expires_at<=now(),'acceptedAt',x.accepted_at,
    'access',(SELECT CASE
       WHEN NOT l.active THEN CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.audit_events ev WHERE ev.company_id=l.company_id AND ev.entity_id=l.id
         AND ev.event_type='cipa_member_access_revoked') THEN 'revoked' ELSE 'ended' END
       WHEN coalesce(md.status,'')<>'active' OR today>least(l.ends_on,md.ends_on) THEN 'ended'
       WHEN today<greatest(l.starts_on,md.starts_on) THEN 'scheduled' ELSE 'active' END
      FROM auditar_sst.cipa_member_links l WHERE l.id=x.id AND l.company_id=x.company_id AND l.mandate_id=x.mandate_id AND x.status='accepted')) ORDER BY x.created_at DESC,x.id)
   FROM auditar_sst.cipa_member_invites_v1 x WHERE x.company_id=p_company AND x.mandate_id=m AND x.status IN ('pending','accepted')),'[]'::jsonb));
 END IF;

 IF p_mode='cancel' THEN
  IF p_payload-'id'<>'{}'::jsonb OR coalesce(p_payload->>'id','') !~ uuid_re THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
  SELECT * INTO r FROM auditar_sst.cipa_member_invites_v1 WHERE id=(p_payload->>'id')::uuid AND company_id=p_company FOR UPDATE;
  IF NOT FOUND OR r.status<>'pending' THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  UPDATE auditar_sst.cipa_member_invites_v1 SET status='cancelled',updated_at=now() WHERE id=r.id;
  RETURN jsonb_build_object('ok',true,'id',r.id,'status','cancelled');
 END IF;

 IF p_mode='revoke' THEN
  IF p_payload-ARRAY['mandateId','id']<>'{}'::jsonb OR coalesce(p_payload->>'mandateId','') !~ uuid_re OR coalesce(p_payload->>'id','') !~ uuid_re THEN
   RAISE EXCEPTION 'invalid revocation' USING ERRCODE='22023';
  END IF;
  SELECT * INTO lk FROM auditar_sst.cipa_member_links
   WHERE id=(p_payload->>'id')::uuid AND company_id=p_company AND mandate_id=(p_payload->>'mandateId')::uuid FOR UPDATE;
  IF NOT FOUND OR NOT lk.active THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='23505'; END IF;
  UPDATE auditar_sst.cipa_member_links SET active=false WHERE id=lk.id;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
   VALUES(p_company,a,'cipa_member_access_revoked','cipa_member',lk.id,jsonb_build_object('mandateId',lk.mandate_id,'role',lk.cipa_role));
  RETURN jsonb_build_object('ok',true,'id',lk.id,'status','revoked');
 END IF;

 IF p_mode='sync' THEN
  IF p_payload-'mandateId'<>'{}'::jsonb OR coalesce(p_payload->>'mandateId','') !~ uuid_re THEN RAISE EXCEPTION 'invalid sync' USING ERRCODE='22023'; END IF;
  SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=p_company AND id=(p_payload->>'mandateId')::uuid FOR SHARE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',true,'mandateId',p_payload->>'mandateId','status',NULL); END IF;
  -- An ended mandate closes its links now; otherwise they stay within its period.
  stop:=CASE WHEN md.status='ended' THEN least(md.ends_on,today-1) ELSE md.ends_on END;
  UPDATE auditar_sst.cipa_member_links l SET active=false
   WHERE l.company_id=p_company AND l.mandate_id=md.id AND l.active AND greatest(l.starts_on,md.starts_on)>least(l.ends_on,stop);
  UPDATE auditar_sst.cipa_member_links l SET starts_on=greatest(l.starts_on,md.starts_on),ends_on=least(l.ends_on,stop)
   WHERE l.company_id=p_company AND l.mandate_id=md.id AND l.active AND (l.starts_on<md.starts_on OR l.ends_on>stop);
  -- An extension in force reaches the links not followed by a later link of the same person here.
  IF md.status='active' THEN
   UPDATE auditar_sst.cipa_member_links l SET ends_on=md.ends_on
    WHERE l.company_id=p_company AND l.mandate_id=md.id AND l.active AND l.ends_on<md.ends_on
      AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links o WHERE o.identity_id=l.identity_id AND o.company_id=l.company_id AND o.id<>l.id AND o.starts_on>l.ends_on);
  END IF;
  -- The member area shows the current title of the mandate.
  UPDATE auditar_sst.cipa_member_links l SET mandate_title=left(md.title,200)
   WHERE l.company_id=p_company AND l.mandate_id=md.id AND l.mandate_title<>left(md.title,200);
  -- A mandate that is over closes its pending invitations; the rows stay as history.
  IF md.status<>'active' OR today>md.ends_on THEN
   WITH closed AS (UPDATE auditar_sst.cipa_member_invites_v1 i SET status='cancelled',updated_at=now()
     WHERE i.company_id=p_company AND i.mandate_id=md.id AND i.status='pending' RETURNING i.id)
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
    SELECT p_company,a,'cipa_member_invite_cancelled','cipa_member_invite',closed.id,jsonb_build_object('mandateId',md.id,'reason','mandate_closed') FROM closed;
  END IF;
  RETURN jsonb_build_object('ok',true,'mandateId',md.id,'status',md.status);
 END IF;

 -- save
 IF p_payload-ARRAY['mandateId','email','workerId','role','representation','jobTitle']<>'{}'::jsonb
    OR coalesce(p_payload->>'mandateId','') !~ uuid_re
    OR jsonb_typeof(p_payload->'email') IS DISTINCT FROM 'string' OR jsonb_typeof(p_payload->'workerId') IS DISTINCT FROM 'string'
    OR jsonb_typeof(p_payload->'role') IS DISTINCT FROM 'string' OR jsonb_typeof(p_payload->'representation') IS DISTINCT FROM 'string'
    OR jsonb_typeof(p_payload->'jobTitle') IS DISTINCT FROM 'string' THEN
  RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023';
 END IF;
 m:=(p_payload->>'mandateId')::uuid; e:=lower(btrim(p_payload->>'email')); w:=p_payload->>'workerId';
 role_name:=p_payload->>'role'; rep:=p_payload->>'representation'; job:=btrim(p_payload->>'jobTitle');
 IF e !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' OR length(e) NOT BETWEEN 6 AND 254
    OR w<>btrim(w) OR length(w) NOT BETWEEN 1 AND 200 OR length(job)>160
    OR role_name NOT IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado')
    OR rep NOT IN ('Empregador','Empregados','Designado') OR (role_name='Membro designado') IS DISTINCT FROM (rep='Designado') THEN
  RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 -- Company, then mandate: the order of the mandate save. A mandate ended meanwhile is seen here.
 PERFORM 1 FROM auditar_sst.companies WHERE id=p_company AND active FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 x WHERE x.company_id=p_company AND x.id=m AND x.status='active' AND today BETWEEN x.starts_on AND x.ends_on FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
 SELECT btrim(d.payload->>'name') INTO display FROM auditar_sst.device_records d
  WHERE d.company_id=p_company AND d.table_name='workers' AND d.record_id=w AND NOT d.deleted;
 IF display IS NULL OR length(display) NOT BETWEEN 1 AND 200 THEN
  RAISE EXCEPTION 'worker unavailable' USING ERRCODE='42501';
 END IF;
 -- A pending invitation for this e-mail or worker that expired, or whose mandate is over, is
 -- closed; the row stays as history.
 UPDATE auditar_sst.cipa_member_invites_v1 i SET status='cancelled',updated_at=now()
  WHERE i.status='pending' AND (i.email=e OR i.company_id=p_company AND i.mandate_id=m AND i.worker_id=w)
   AND (i.expires_at<=now() OR NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_mandates_v1 x
     WHERE x.company_id=i.company_id AND x.id=i.mandate_id AND x.status='active' AND today<=x.ends_on));
 -- A pending client or director invitation for the same e-mail wins over a new member invitation.
 IF to_regclass('auditar_sst.original_client_invites_v1') IS NOT NULL THEN
  EXECUTE 'SELECT EXISTS(SELECT 1 FROM auditar_sst.original_client_invites_v1 x WHERE x.email=$1 AND x.status=''pending'' AND x.expires_at>now())' INTO busy USING e;
 END IF;
 IF NOT busy AND to_regclass('auditar_sst.original_director_access_v1') IS NOT NULL THEN
  EXECUTE 'SELECT EXISTS(SELECT 1 FROM auditar_sst.original_director_access_v1 x WHERE x.email=$1 AND x.status=''pending'' AND x.expires_at>now())' INTO busy USING e;
 END IF;
 -- One pending invitation per e-mail and per worker; the worker once per mandate.
 IF busy OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.status='pending' AND (x.email=e OR x.company_id=p_company AND x.mandate_id=m AND x.worker_id=w))
    OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_profiles_v1 p WHERE p.company_id=p_company AND p.mandate_id=m AND p.worker_id=w) THEN
  RAISE EXCEPTION 'invitation conflict' USING ERRCODE='23505';
 END IF;
 SELECT i.id INTO ident FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text WHERE lower(u.email)=e LIMIT 1;
 IF FOUND THEN
  -- An existing account is reconducted only when it is a CIPA member account of
  -- this company for this same worker, and nothing else: no SST, client or
  -- director access, one provider account, verified and not blocked, not
  -- already in this mandate, and no current link in another company.
  IF (SELECT count(*) FROM neon_auth."user" u WHERE lower(u.email)=e)<>1
     OR NOT EXISTS(SELECT 1 FROM auditar_sst.identities i JOIN neon_auth."user" u ON u.id::text=i.auth_subject
                   WHERE i.id=ident AND i.active AND lower(u.email)=e AND u."emailVerified" AND NOT coalesce(u.banned,false))
     OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=ident)
     OR EXISTS(SELECT 1 FROM auditar_sst.memberships x WHERE x.identity_id=ident)
     OR NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links l JOIN auditar_sst.cipa_member_profiles_v1 p
                    ON p.company_id=l.company_id AND p.mandate_id=l.mandate_id AND p.member_id=l.id
                   WHERE l.identity_id=ident AND l.company_id=p_company AND p.worker_id=w)
     OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links l WHERE l.identity_id=ident AND l.company_id=p_company AND l.mandate_id=m)
     OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links l WHERE l.identity_id=ident AND l.active AND l.company_id<>p_company
                AND l.starts_on<=md.ends_on AND l.ends_on>=md.starts_on) THEN
   RAISE EXCEPTION 'invitation conflict' USING ERRCODE='23505';
  END IF;
  -- Exactly one current link: an overlapping link of this company ends the
  -- day before the new mandate; one that would start inside it is closed.
  UPDATE auditar_sst.cipa_member_links SET ends_on=md.starts_on-1
   WHERE identity_id=ident AND company_id=p_company AND active AND starts_on<md.starts_on AND ends_on>=md.starts_on;
  UPDATE auditar_sst.cipa_member_links SET active=false
   WHERE identity_id=ident AND company_id=p_company AND active AND starts_on>=md.starts_on AND starts_on<=md.ends_on;
  INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,job_title,status,requested_by,identity_id,accepted_at)
   VALUES(p_company,m,e,w,role_name,rep,job,'accepted',a,ident,now()) RETURNING * INTO r;
  INSERT INTO auditar_sst.cipa_member_links(id,company_id,identity_id,mandate_id,mandate_title,cipa_role,starts_on,ends_on,active)
   VALUES(r.id,p_company,ident,m,left(md.title,200),role_name,md.starts_on,md.ends_on,true);
  INSERT INTO auditar_sst.cipa_member_profiles_v1(company_id,mandate_id,member_id,worker_id,representation,job_title,revision,confirmed_by)
   VALUES(p_company,m,r.id,w,rep,job,1,a);
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
   VALUES(p_company,a,'cipa_member_access_granted','cipa_member',r.id,jsonb_build_object('mandateId',m,'role',role_name,'renewal',true));
  RETURN jsonb_build_object('ok',true,'id',r.id,'status','accepted','renewed',true,'name',display);
 END IF;
 INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,job_title,requested_by)
  VALUES(p_company,m,e,w,role_name,rep,job,a) RETURNING * INTO r;
 RETURN jsonb_build_object('ok',true,'id',r.id,'status','pending','expiresAt',r.expires_at);
END $$;


REVOKE ALL ON FUNCTION auditar_sst.cipa_member_invite_v1(text,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.cipa_member_invite_v1(text,uuid,jsonb) TO auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_scope() RETURNS auditar_sst.cipa_member_links
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
 AS $$
DECLARE a uuid:=auditar_sst.actor_id(); m auditar_sst.cipa_member_links%ROWTYPE; n int; d date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 -- 20261229: the mandate must be active and in force too, not only the link.
 SELECT count(*) INTO n FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active
  JOIN auditar_sst.cipa_mandates_v1 md ON md.company_id=l.company_id AND md.id=l.mandate_id AND md.status='active' AND d BETWEEN md.starts_on AND md.ends_on
  WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on;
 IF n<>1 THEN RAISE EXCEPTION 'member scope unavailable' USING ERRCODE='42501'; END IF;
 SELECT l.* INTO m FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active
  JOIN auditar_sst.cipa_mandates_v1 md ON md.company_id=l.company_id AND md.id=l.mandate_id AND md.status='active' AND d BETWEEN md.starts_on AND md.ends_on
  WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on;
 RETURN m;
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_scope() FROM PUBLIC;
COMMIT;
