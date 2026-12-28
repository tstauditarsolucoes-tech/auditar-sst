-- Test-only stand-ins: same columns and constraints as the QA schema for the
-- tables the invitation touches, and the real authority functions.
DO $$BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='auditar_sst_api') THEN CREATE ROLE auditar_sst_api; END IF; END$$;
CREATE SCHEMA auditar_sst;
CREATE SCHEMA neon_auth;
CREATE TABLE auditar_sst.companies(id uuid PRIMARY KEY, name text NOT NULL DEFAULT 'Empresa', legacy_id text, active boolean NOT NULL DEFAULT true);
CREATE TABLE auditar_sst.identities(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), auth_subject text NOT NULL UNIQUE, display_name text NOT NULL, active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE auditar_sst.legacy_user_access(identity_id uuid PRIMARY KEY REFERENCES auditar_sst.identities(id), legacy_user_id text NOT NULL UNIQUE,
 legacy_role text NOT NULL CHECK (legacy_role IN ('admin','tecnico','cliente')), legacy_active boolean NOT NULL, all_companies boolean NOT NULL,
 company_ids jsonb NOT NULL CHECK (jsonb_typeof(company_ids)='array'), permissions jsonb NOT NULL CHECK (jsonb_typeof(permissions)='object'), migrated_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE auditar_sst.memberships(company_id uuid NOT NULL REFERENCES auditar_sst.companies(id), identity_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 role text NOT NULL CHECK (role IN ('client','technician','company_admin','auditar_admin')), active boolean NOT NULL DEFAULT true, PRIMARY KEY(company_id,identity_id));
CREATE TABLE auditar_sst.cipa_member_links(identity_id uuid);
CREATE TABLE neon_auth."user"(id uuid PRIMARY KEY, name text, email text, "emailVerified" boolean, "createdAt" timestamptz DEFAULT now(), banned boolean);
CREATE TABLE neon_auth.account(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), "accountId" text, "providerId" text, "userId" uuid, password text, "createdAt" timestamptz DEFAULT now(), "updatedAt" timestamptz DEFAULT now());
CREATE TABLE neon_auth.session(id uuid PRIMARY KEY DEFAULT gen_random_uuid(), "expiresAt" timestamptz, token text, "createdAt" timestamptz DEFAULT now(), "userId" uuid);

CREATE FUNCTION auditar_sst.actor_id() RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $$ SELECT id FROM auditar_sst.identities WHERE auth_subject=nullif(current_setting('auditar.subject',true),'') AND active $$;
CREATE FUNCTION auditar_sst.require_global_admin() RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $$ DECLARE a uuid:=auditar_sst.actor_id(); BEGIN IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='admin' AND all_companies) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF; RETURN a; END $$;
CREATE FUNCTION auditar_sst.original_registration_lock_scope_v1(p_actor uuid, p_companies uuid[], p_require_active boolean) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $function$
DECLARE n integer;
BEGIN
 IF p_actor IS NULL OR p_require_active IS NULL OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN
  RAISE EXCEPTION 'invalid registration scope' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 PERFORM 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 WHERE i.id=p_actor AND i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies FOR SHARE OF i,l;
 IF NOT FOUND THEN RAISE EXCEPTION 'registration administrator unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id
 WHERE m.identity_id=p_actor AND m.company_id=ANY(p_companies) AND m.active AND m.role='auditar_admin' AND (c.active OR NOT p_require_active)
 ORDER BY m.company_id FOR SHARE OF m,c;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>cardinality(p_companies) THEN RAISE EXCEPTION 'company scope unavailable' USING ERRCODE='42501'; END IF;
END $function$;

-- Companies: A and B in the admin's scope, C inactive, D outside the scope.
INSERT INTO auditar_sst.companies(id,legacy_id,active) VALUES
 ('11111111-1111-4111-8111-111111111111','qa-a',true),('22222222-2222-4222-8222-222222222222','qa-b',true),
 ('33333333-3333-4333-8333-333333333333','qa-c',false),('44444444-4444-4444-8444-444444444444','qa-d',true);
INSERT INTO auditar_sst.identities(id,auth_subject,display_name) VALUES('00000000-0000-4000-8000-0000000000aa','aaaaaaaa-0000-4000-8000-000000000001','ADM');
INSERT INTO auditar_sst.legacy_user_access VALUES('00000000-0000-4000-8000-0000000000aa','adm','admin',true,true,'[]','{}');
INSERT INTO auditar_sst.memberships SELECT id,'00000000-0000-4000-8000-0000000000aa','auditar_admin',true FROM auditar_sst.companies WHERE legacy_id IN ('qa-a','qa-b','qa-c');
