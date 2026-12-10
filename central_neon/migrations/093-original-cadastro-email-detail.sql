-- Original SST: verified email enrollment and scoped technician detail.
-- Does not send email, create provider accounts, or change their credentials.
CREATE FUNCTION auditar_sst.original_technician_prepare_email_v1(p_email text,p_name text,p_companies uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); s uuid; n integer;
BEGIN
 IF p_email IS NULL OR p_email<>lower(btrim(p_email)) OR length(p_email)>254 OR p_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN
  RAISE EXCEPTION 'invalid email' USING ERRCODE='22023';
 END IF;
 SELECT count(*) INTO n FROM neon_auth."user" u WHERE lower(u.email)=p_email;
 IF n<>1 THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 SELECT u.id INTO s FROM neon_auth."user" u WHERE lower(u.email)=p_email AND u."emailVerified" AND NOT coalesce(u.banned,false);
 IF s IS NULL THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 RETURN auditar_sst.original_technician_prepare_v1(s,'neon-'||replace(s::text,'-',''),p_name,p_companies);
END $f$;

CREATE FUNCTION auditar_sst.original_technician_detail_v1(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $f$
DECLARE a uuid:=auditar_sst.require_global_admin(); r jsonb;
BEGIN
 SELECT jsonb_build_object('ok',true,'id',i.id,'name',i.display_name,'role','tecnico',
 'active',i.active AND l.legacy_active,'editable',true,
 'companyIds',coalesce((SELECT jsonb_agg(c.id ORDER BY c.id) FROM auditar_sst.companies c WHERE l.company_ids ? c.legacy_id),'[]'::jsonb))
 INTO r FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN auditar_sst.original_technician_enrollment_v1 e ON e.identity_id=i.id
 WHERE i.id=p_id AND i.id<>a AND l.legacy_role='tecnico' AND NOT l.all_companies AND l.permissions='{}'::jsonb
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links ml WHERE ml.identity_id=i.id)
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=i.id AND m.role<>'technician');
 RETURN coalesce(r,jsonb_build_object('ok',true,'id',p_id,'editable',false));
END $f$;
REVOKE ALL ON FUNCTION auditar_sst.original_technician_prepare_email_v1(text,text,uuid[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION auditar_sst.original_technician_detail_v1(uuid) FROM PUBLIC;
-- No API grant in shared migration; enable only in an isolated reviewed environment.
