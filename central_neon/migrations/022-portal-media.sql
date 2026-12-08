CREATE TABLE IF NOT EXISTS auditar_sst.portal_media_links_v1(
 company_id uuid NOT NULL, inspection_id uuid NOT NULL, record_id text NOT NULL,
 kind text NOT NULL CHECK(kind IN ('photo','pdf')),asset_id uuid NOT NULL,
 shared_by uuid NOT NULL REFERENCES auditar_sst.identities(id),shared_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,inspection_id,kind,asset_id),
 FOREIGN KEY(company_id,inspection_id) REFERENCES auditar_sst.inspections(company_id,id),
 FOREIGN KEY(company_id,record_id,kind,asset_id) REFERENCES auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id)
);

ALTER TABLE auditar_sst.portal_media_links_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.portal_media_links_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.portal_media_v1(c uuid,i uuid,mode text,k text DEFAULT NULL,u uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(c); src text; result jsonb; changed int;
BEGIN
 IF a IS NULL OR r IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND
   ((r IN ('technician','auditar_admin') AND l.legacy_role IN ('admin','tecnico')) OR
    (r IN ('client','company_admin') AND l.legacy_role='cliente' AND l.permissions->'relatorios'='true'::jsonb)))
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS NULL OR mode NOT IN ('list','get','share','unshare') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode IN ('share','unshare') THEN
  IF r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 END IF;
 SELECT legacy_id INTO src FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published';
 IF NOT FOUND OR src IS NULL OR NOT auditar_sst.can_view_inspection(c,i) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('kind',l.kind,'assetId',l.asset_id,'mime',p.mime,'size',octet_length(p.data),'sha256',p.checksum) ORDER BY l.shared_at,l.asset_id),'[]')
  INTO result FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id)
  WHERE l.company_id=c AND l.inspection_id=i AND l.record_id=src;
  RETURN jsonb_build_object('ok',true,'items',result);
 END IF;
 IF k IS NULL OR k NOT IN ('photo','pdf') OR u IS NULL THEN RAISE EXCEPTION 'invalid asset' USING ERRCODE='22023'; END IF;
 IF mode='share' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=src AND p.kind=k AND p.asset_id=u AND
   ((k='photo' AND p.mime IN ('image/jpeg','image/png','image/webp')) OR (k='pdf' AND p.mime='application/pdf')) AND p.checksum=encode(sha256(p.data),'hex'))
  THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  IF (SELECT count(*) FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i)>=100 AND NOT EXISTS(SELECT 1 FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND kind=k AND asset_id=u)
  THEN RAISE EXCEPTION 'limit exceeded' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.portal_media_links_v1(company_id,inspection_id,record_id,kind,asset_id,shared_by) VALUES(c,i,src,k,u,a) ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS changed=ROW_COUNT;
 ELSIF mode='unshare' THEN
  DELETE FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND kind=k AND asset_id=u;
  GET DIAGNOSTICS changed=ROW_COUNT;
 ELSE
  SELECT jsonb_build_object('ok',true,'kind',p.kind,'assetId',p.asset_id,'mime',p.mime,'size',octet_length(p.data),'sha256',p.checksum,'base64',encode(p.data,'base64'))
   INTO result FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id)
   WHERE l.company_id=c AND l.inspection_id=i AND l.record_id=src AND l.kind=k AND l.asset_id=u;
  IF result IS NULL THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  RETURN result;
 END IF;
 IF changed=1 THEN INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
  VALUES(c,a,'portal_media_'||mode,'inspection',i,jsonb_build_object('kind',k,'assetId',u)); END IF;
 RETURN jsonb_build_object('ok',true,'shared',mode='share','changed',changed=1);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.portal_media_v1(uuid,uuid,text,text,uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.portal_media_v1(uuid,uuid,text,text,uuid) TO auditar_sst_api;
