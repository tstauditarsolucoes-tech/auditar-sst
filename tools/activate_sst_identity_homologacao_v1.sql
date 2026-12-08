-- Manual operator procedure: NOT executed by app, CI or migrations.
-- psql variables identity_id, expected_role, expected_db_host must be supplied.
-- Execute only after the actual owner has set their password and verified email
-- via the provider, reviewed legacy permissions, and confirmed their scope.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '15s';
-- The provider endpoint must be checked externally against the known homologation
-- connection before execution. This script cannot authenticate the host itself.
WITH eligible AS (
 SELECT i.id
 FROM auditar_sst.identities i
 JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject
 WHERE i.id=:'identity_id'::uuid
  AND :'expected_db_host'='ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech'
  AND current_database()='neondb'
  AND l.legacy_role=:'expected_role'
  AND l.legacy_role IN ('admin','tecnico','cliente')
  AND l.legacy_active AND NOT i.active
  AND u."emailVerified" AND NOT coalesce(u.banned,false)
  AND EXISTS(SELECT 1 FROM neon_auth.account a WHERE a."userId"=u.id AND a."providerId"='credential' AND a.password IS NOT NULL AND length(a.password)>0)
  AND jsonb_typeof(l.company_ids)='array'
  AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(l.company_ids)='array' THEN l.company_ids ELSE '[]'::jsonb END) x(legacy_id) WHERE (SELECT count(*) FROM auditar_sst.companies c WHERE c.legacy_id=x.legacy_id AND c.active)<>1)
  AND NOT EXISTS(
    SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id
    WHERE m.identity_id=i.id AND m.active AND
    (NOT c.active OR NOT coalesce(l.all_companies OR l.company_ids ? c.legacy_id,false)
      OR NOT (CASE l.legacy_role WHEN 'cliente' THEN m.role IN ('client','company_admin') WHEN 'tecnico' THEN m.role='technician' ELSE m.role IN ('technician','auditar_admin') END))
  )
  AND (EXISTS(
    SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id
    WHERE m.identity_id=i.id AND m.active AND c.active
  ) OR (l.legacy_role='admin' AND l.all_companies))
 FOR UPDATE OF i,l
), activated AS (
 UPDATE auditar_sst.identities i SET active=true FROM eligible e
 WHERE i.id=e.id AND NOT i.active RETURNING i.id
)
SELECT count(*) AS activated_count FROM activated;
-- Exactly one affected row is required. By design this file rolls back.
-- Review the count and the operator's separate audit record before authorizing
-- a committed activation. Never replace rollback in unattended execution.
ROLLBACK;
