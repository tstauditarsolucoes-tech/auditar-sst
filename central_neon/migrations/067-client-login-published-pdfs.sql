-- Verified, assigned clients only; read published PDF links, never drafts.
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_client_login_profile_v1(p_email text DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
 SELECT coalesce((SELECT jsonb_build_object('ok',true,'role','cliente','name',i.display_name,'account',i.auth_subject)
 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject
 WHERE i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active AND l.legacy_role='cliente'
 AND u."emailVerified" AND NOT coalesce(u.banned,false) AND (p_email IS NULL OR lower(u.email)=lower(p_email))
 AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
 WHERE m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin')
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived))
 ),'{"ok":false}'::jsonb)
$function$
-- statement
REVOKE ALL ON FUNCTION auditar_sst.original_client_login_profile_v1(text) FROM PUBLIC
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.original_client_login_profile_v1(text) TO auditar_sst_api
-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_panel_session_v1(mode text, h text, ttl integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid; sub text;
BEGIN
 IF mode IS NULL OR mode NOT IN ('issue','resolve','revoke') OR h IS NULL OR h !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid session operation' USING ERRCODE='22023'; END IF;
 IF mode='issue' THEN
  IF ttl IS NULL OR ttl NOT BETWEEN 1 AND 600 THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
  a:=auditar_sst.actor_id();
  IF coalesce((auditar_sst.original_client_login_profile_v1(NULL)->>'ok')::boolean,false) IS NOT TRUE THEN a:=auditar_sst.require_global_admin(); END IF;
  SELECT i.auth_subject INTO sub FROM auditar_sst.identities i JOIN neon_auth."user" u ON u.id::text=i.auth_subject WHERE i.id=a AND i.active AND u."emailVerified" AND NOT coalesce(u.banned,false) FOR UPDATE OF i;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  DELETE FROM auditar_sst.original_panel_sessions_v1 WHERE identity_id=a AND expires_at<=now();
  IF (SELECT count(*) FROM auditar_sst.original_panel_sessions_v1 WHERE identity_id=a)>=5 THEN RAISE EXCEPTION 'session limit' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.original_panel_sessions_v1(token_hash,identity_id,auth_subject,expires_at) VALUES(h,a,sub,now()+make_interval(secs=>ttl));
  RETURN jsonb_build_object('ok',true);
 END IF;
 IF ttl IS NOT NULL THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
 IF mode='revoke' THEN
  -- Possession of the high entropy session bearer authorizes revocation of that session only.
  DELETE FROM auditar_sst.original_panel_sessions_v1 WHERE token_hash=h;
  RETURN jsonb_build_object('ok',true);
 END IF;
 SELECT s.auth_subject INTO sub FROM auditar_sst.original_panel_sessions_v1 s
 JOIN auditar_sst.identities i ON i.id=s.identity_id AND i.active AND i.auth_subject=s.auth_subject
 JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND ((l.legacy_role='admin' AND l.all_companies) OR (l.legacy_role='cliente' AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active WHERE m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin') AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived))))
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject AND u."emailVerified" AND NOT coalesce(u.banned,false)
 WHERE s.token_hash=h AND s.expires_at>now();
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'subject',sub);
END $function$

-- statement
CREATE OR REPLACE FUNCTION auditar_sst.original_client_pdfs_v1(c uuid,i uuid DEFAULT NULL,u uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); r jsonb; item jsonb; raw bytea; fname text; h text;
BEGIN
 IF a IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='cliente' AND l.permissions->'relatorios'='true'::jsonb)
 OR NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF i IS NULL AND u IS NULL THEN
  WITH visible AS (SELECT id,legacy_id,inspected_at FROM auditar_sst.inspections WHERE company_id=c AND status='published' ORDER BY inspected_at DESC,id LIMIT 200),
  files AS (
   SELECT v.id AS "inspectionId",e.id AS "fileId",e.filename,'external' AS source,octet_length(e.data) size FROM visible v JOIN auditar_sst.external_reports_v1 e ON e.company_id=c AND e.inspection_id=v.id AND e.status='published'
   UNION ALL SELECT v.id,l.asset_id,'relatorio-'||l.asset_id||'.pdf','app',octet_length(p.data) FROM visible v JOIN auditar_sst.portal_media_links_v1 l ON l.company_id=c AND l.inspection_id=v.id AND l.record_id=v.legacy_id AND l.kind='pdf' JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id) WHERE p.mime='application/pdf')
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') INTO r FROM (SELECT * FROM files ORDER BY "inspectionId","fileId" LIMIT 1000)x;
  RETURN jsonb_build_object('ok',true,'items',r,'limited',jsonb_array_length(r)>=1000);
 END IF;
 IF i IS NULL OR u IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published') THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 SELECT e.data,e.filename,e.sha256 INTO raw,fname,h FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i AND e.id=u AND e.status='published';
 IF NOT FOUND THEN
 SELECT p.data,'relatorio-'||p.asset_id||'.pdf',p.checksum INTO raw,fname,h FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id) JOIN auditar_sst.inspections z ON z.company_id=l.company_id AND z.id=l.inspection_id AND z.legacy_id=l.record_id
 WHERE l.company_id=c AND l.inspection_id=i AND l.asset_id=u AND l.kind='pdf' AND p.mime='application/pdf' AND z.status='published';
 END IF;
 IF raw IS NULL OR octet_length(raw) NOT BETWEEN 16 AND 4194304 OR substring(raw from 1 for 5)<>convert_to('%PDF-','UTF8') OR encode(sha256(raw),'hex') IS DISTINCT FROM h THEN RAISE EXCEPTION 'unavailable' USING ERRCODE='P0002'; END IF;
 RETURN jsonb_build_object('ok',true,'inspectionId',i,'fileId',u,'filename',fname,'mime','application/pdf','base64',replace(encode(raw,'base64'),E'\n',''));
END $function$
-- statement
REVOKE ALL ON FUNCTION auditar_sst.original_client_pdfs_v1(uuid,uuid,uuid) FROM PUBLIC
-- statement
GRANT EXECUTE ON FUNCTION auditar_sst.original_client_pdfs_v1(uuid,uuid,uuid) TO auditar_sst_api