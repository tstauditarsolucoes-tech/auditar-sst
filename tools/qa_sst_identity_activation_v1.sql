-- Read-only operator report. Never emits email, auth subject, password/hash or tokens.
WITH readiness AS (
 SELECT l.legacy_role,l.legacy_active,i.active AS identity_active,l.all_companies,
  u.id IS NOT NULL AS provider_match,
  coalesce(u."emailVerified" AND NOT coalesce(u.banned,false),false) AS verified,
  EXISTS(SELECT 1 FROM neon_auth.account a WHERE a."userId"=u.id AND a."providerId"='credential' AND a.password IS NOT NULL AND length(a.password)>0) AS has_credential,
  EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id WHERE m.identity_id=i.id AND m.active AND c.active AND CASE l.legacy_role WHEN 'cliente' THEN m.role IN ('client','company_admin') ELSE m.role IN ('technician','auditar_admin') END AND (l.all_companies OR l.company_ids ? c.legacy_id)) AS usable_membership,
  jsonb_typeof(l.company_ids)='array' AS scope_valid,
  NOT EXISTS(SELECT 1 FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(l.company_ids)='array' THEN l.company_ids ELSE '[]'::jsonb END) x(legacy_id) WHERE (SELECT count(*) FROM auditar_sst.companies c WHERE c.legacy_id=x.legacy_id AND c.active)<>1) AS scope_resolves
 FROM auditar_sst.legacy_user_access l JOIN auditar_sst.identities i ON i.id=l.identity_id
 LEFT JOIN neon_auth."user" u ON u.id::text=i.auth_subject
)
SELECT legacy_role,count(*) AS total,
 count(*) FILTER(WHERE provider_match) AS provider_matched,
 count(*) FILTER(WHERE verified) AS verified,
 count(*) FILTER(WHERE has_credential) AS password_configured,
 count(*) FILTER(WHERE identity_active AND legacy_active) AS currently_active,
 count(*) FILTER(WHERE usable_membership) AS usable_membership,
 count(*) FILTER(WHERE scope_valid AND scope_resolves) AS scope_resolves,
 count(*) FILTER(WHERE legacy_active AND provider_match AND verified AND has_credential AND scope_valid AND scope_resolves AND (usable_membership OR (legacy_role='admin' AND all_companies))) AS activation_prerequisites_met
FROM readiness GROUP BY legacy_role ORDER BY legacy_role;
