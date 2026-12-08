-- Preserve the original local user identifier in the authenticated profile.
-- Additive: no account, local database, company or membership is changed.
CREATE OR REPLACE FUNCTION auditar_sst.device_session()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); profile record; companies jsonb;
BEGIN
SELECT i.auth_subject,i.display_name,l.legacy_user_id,l.legacy_role,l.all_companies
INTO profile FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico');
IF NOT FOUND THEN RAISE EXCEPTION 'device access denied' USING ERRCODE='42501'; END IF;
SELECT coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'legacyId',c.legacy_id,'role',m.role) ORDER BY c.name,c.id),'[]'::jsonb)
INTO companies FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
WHERE m.identity_id=a AND m.active AND m.role IN ('technician','auditar_admin');
RETURN jsonb_build_object('ok',true,'account',profile.auth_subject,'legacyUserId',profile.legacy_user_id,'name',profile.display_name,'role',profile.legacy_role,'companies',companies,'requiresCompanyAssignment',jsonb_array_length(companies)=0,'globalLegacyAccess',profile.all_companies);
END $function$
;
REVOKE ALL ON FUNCTION auditar_sst.device_session() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.device_session() TO auditar_sst_api;
