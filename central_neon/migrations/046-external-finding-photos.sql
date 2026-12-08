CREATE TABLE auditar_sst.external_finding_photos_v1(
 company_id uuid NOT NULL,
 finding_id uuid NOT NULL,
 report_id uuid NOT NULL,
 asset_id uuid NOT NULL,
 source_page int NOT NULL CHECK(source_page BETWEEN 1 AND 9999),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 16 AND 524288),
 sha256 text NOT NULL CHECK(sha256=encode(pg_catalog.sha256(data),'hex')),
 shared boolean NOT NULL DEFAULT false,
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,finding_id,asset_id),
 FOREIGN KEY(company_id,finding_id) REFERENCES auditar_sst.findings(company_id,id),
 FOREIGN KEY(company_id,report_id) REFERENCES auditar_sst.external_reports_v1(company_id,id),
 UNIQUE(company_id,finding_id,sha256)
);

ALTER TABLE auditar_sst.external_finding_photos_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.external_finding_photos_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.external_finding_photo_v1(c uuid,fid uuid,aid uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; client boolean; rid uuid; old auditar_sst.external_finding_photos_v1%ROWTYPE; raw bytea; h text; page_no int; out_ jsonb; share_ boolean;
BEGIN
 staff:=coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) AND auditar_sst.staff_access(a,c);
 client:=coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente' AND permissions->'naoConformidades'='true'::jsonb);
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('list','get','upload','share','unshare') OR (NOT staff AND NOT (client AND mode IN ('list','get'))) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('upload','share','unshare') THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT r.id INTO rid FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id JOIN auditar_sst.external_reports_v1 r ON r.company_id=i.company_id AND r.inspection_id=i.id
 WHERE f.company_id=c AND f.id=fid AND f.status<>'archived' AND i.status='published' AND r.status='published';
 IF rid IS NULL THEN RAISE EXCEPTION 'finding not found' USING ERRCODE='P0002'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('assetId',x.asset_id,'sourcePage',x.source_page,'sha256',x.sha256,'shared',x.shared,'size',octet_length(x.data)) ORDER BY x.created_at,x.asset_id),'[]') INTO out_ FROM auditar_sst.external_finding_photos_v1 x WHERE x.company_id=c AND x.finding_id=fid AND x.report_id=rid AND (staff OR x.shared);
  RETURN jsonb_build_object('ok',true,'findingId',fid,'items',out_,'canManage',staff);
 END IF;
 IF aid IS NULL THEN RAISE EXCEPTION 'invalid asset' USING ERRCODE='22023'; END IF;
 SELECT * INTO old FROM auditar_sst.external_finding_photos_v1 WHERE company_id=c AND finding_id=fid AND asset_id=aid AND report_id=rid;
 IF mode='upload' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['base64','sourcePage','confirmedSource','reviewedForPrivacy'])<>'{}' OR p->'confirmedSource' IS DISTINCT FROM 'true'::jsonb OR p->'reviewedForPrivacy' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'sourcePage') IS DISTINCT FROM 'number' OR coalesce(p->>'sourcePage','') !~ '^[1-9][0-9]{0,3}$' OR jsonb_typeof(p->'base64') IS DISTINCT FROM 'string' OR length(p->>'base64') NOT BETWEEN 24 AND 699052 OR p->>'base64' !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid photo' USING ERRCODE='22023'; END IF;
  page_no:=(p->>'sourcePage')::int;raw:=decode(p->>'base64','base64');h:=encode(sha256(raw),'hex');
  IF octet_length(raw) NOT BETWEEN 16 AND 524288 OR replace(encode(raw,'base64'),E'\n','')<>p->>'base64' OR substring(raw from 1 for 3)<>decode('ffd8ff','hex') OR substring(raw from octet_length(raw)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'invalid JPEG' USING ERRCODE='22023'; END IF;
  IF old.asset_id IS NOT NULL THEN
   IF old.sha256<>h OR old.source_page<>page_no THEN RAISE EXCEPTION 'photo conflict' USING ERRCODE='23514'; END IF;
  ELSE
   IF (SELECT count(*) FROM auditar_sst.external_finding_photos_v1 WHERE company_id=c AND finding_id=fid)>=5 OR (SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.external_finding_photos_v1 WHERE company_id=c)+octet_length(raw)>52428800 THEN RAISE EXCEPTION 'photo limit' USING ERRCODE='54000'; END IF;
   INSERT INTO auditar_sst.external_finding_photos_v1(company_id,finding_id,report_id,asset_id,source_page,data,sha256,created_by) VALUES(c,fid,rid,aid,page_no,raw,h,a) RETURNING * INTO old;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_photo_uploaded','finding',fid,jsonb_build_object('assetId',aid,'page',page_no,'sha256',h));
  END IF;
 END IF;
 IF old.asset_id IS NULL OR (NOT staff AND NOT old.shared) THEN RAISE EXCEPTION 'photo not found' USING ERRCODE='P0002'; END IF;
 IF mode='get' THEN RETURN jsonb_build_object('ok',true,'findingId',fid,'assetId',aid,'sha256',old.sha256,'base64',replace(encode(old.data,'base64'),E'\n','')); END IF;
 IF mode IN ('share','unshare') THEN
  IF mode='share' AND (p IS NULL OR p IS DISTINCT FROM jsonb_build_object('confirmed',true,'reviewedForPrivacy',true)) THEN RAISE EXCEPTION 'confirm share' USING ERRCODE='22023'; END IF;
  share_:=mode='share';
  IF old.shared IS DISTINCT FROM share_ THEN
   UPDATE auditar_sst.external_finding_photos_v1 SET shared=share_ WHERE company_id=c AND finding_id=fid AND asset_id=aid RETURNING * INTO old;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_photo_'||mode,'finding',fid,jsonb_build_object('assetId',aid));
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'findingId',fid,'assetId',aid,'sourcePage',old.source_page,'sha256',old.sha256,'shared',old.shared);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.external_finding_photo_v1(uuid,uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.external_finding_photo_v1(uuid,uuid,uuid,text,jsonb) TO auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.external_report_findings_v1(c uuid,rid uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE r jsonb; items jsonb;
BEGIN
 r:=auditar_sst.external_report_v1(c,rid,'read',NULL);
 IF r->>'status'<>'published' THEN RAISE EXCEPTION 'published report required' USING ERRCODE='23514';END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.title,x.id),'[]') INTO items FROM (SELECT f.id,f.title,f.priority,f.status FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND f.inspection_id=(r->>'inspectionId')::uuid AND f.status<>'archived' AND i.status='published' ORDER BY f.title,f.id LIMIT 100)x;
 RETURN jsonb_build_object('ok',true,'reportId',rid,'items',items);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.external_report_findings_v1(uuid,uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.external_report_findings_v1(uuid,uuid) TO auditar_sst_api;
