-- Minha CIPA: acesso do integrante por convite (homologação, 28/12/2026).
-- O técnico (ou ADM) da empresa convida o integrante do mandato ativo pelo
-- e-mail, com o trabalhador cadastrado, a função, a representação e o cargo.
-- O integrante confirma o e-mail e cria a senha no Primeiro acesso; o aceite
-- exige conta verificada com senha, nenhuma sessão aberta antes da troca de
-- senha e um convite pendente para aquele e-mail. O aceite cria só a
-- identidade do integrante, o vínculo do mandato e o perfil: nenhum acesso ao
-- SST, ao painel do cliente ou a outra empresa. Aplicar DEPOIS do servidor.
CREATE TABLE IF NOT EXISTS auditar_sst.cipa_member_invites_v1(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 mandate_id uuid NOT NULL,
 email text NOT NULL,
 worker_id text NOT NULL,
 cipa_role text NOT NULL,
 representation text NOT NULL,
 job_title text NOT NULL DEFAULT '',
 status text NOT NULL DEFAULT 'pending',
 requested_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 identity_id uuid REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL DEFAULT now()+interval '14 days',
 accepted_at timestamptz,
 CONSTRAINT cipa_member_invites_v1_email CHECK (email=lower(btrim(email)) AND length(email) BETWEEN 6 AND 254),
 CONSTRAINT cipa_member_invites_v1_worker CHECK (worker_id=btrim(worker_id) AND length(worker_id) BETWEEN 1 AND 200),
 CONSTRAINT cipa_member_invites_v1_role CHECK (cipa_role IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado')),
 CONSTRAINT cipa_member_invites_v1_rep CHECK (representation IN ('Empregador','Empregados','Designado') AND (cipa_role='Membro designado')=(representation='Designado')),
 CONSTRAINT cipa_member_invites_v1_job CHECK (job_title=btrim(job_title) AND length(job_title)<=160),
 CONSTRAINT cipa_member_invites_v1_status CHECK (status IN ('pending','accepted','cancelled')),
 CONSTRAINT cipa_member_invites_v1_accepted CHECK ((status='accepted')=(identity_id IS NOT NULL AND accepted_at IS NOT NULL)),
 FOREIGN KEY (company_id,mandate_id) REFERENCES auditar_sst.cipa_mandates_v1(company_id,id)
);
CREATE UNIQUE INDEX IF NOT EXISTS cipa_member_invite_pending_email_v1 ON auditar_sst.cipa_member_invites_v1(email) WHERE status='pending';
CREATE UNIQUE INDEX IF NOT EXISTS cipa_member_invite_pending_worker_v1 ON auditar_sst.cipa_member_invites_v1(company_id,mandate_id,worker_id) WHERE status='pending';
ALTER TABLE auditar_sst.cipa_member_invites_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.cipa_member_invites_v1 FROM PUBLIC,auditar_sst_api;

-- Modes: save, cancel, list (staff of the company); pending (server lookup by
-- e-mail, no actor, no company); accept (the provider subject, no company).
CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_invite_v1(p_mode text,p_company uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE
 uuid_re constant text:='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
 a uuid; s text; e text; w text; role_name text; rep text; job text; m uuid; ident uuid; provider uuid;
 r auditar_sst.cipa_member_invites_v1%ROWTYPE; md auditar_sst.cipa_mandates_v1%ROWTYPE;
 display text; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 IF p_mode IS NULL OR p_mode NOT IN ('save','cancel','list','pending','accept') THEN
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
  SELECT * INTO r FROM auditar_sst.cipa_member_invites_v1 WHERE email=e AND status='pending' AND expires_at>now() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=r.company_id AND active FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
  SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 x WHERE x.company_id=r.company_id AND x.id=r.mandate_id AND x.status='active' AND today BETWEEN x.starts_on AND x.ends_on FOR SHARE;
  IF NOT FOUND OR length(md.title)>200 THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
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
   VALUES(r.id,r.company_id,ident,r.mandate_id,md.title,r.cipa_role,md.starts_on,md.ends_on,true);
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
  RETURN jsonb_build_object('ok',true,'companyId',p_company,'mandateId',m,'invites',coalesce((SELECT jsonb_agg(jsonb_build_object(
    'id',x.id,'email',x.email,'workerId',x.worker_id,
    'workerName',(SELECT btrim(d.payload->>'name') FROM auditar_sst.device_records d WHERE d.company_id=x.company_id AND d.table_name='workers' AND d.record_id=x.worker_id AND NOT d.deleted),
    'role',x.cipa_role,'representation',x.representation,'jobTitle',x.job_title,'status',x.status,
    'expiresAt',x.expires_at,'expired',x.status='pending' AND x.expires_at<=now(),'acceptedAt',x.accepted_at) ORDER BY x.created_at DESC,x.id)
   FROM auditar_sst.cipa_member_invites_v1 x WHERE x.company_id=p_company AND x.mandate_id=m AND x.status IN ('pending','accepted')),'[]'::jsonb));
 END IF;

 IF p_mode='cancel' THEN
  IF p_payload-'id'<>'{}'::jsonb OR coalesce(p_payload->>'id','') !~ uuid_re THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
  SELECT * INTO r FROM auditar_sst.cipa_member_invites_v1 WHERE id=(p_payload->>'id')::uuid AND company_id=p_company FOR UPDATE;
  IF NOT FOUND OR r.status<>'pending' THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  UPDATE auditar_sst.cipa_member_invites_v1 SET status='cancelled',updated_at=now() WHERE id=r.id;
  RETURN jsonb_build_object('ok',true,'id',r.id,'status','cancelled');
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
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 x WHERE x.company_id=p_company AND x.id=m AND x.status='active' AND today BETWEEN x.starts_on AND x.ends_on;
 IF NOT FOUND THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records d WHERE d.company_id=p_company AND d.table_name='workers' AND d.record_id=w AND NOT d.deleted
     AND length(btrim(coalesce(d.payload->>'name','')))>0) THEN
  RAISE EXCEPTION 'worker unavailable' USING ERRCODE='42501';
 END IF;
 -- One pending invitation per e-mail and per worker; never a person who already has an account here.
 IF EXISTS(SELECT 1 FROM auditar_sst.cipa_member_invites_v1 x WHERE x.status='pending' AND (x.email=e OR x.company_id=p_company AND x.mandate_id=m AND x.worker_id=w))
    OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_profiles_v1 p WHERE p.company_id=p_company AND p.mandate_id=m AND p.worker_id=w)
    OR EXISTS(SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text WHERE lower(u.email)=e)
    OR (to_regclass('auditar_sst.original_client_invites_v1') IS NOT NULL
        AND EXISTS(SELECT 1 FROM auditar_sst.original_client_invites_v1 x WHERE x.email=e AND x.status='pending')) THEN
  RAISE EXCEPTION 'invitation conflict' USING ERRCODE='23505';
 END IF;
 INSERT INTO auditar_sst.cipa_member_invites_v1(company_id,mandate_id,email,worker_id,cipa_role,representation,job_title,requested_by)
  VALUES(p_company,m,e,w,role_name,rep,job,a) RETURNING * INTO r;
 RETURN jsonb_build_object('ok',true,'id',r.id,'status','pending','expiresAt',r.expires_at);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_invite_v1(text,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.cipa_member_invite_v1(text,uuid,jsonb) TO auditar_sst_api;
