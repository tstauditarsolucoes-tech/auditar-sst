-- Staff-only dashboard. Aggregate app data separately from the published portal.
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_company_management_v1(c uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); result jsonb; app jsonb; sync jsonb; recent jsonb; technicians jsonb; pub jsonb;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 WITH types(k) AS (VALUES ('inspections'),('non_conformities'),('action_plans'),('training_controls'),('training_requirements'),('workers'),('sst_records'),('pgr_documents'),('worksites'),('company_units'),('sectors'),('evidence_photos'),('completion_photos'),('media_assets'),('checklist_templates'),('checklist_items'),('answers')),
 counts AS (SELECT d.table_name,count(*) FILTER(WHERE NOT d.deleted) n,count(*) total,max(d.updated_at) updated FROM auditar_sst.device_records d WHERE d.company_id=c GROUP BY d.table_name)
 SELECT jsonb_object_agg(k,jsonb_build_object('count',CASE WHEN total IS NOT NULL THEN n ELSE NULL END,'received',total IS NOT NULL,'lastSync',updated)) INTO app FROM types LEFT JOIN counts ON table_name=k;
 SELECT jsonb_build_object('lastSync',max(updated_at),'records',count(*) FILTER(WHERE NOT deleted),'received',count(*)>0,'android',count(*) FILTER(WHERE NOT deleted AND source_platform='android'),'windows',count(*) FILTER(WHERE NOT deleted AND source_platform='windows')) INTO sync FROM auditar_sst.device_records WHERE company_id=c;
 SELECT jsonb_build_object(
 'publishedInspections',(SELECT count(*) FROM auditar_sst.inspections WHERE company_id=c AND status='published'),
 'publishedAppInspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c AND i.status='published' AND i.legacy_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i.id AND e.status='published')),
 'publishedExternalReports',(SELECT count(*) FROM auditar_sst.external_reports_v1 WHERE company_id=c AND status='published'),
 'externalDrafts',(SELECT count(*) FROM auditar_sst.external_reports_v1 WHERE company_id=c AND status='draft'),
 'internalPdfLinks',(SELECT count(*) FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.inspections i ON i.company_id=l.company_id AND i.id=l.inspection_id WHERE l.company_id=c AND l.kind='pdf' AND i.status='published'),
 'photoLinks',(SELECT count(*) FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.inspections i ON i.company_id=l.company_id AND i.id=l.inspection_id WHERE l.company_id=c AND l.kind='photo' AND i.status='published'),
 'documents',(SELECT count(*) FROM auditar_sst.documents WHERE company_id=c),
 'open',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='open'),
 'awaiting',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='awaiting_validation'),
 'resolved',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='resolved'),
 'immediate',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status IN ('open','awaiting_validation') AND f.priority='critical'),
 'tasks',(SELECT count(*) FROM auditar_sst.operational_tasks WHERE company_id=c),
 'managementDrafts',(SELECT count(*) FROM auditar_sst.management_snapshot_drafts_v1 WHERE company_id=c),
 'operationalDrafts',(SELECT count(*) FROM auditar_sst.operational_drafts_v1 WHERE company_id=c)
 ) INTO pub;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.inspected_at DESC,x.id),'[]'::jsonb) INTO recent FROM (
 SELECT i.id,i.title,i.site,i.inspected_at,coalesce(a.display_name,'Não informado') author,CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i.id AND e.status='published') THEN 'external' WHEN i.legacy_id IS NOT NULL THEN 'app_linked' ELSE 'portal' END source
 FROM auditar_sst.inspections i LEFT JOIN auditar_sst.identities a ON a.id=i.author_id WHERE i.company_id=c AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 12)x;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.last_sync DESC,x.name),'[]'::jsonb) INTO technicians FROM (
 SELECT coalesce(i.display_name,'Não informado') name,d.updated_by,max(d.updated_at) last_sync,count(*) FILTER(WHERE NOT d.deleted) records,array_agg(DISTINCT d.source_platform) platforms FROM auditar_sst.device_records d LEFT JOIN auditar_sst.identities i ON i.id=d.updated_by WHERE d.company_id=c GROUP BY d.updated_by,i.display_name ORDER BY last_sync DESC LIMIT 30)x;
 RETURN jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),'app',app,'sync',sync,'published',pub,'recentInspections',recent,'technicians',technicians,'lastClientAccessAt',(SELECT last_access_at FROM auditar_sst.original_client_panel_access_v1 WHERE company_id=c));
END $function$;
-- statement
REVOKE ALL ON FUNCTION auditar_sst.original_company_management_v1(uuid) FROM PUBLIC;
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.original_company_management_v1(uuid) TO auditar_sst_api;
