-- Additive report-email-only migration, after 082-original-report-email-log.sql.
-- Own dispatches only; no PDF, token, fingerprint, or other user's recipient.
CREATE OR REPLACE FUNCTION auditar_sst.original_report_email_history_v1(c uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $fn$
DECLARE a uuid:=auditar_sst.actor_id(); result jsonb;
BEGIN
 IF a IS NULL OR c IS NULL OR NOT EXISTS(
 SELECT 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico'))
 OR NOT coalesce(auditar_sst.staff_access(a,c),false)
 OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND active)
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('requestId',r.request_id,'inspectionId',r.inspection_id,
 'to',r.recipient,'cc',r.cc,'fileName',r.filename,'status',r.status,
 'createdAt',r.created_at,'finishedAt',r.finished_at) ORDER BY r.created_at DESC,r.request_id DESC),'[]'::jsonb)
 INTO result FROM (SELECT request_id,inspection_id,recipient,cc,filename,status,created_at,finished_at
 FROM auditar_sst.original_report_email_log_v1 WHERE actor_id=a AND company_id=c
 ORDER BY created_at DESC,request_id DESC LIMIT 50) r;
 RETURN jsonb_build_object('ok',true,'companyId',c,'items',result);
END $fn$;
REVOKE ALL ON FUNCTION auditar_sst.original_report_email_history_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_report_email_history_v1(uuid) TO auditar_sst_api;
