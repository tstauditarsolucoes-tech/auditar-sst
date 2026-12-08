-- Authenticated native-device transition: approved identities only. No account creation or membership changes.
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.native_device_login_eligible_v1(p_email text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
 SELECT coalesce(length(p_email) BETWEEN 3 AND 254 AND EXISTS(
 SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text AND i.active
 JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role IN ('admin','tecnico')
 WHERE lower(u.email)=lower(p_email) AND u."emailVerified" AND NOT coalesce(u.banned,false)
 AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
 WHERE m.identity_id=i.id AND m.active AND m.role IN ('technician','auditar_admin'))
 ),false)
$function$;
-- statement
REVOKE ALL ON FUNCTION auditar_sst.native_device_login_eligible_v1(text) FROM PUBLIC;
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.native_device_login_eligible_v1(text) TO auditar_sst_api;
