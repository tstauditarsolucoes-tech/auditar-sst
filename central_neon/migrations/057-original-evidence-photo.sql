-- Read-only photographic evidence for the original UI's correction ID contract.
-- Resolve exactly one visible correction; never return other companies' photographs.
CREATE FUNCTION auditar_sst.original_evidence_photo_v1(k uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); c uuid; n bigint; bytes bytea; h text;
BEGIN
 IF a IS NULL OR k IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT count(*) INTO n
 FROM auditar_sst.corrections x JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id
 JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE x.id=k AND f.status<>'archived' AND i.status='published' AND auditar_sst.staff_access(a,x.company_id);
 IF n<>1 THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 SELECT x.company_id INTO STRICT c
 FROM auditar_sst.corrections x JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id
 JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE x.id=k AND f.status<>'archived' AND i.status='published' AND auditar_sst.staff_access(a,x.company_id);
 SELECT z.data,z.sha256 INTO bytes,h FROM auditar_sst.finding_correction_photos_v1 z
 WHERE z.company_id=c AND z.correction_id=k AND z.kind='after';
 IF NOT FOUND OR bytes IS NULL OR octet_length(bytes) NOT BETWEEN 16 AND 524288 OR
 substring(bytes from 1 for 3)<>decode('ffd8ff','hex') OR substring(bytes from octet_length(bytes)-1 for 2)<>decode('ffd9','hex')
 OR h IS DISTINCT FROM encode(sha256(bytes),'hex') THEN RAISE EXCEPTION 'photo unavailable' USING ERRCODE='P0002'; END IF;
 RETURN jsonb_build_object('ok',true,'mimeType','image/jpeg','base64',replace(encode(bytes,'base64'),E'\n',''));
END $$;
REVOKE ALL ON FUNCTION auditar_sst.original_evidence_photo_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_evidence_photo_v1(uuid) TO auditar_sst_api;
