-- Test bed for the Minha CIPA review fixes (local PostgreSQL 16, disposable DB only).
-- Same state as the QA branch on 29/12: CIPA invite lifecycle (dfc5adbc), client
-- invite conflicts (b769c9be), the real mandate function (027) and the exact QA
-- member scope (c82b6fb7).
\set ON_ERROR_STOP on
\ir ../client_invite_conflicts_v1/stub.sql
\ir ../../central_neon/migrations/20261229-cipa-member-access-lifecycle.sql
\ir ../../central_neon/migrations/20261229-client-invite-conflicts.sql
CREATE TABLE IF NOT EXISTS auditar_sst.cipa_ballot_elections(id uuid PRIMARY KEY, company_id uuid NOT NULL);
\ir ../../central_neon/migrations/027-cipa-mandates.sql
-- QA has one link per person and mandate.
ALTER TABLE auditar_sst.cipa_member_links ADD CONSTRAINT cipa_member_links_one_per_mandate UNIQUE(company_id,mandate_id,identity_id);
CREATE OR REPLACE FUNCTION auditar_sst.cipa_member_scope() RETURNS auditar_sst.cipa_member_links
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
 AS $$
DECLARE a uuid:=auditar_sst.actor_id(); m auditar_sst.cipa_member_links%ROWTYPE; n int; d date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN SELECT count(*) INTO n FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on;
IF n<>1 THEN RAISE EXCEPTION 'member scope unavailable' USING ERRCODE='42501'; END IF;
SELECT l.* INTO m FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on; RETURN m; END $$;
REVOKE ALL ON FUNCTION auditar_sst.cipa_member_scope() FROM PUBLIC;
DO $$BEGIN IF (SELECT md5(prosrc) FROM pg_proc WHERE oid='auditar_sst.cipa_member_scope()'::regprocedure)<>'c82b6fb7c0e4b40cabe1f44c778555d2'
 OR (SELECT md5(prosrc) FROM pg_proc WHERE oid='auditar_sst.cipa_member_invite_v1(text,uuid,jsonb)'::regprocedure)<>'dfc5adbcced6f9ec555a024acfe0d055'
 OR (SELECT md5(prosrc) FROM pg_proc WHERE oid='auditar_sst.original_client_invite_v1(text,uuid,jsonb)'::regprocedure)<>'b769c9bedc3b59e3cc1a51a945f2665b'
 THEN RAISE EXCEPTION 'test bed differs from QA'; END IF; END$$;
