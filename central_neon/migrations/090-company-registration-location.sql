-- Preserve city and UF from the original company registration. New fields
-- are nullable; no historical records are enrolled, activated or overwritten.
ALTER TABLE auditar_sst.companies ADD COLUMN city text, ADD COLUMN uf text;
ALTER TABLE auditar_sst.companies ADD CONSTRAINT company_city_v1_check CHECK (city IS NULL OR (city=btrim(city) AND length(city) BETWEEN 1 AND 120 AND city !~ '[[:cntrl:]]')),
 ADD CONSTRAINT company_uf_v1_check CHECK (uf IS NULL OR uf IN ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO'));
CREATE FUNCTION auditar_sst.original_company_create_v2(p_legacy_id text,p_name text,p_cnpj text,p_city text,p_uf text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $function$
DECLARE result jsonb; target uuid; c auditar_sst.companies%ROWTYPE;
BEGIN
 PERFORM auditar_sst.require_global_admin();
 IF (p_city IS NOT NULL AND (p_city<>btrim(p_city) OR length(p_city) NOT BETWEEN 1 AND 120 OR p_city ~ '[[:cntrl:]]')) OR (p_uf IS NOT NULL AND p_uf NOT IN ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO')) THEN
  RAISE EXCEPTION 'invalid location' USING ERRCODE='22023';
 END IF;
 -- Existing v1 owns identity creation, conflict checking and authorization.
 result:=auditar_sst.original_company_create_v1(p_legacy_id,p_name,p_cnpj);
 target:=(result->'company'->>'id')::uuid;
 SELECT * INTO STRICT c FROM auditar_sst.companies WHERE id=target FOR UPDATE;
 IF result->>'created'='true' THEN
  UPDATE auditar_sst.companies SET city=p_city,uf=p_uf WHERE id=target RETURNING * INTO c;
 ELSIF c.city IS DISTINCT FROM p_city OR c.uf IS DISTINCT FROM p_uf THEN
  RAISE EXCEPTION 'company location conflict' USING ERRCODE='23505';
 END IF;
 RETURN jsonb_set(result,'{company}',(result->'company')||jsonb_build_object('city',c.city,'uf',c.uf));
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.original_company_create_v2(text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_company_create_v2(text,text,text,text,text) TO auditar_sst_api;
-- Restore registered company CNPJ on new authorized devices. No historical import or data mutation.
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
SELECT coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'legacyId',c.legacy_id,'role',m.role,'cnpj',c.cnpj,'city',c.city,'uf',c.uf) ORDER BY c.name,c.id),'[]'::jsonb)
INTO companies FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
WHERE m.identity_id=a AND m.active AND m.role IN ('technician','auditar_admin');
RETURN jsonb_build_object('ok',true,'account',profile.auth_subject,'legacyUserId',profile.legacy_user_id,'name',profile.display_name,'role',profile.legacy_role,'companies',companies,'requiresCompanyAssignment',jsonb_array_length(companies)=0,'globalLegacyAccess',profile.all_companies);
END $function$
;
REVOKE ALL ON FUNCTION auditar_sst.device_session() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.device_session() TO auditar_sst_api;
