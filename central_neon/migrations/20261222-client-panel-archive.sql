-- Restore the original portal-only archive workflow without deleting company data.
CREATE OR REPLACE FUNCTION auditar_sst.client_panel_catalog_v1(c uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE actor uuid:=auditar_sst.actor_id(); access_row auditar_sst.legacy_user_access%ROWTYPE; perms jsonb; companies jsonb; item jsonb; total int;
BEGIN
 SELECT * INTO access_row FROM auditar_sst.legacy_user_access WHERE identity_id=actor AND legacy_active AND legacy_role='cliente';
 IF NOT FOUND THEN RAISE EXCEPTION 'client access required' USING ERRCODE='42501'; END IF;
 SELECT jsonb_object_agg(k,coalesce(access_row.permissions->k='true'::jsonb,false)) INTO perms
 FROM unnest(ARRAY['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas']) k;
 IF c IS NULL THEN
  SELECT count(*)::int INTO total FROM auditar_sst.memberships m JOIN auditar_sst.companies co ON co.id=m.company_id
   WHERE m.identity_id=actor AND m.active AND co.active AND m.role IN ('client','company_admin') AND NOT EXISTS (SELECT 1 FROM auditar_sst.original_panel_archive_v1 ar WHERE ar.company_id=co.id AND ar.archived);
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.id),'[]'::jsonb) INTO companies FROM (
   SELECT co.id,co.name,coalesce(co.cnpj,'') AS cnpj,perms AS permissions
   FROM auditar_sst.memberships m JOIN auditar_sst.companies co ON co.id=m.company_id
   WHERE m.identity_id=actor AND m.active AND co.active AND m.role IN ('client','company_admin') AND NOT EXISTS (SELECT 1 FROM auditar_sst.original_panel_archive_v1 ar WHERE ar.company_id=co.id AND ar.archived)
   ORDER BY co.name,co.id LIMIT 200)x;
  RETURN jsonb_build_object('ok',true,'protocol','client-panel-v1','companies',companies,'total',total,'truncated',total>200,'profile',jsonb_build_object('name',(SELECT display_name FROM auditar_sst.identities WHERE id=actor),'role','cliente'));
 END IF;
 SELECT jsonb_build_object('id',co.id,'name',co.name,'cnpj',coalesce(co.cnpj,''),'permissions',perms) INTO item
 FROM auditar_sst.companies co JOIN auditar_sst.memberships m ON m.company_id=co.id
 WHERE co.id=c AND co.active AND m.identity_id=actor AND m.active AND m.role IN ('client','company_admin') AND NOT EXISTS (SELECT 1 FROM auditar_sst.original_panel_archive_v1 ar WHERE ar.company_id=co.id AND ar.archived);
 IF item IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF perms->'indicadores'='true'::jsonb THEN
  item:=item||jsonb_build_object('summary',jsonb_build_object(
   'inspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c AND i.status='published'),
   'open',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='open'),
   'awaitingValidation',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='awaiting_validation'),
   'resolved',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='resolved'),
   'overdue',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='open' AND f.due_at<now())
  ));
 END IF;
 IF perms->'naoConformidades'='true'::jsonb THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.updated_at DESC,x.id),'[]'::jsonb) INTO companies FROM (
   SELECT f.id,f.inspection_id,f.title,f.description,f.recommendation,f.priority,f.status,f.due_at,f.updated_at,i.site
   FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
   WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' ORDER BY f.updated_at DESC,f.id LIMIT 201)x;
  item:=item||jsonb_build_object('findings',CASE WHEN jsonb_array_length(companies)>200 THEN companies-200 ELSE companies END,'findingsTruncated',jsonb_array_length(companies)>200);
 END IF;
 IF perms->'relatorios'='true'::jsonb THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.inspected_at DESC,x.id),'[]'::jsonb) INTO companies FROM (
   SELECT i.id,i.title,i.site,i.inspected_at,i.updated_at FROM auditar_sst.inspections i WHERE i.company_id=c AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 201)x;
  item:=item||jsonb_build_object('inspections',CASE WHEN jsonb_array_length(companies)>200 THEN companies-200 ELSE companies END,'inspectionsTruncated',jsonb_array_length(companies)>200);
 END IF;
 RETURN jsonb_build_object('ok',true,'protocol','client-panel-v1','company',item,'source','published_only');
END $function$
;

CREATE OR REPLACE FUNCTION auditar_sst.client_panel_visible_v1(c uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id();
BEGIN
 IF c IS NULL OR NOT EXISTS (SELECT 1 FROM auditar_sst.legacy_user_access l JOIN auditar_sst.identities i ON i.id=l.identity_id
   WHERE l.identity_id=a AND i.active AND l.legacy_active AND l.legacy_role='cliente')
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- Lock the company in the same transaction as the portal operation, in
 -- the same order as archive_change. Existing app synchronization is untouched.
 PERFORM 1 FROM auditar_sst.companies co JOIN auditar_sst.memberships m ON m.company_id=co.id
 WHERE co.id=c AND co.active AND m.active AND m.identity_id=a AND m.role IN ('client','company_admin') FOR SHARE OF co;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 ar WHERE ar.company_id=c AND ar.archived)
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN true;
END $function$;

REVOKE ALL ON FUNCTION auditar_sst.client_panel_visible_v1(uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.client_panel_visible_v1(uuid) TO auditar_sst_api;

GRANT EXECUTE ON FUNCTION auditar_sst.original_panel_archive_change_v1(uuid,boolean,text) TO auditar_sst_api;
