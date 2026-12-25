-- Minimal stand-ins for the central functions used by the migration (test only).
CREATE ROLE auditar_sst_api;
CREATE SCHEMA auditar_sst;
CREATE TABLE auditar_sst.companies(id uuid PRIMARY KEY, active boolean NOT NULL DEFAULT true);
CREATE TABLE auditar_sst.identities(id uuid PRIMARY KEY);
CREATE FUNCTION auditar_sst.actor_id() RETURNS uuid LANGUAGE sql STABLE AS $$SELECT nullif(current_setting('test.actor',true),'')::uuid$$;
CREATE FUNCTION auditar_sst.require_global_admin() RETURNS uuid LANGUAGE plpgsql STABLE AS $$BEGIN IF current_setting('test.global',true)='1' THEN RETURN auditar_sst.actor_id(); END IF; RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END$$;
CREATE FUNCTION auditar_sst.staff_access(a uuid,c uuid) RETURNS boolean LANGUAGE sql STABLE AS $$SELECT current_setting('test.staff',true)='1'$$;
CREATE FUNCTION auditar_sst.company_role(c uuid) RETURNS text LANGUAGE sql STABLE AS $$SELECT CASE WHEN c::text=current_setting('test.client_of',true) THEN 'client' END$$;
INSERT INTO auditar_sst.identities VALUES('00000000-0000-4000-8000-0000000000aa');
INSERT INTO auditar_sst.companies VALUES('11111111-1111-4111-8111-111111111111',true),('22222222-2222-4222-8222-222222222222',true),('33333333-3333-4333-8333-333333333333',false);
