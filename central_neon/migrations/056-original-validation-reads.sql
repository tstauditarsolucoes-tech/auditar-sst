-- Compatibility for original pending validation list and staff evidence queue.
-- Read-only, no historical import, review or sharing changes.
CREATE FUNCTION auditar_sst.original_admin_pending_v1()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE items jsonb; n bigint;
BEGIN
 PERFORM auditar_sst.require_global_admin();
 SELECT count(*) INTO n FROM auditar_sst.corrections k JOIN auditar_sst.companies c ON c.id=k.company_id AND c.active JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE k.status='pending' AND f.status<>'archived' AND i.status='published';
 IF n>500 THEN RAISE EXCEPTION 'too many results' USING ERRCODE='54000'; END IF;
 SELECT coalesce(jsonb_agg(x ORDER BY x->>'date' DESC,x->>'id'),'[]'::jsonb) INTO items FROM (
 SELECT jsonb_build_object('id',k.id,'companyId',c.id,'companyName',c.name,'ncId',f.id,'date',k.created_at,'note',k.description,'hasPhoto',EXISTS(SELECT 1 FROM auditar_sst.finding_correction_photos_v1 z WHERE z.company_id=k.company_id AND z.correction_id=k.id AND z.kind='after')) x
 FROM auditar_sst.corrections k JOIN auditar_sst.companies c ON c.id=k.company_id AND c.active JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE k.status='pending' AND f.status<>'archived' AND i.status='published'
 ) q;
 RETURN jsonb_build_object('ok',true,'items',items);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.original_admin_pending_v1() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_admin_pending_v1() TO auditar_sst_api;
CREATE FUNCTION auditar_sst.original_evidence_queue_v1(c uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); items jsonb; n bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT count(*) INTO n FROM auditar_sst.corrections k JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE k.company_id=c AND k.status='pending' AND f.status<>'archived' AND i.status='published';
 IF n>500 THEN RAISE EXCEPTION 'too many results' USING ERRCODE='54000'; END IF;
 SELECT coalesce(jsonb_agg(x ORDER BY x->>'date' DESC,x->>'id'),'[]'::jsonb) INTO items FROM (
 SELECT jsonb_build_object('id',k.id,'ncId',f.id,'date',k.created_at,'note',k.description,'status','PENDENTE_VALIDACAO','hasPhoto',EXISTS(SELECT 1 FROM auditar_sst.finding_correction_photos_v1 z WHERE z.company_id=k.company_id AND z.correction_id=k.id AND z.kind='after')) x
 FROM auditar_sst.corrections k JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE k.company_id=c AND k.status='pending' AND f.status<>'archived' AND i.status='published'
 ) q;
 RETURN jsonb_build_object('ok',true,'evidences',items);
END $$;
REVOKE ALL ON FUNCTION auditar_sst.original_evidence_queue_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_evidence_queue_v1(uuid) TO auditar_sst_api;
