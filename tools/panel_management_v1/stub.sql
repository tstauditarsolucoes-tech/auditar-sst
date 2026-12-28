-- Test-only stand-ins for the management records and treatment inbox checks.
\ir ../client_invite_v1/stub.sql
CREATE TABLE auditar_sst.inspections(company_id uuid NOT NULL, id uuid NOT NULL, title text NOT NULL DEFAULT 'Vistoria', status text NOT NULL, PRIMARY KEY(company_id,id));
CREATE TABLE auditar_sst.findings(company_id uuid NOT NULL, id uuid NOT NULL, inspection_id uuid NOT NULL, title text NOT NULL, status text NOT NULL DEFAULT 'open', updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(company_id,id));
CREATE TABLE auditar_sst.treatment_events(company_id uuid, topic_id text, request_id text, actor_id uuid, actor_role text, author text, event jsonb, created_at timestamptz);

CREATE FUNCTION auditar_sst.company_role(p_company uuid) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $$ SELECT m.role FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id WHERE m.company_id=p_company AND m.identity_id=auditar_sst.actor_id() AND m.active AND c.active $$;
CREATE FUNCTION auditar_sst.staff_access(a uuid, c uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $$ SELECT EXISTS(SELECT 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id JOIN auditar_sst.companies co ON co.id=c AND co.active WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico') AND (l.all_companies OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=a AND m.company_id=c AND m.active))) $$;
CREATE FUNCTION auditar_sst.treatment_role(c uuid, t text) RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE l auditar_sst.legacy_user_access%ROWTYPE;
BEGIN
SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND legacy_active;
IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND active) OR NOT (l.all_companies AND l.legacy_role IN ('admin','tecnico') OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=c AND identity_id=l.identity_id AND active)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF l.legacy_role='cliente' AND (l.permissions->'tratativas' IS DISTINCT FROM 'true'::jsonb OR (t<>'GERAL' AND l.permissions->'naoConformidades' IS DISTINCT FROM 'true'::jsonb)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF t IS NULL OR (t<>'GERAL' AND NOT EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND f.id::text=t AND f.status<>'archived' AND i.status='published')) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
RETURN l.legacy_role; END $function$;

-- Clients: one with treatments and findings, one with neither, one in company B only.
INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES
 ('00000000-0000-4000-8000-0000000000c1','cccccccc-0000-4000-8000-0000000000c1','Cliente A'),
 ('00000000-0000-4000-8000-0000000000c2','cccccccc-0000-4000-8000-0000000000c2','Cliente A Restrito'),
 ('00000000-0000-4000-8000-0000000000c3','cccccccc-0000-4000-8000-0000000000c3','Cliente B');
INSERT INTO auditar_sst.legacy_user_access VALUES
 ('00000000-0000-4000-8000-0000000000c1','c1','cliente',true,false,'["qa-a"]','{"tratativas":true,"naoConformidades":true}'),
 ('00000000-0000-4000-8000-0000000000c2','c2','cliente',true,false,'["qa-a"]','{"tratativas":true,"naoConformidades":false}'),
 ('00000000-0000-4000-8000-0000000000c3','c3','cliente',true,false,'["qa-b"]','{"tratativas":true,"naoConformidades":true}');
INSERT INTO auditar_sst.memberships VALUES
 ('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000c1','client',true),
 ('11111111-1111-4111-8111-111111111111','00000000-0000-4000-8000-0000000000c2','client',true),
 ('22222222-2222-4222-8222-222222222222','00000000-0000-4000-8000-0000000000c3','client',true);
INSERT INTO auditar_sst.inspections(company_id,id,status) VALUES('11111111-1111-4111-8111-111111111111','99999999-0000-4000-8000-000000000001','published');
INSERT INTO auditar_sst.findings(company_id,id,inspection_id,title) VALUES
 ('11111111-1111-4111-8111-111111111111','f0000000-0000-4000-8000-000000000001','99999999-0000-4000-8000-000000000001','Extintor vencido'),
 ('11111111-1111-4111-8111-111111111111','f0000000-0000-4000-8000-000000000002','99999999-0000-4000-8000-000000000001','Escada sem corrimão'),
 ('11111111-1111-4111-8111-111111111111','f0000000-0000-4000-8000-000000000003','99999999-0000-4000-8000-000000000001','Quadro elétrico aberto');
-- GERAL: client spoke last. Finding 1: Auditar answered with a past deadline.
-- Finding 2: closed with confirmed effectiveness. Finding 3: no events.
INSERT INTO auditar_sst.treatment_events VALUES
 ('11111111-1111-4111-8111-111111111111','GERAL','r1','00000000-0000-4000-8000-0000000000c1','cliente','Cliente A','{"type":"mensagem","message":"Olá","dueDate":""}',now()-interval '2 hours'),
 ('11111111-1111-4111-8111-111111111111','f0000000-0000-4000-8000-000000000001','r2','00000000-0000-4000-8000-0000000000c1','cliente','Cliente A',jsonb_build_object('type','proposta_prazo','message','Corrijo até lá','dueDate',to_char(current_date-27,'YYYY-MM-DD')),now()-interval '3 days'),
 ('11111111-1111-4111-8111-111111111111','f0000000-0000-4000-8000-000000000001','r3','00000000-0000-4000-8000-0000000000aa','admin','ADM',jsonb_build_object('type','resposta_tecnica','message','Prazo aceito','dueDate',to_char(current_date-18,'YYYY-MM-DD')),now()-interval '2 days'),
 ('11111111-1111-4111-8111-111111111111','f0000000-0000-4000-8000-000000000002','r4','00000000-0000-4000-8000-0000000000aa','admin','ADM','{"type":"eficacia_confirmada","message":"Corrimão instalado e conferido em vistoria no local.","dueDate":""}',now()-interval '1 day');
