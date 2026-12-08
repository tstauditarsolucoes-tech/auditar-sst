CREATE OR REPLACE FUNCTION auditar_sst.original_monthly_services_v1(c uuid,period text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $f$
DECLARE a uuid:=auditar_sst.actor_id(); r text; perms jsonb; lo timestamptz; hi timestamptz; month_start date; result jsonb; show_reports boolean; show_findings boolean; show_corrections boolean;
BEGIN
 SELECT legacy_role,permissions INTO r,perms FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
 IF c IS NULL OR r IS NULL OR r NOT IN ('admin','cliente') OR (r='admin' AND NOT auditar_sst.staff_access(a,c)) OR (r='cliente' AND NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF period IS NULL OR period !~ '^(20[0-9]{2})-(0[1-9]|1[0-2])$' THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023';END IF;
 month_start:=(period||'-01')::date;lo:=month_start::timestamp AT TIME ZONE 'America/Fortaleza';hi:=(month_start+interval '1 month') AT TIME ZONE 'America/Fortaleza';
 show_reports:=r='admin' OR coalesce(perms->'relatorios'='true'::jsonb,false);
 show_findings:=r='admin' OR coalesce(perms->'naoConformidades'='true'::jsonb,false);
 show_corrections:=show_findings AND (r='admin' OR coalesce(perms->'acoesCorretivas'='true'::jsonb,false));
 IF NOT(show_reports OR show_findings) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 WITH published AS (SELECT * FROM auditar_sst.inspections WHERE company_id=c AND status='published'),
 visits AS (SELECT * FROM published WHERE inspected_at>=lo AND inspected_at<hi),
 events AS (
 SELECT 'inspection' kind,v.inspected_at at,v.title,v.site,CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published') THEN 'Inspeção de relatório externo' WHEN v.legacy_id IS NOT NULL THEN 'Inspeção vinculada ao app' ELSE 'Inspeção publicada' END detail FROM visits v WHERE show_reports
 UNION ALL SELECT 'external_pdf',e.published_at,i.title,i.site,'Relatório externo publicado' FROM published i JOIN auditar_sst.external_reports_v1 e ON e.company_id=c AND e.inspection_id=i.id AND e.status='published' WHERE show_reports AND e.published_at>=lo AND e.published_at<hi
 UNION ALL SELECT 'internal_pdf',l.shared_at,i.title,i.site,'PDF do aplicativo compartilhado' FROM published i JOIN auditar_sst.portal_media_links_v1 l ON l.company_id=c AND l.inspection_id=i.id AND l.kind='pdf' WHERE show_reports AND l.shared_at>=lo AND l.shared_at<hi
 UNION ALL SELECT 'finding',f.created_at,f.title,i.site,'Não conformidade registrada' FROM published i JOIN auditar_sst.findings f ON f.company_id=c AND f.inspection_id=i.id AND f.status<>'archived' WHERE show_findings AND f.created_at>=lo AND f.created_at<hi
 UNION ALL SELECT 'validated',k.reviewed_at,f.title,i.site,'Correção validada pela Auditar' FROM published i JOIN auditar_sst.findings f ON f.company_id=c AND f.inspection_id=i.id AND f.status<>'archived' JOIN auditar_sst.corrections k ON k.company_id=c AND k.finding_id=f.id AND k.status='approved' WHERE show_corrections AND k.reviewed_at>=lo AND k.reviewed_at<hi
 UNION ALL SELECT 'returned',k.reviewed_at,f.title,i.site,'Correção devolvida para adequação' FROM published i JOIN auditar_sst.findings f ON f.company_id=c AND f.inspection_id=i.id AND f.status<>'archived' JOIN auditar_sst.corrections k ON k.company_id=c AND k.finding_id=f.id AND k.status='rejected' WHERE show_corrections AND k.reviewed_at>=lo AND k.reviewed_at<hi
 ), counts AS (SELECT kind,count(*) n FROM events GROUP BY kind)
 SELECT jsonb_build_object('ok',true,'companyId',c,'period',period,'generatedAt',now(),
 'counts',jsonb_build_object('inspection',CASE WHEN show_reports THEN coalesce((SELECT n FROM counts WHERE kind='inspection'),0) END,'internal_pdf',CASE WHEN show_reports THEN coalesce((SELECT n FROM counts WHERE kind='internal_pdf'),0) END,'external_pdf',CASE WHEN show_reports THEN coalesce((SELECT n FROM counts WHERE kind='external_pdf'),0) END,'finding',CASE WHEN show_findings THEN coalesce((SELECT n FROM counts WHERE kind='finding'),0) END,'validated',CASE WHEN show_corrections THEN coalesce((SELECT n FROM counts WHERE kind='validated'),0) END,'returned',CASE WHEN show_corrections THEN coalesce((SELECT n FROM counts WHERE kind='returned'),0) END),
 'items',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC,x.kind,x.title) FROM (SELECT * FROM events ORDER BY at DESC,kind,title LIMIT 200)x),'[]'::jsonb),'limited',(SELECT count(*)>200 FROM events),
 'app',CASE WHEN r='admin' THEN jsonb_build_object('received',EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c),'lastSync',(SELECT max(updated_at) FROM auditar_sst.device_records WHERE company_id=c),'updatedRecords',(SELECT count(*) FROM auditar_sst.device_records WHERE company_id=c AND NOT deleted AND updated_at>=lo AND updated_at<hi)) ELSE NULL END)
 INTO result;
 RETURN result;
END $f$;
-- statement
REVOKE ALL ON FUNCTION auditar_sst.original_monthly_services_v1(uuid,text) FROM PUBLIC;
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.original_monthly_services_v1(uuid,text) TO auditar_sst_api;
