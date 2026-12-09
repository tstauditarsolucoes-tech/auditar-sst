-- Only the original native device profile is affected. No provider credentials
-- are returned, created, reset or edited. Panel and CIPA session functions stay unchanged.
CREATE OR REPLACE FUNCTION auditar_sst.device_session()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.actor_id(); profile record; companies jsonb;
BEGIN
 SELECT i.auth_subject,i.display_name,l.legacy_user_id,l.legacy_role,l.all_companies INTO profile
 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject
 WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico')
 AND u."emailVerified" AND NOT coalesce(u.banned,false)
 AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0);
 IF NOT FOUND THEN RAISE EXCEPTION 'device access denied' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'legacyId',c.legacy_id,'role',m.role,'cnpj',c.cnpj,'city',c.city,'uf',c.uf) ORDER BY c.name,c.id),'[]'::jsonb)
 INTO companies FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
 WHERE m.identity_id=a AND m.active AND m.role IN ('technician','auditar_admin');
 RETURN jsonb_build_object('ok',true,'account',profile.auth_subject,'legacyUserId',profile.legacy_user_id,'name',profile.display_name,'role',profile.legacy_role,'companies',companies,'requiresCompanyAssignment',jsonb_array_length(companies)=0,'globalLegacyAccess',profile.all_companies);
END $f$;
REVOKE ALL ON FUNCTION auditar_sst.device_session() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.device_session() TO auditar_sst_api;
