CREATE TABLE auditar_sst.cipa_correction_photos_v1(
 company_id uuid NOT NULL,report_id uuid NOT NULL REFERENCES auditar_sst.cipa_correction_reports_v1(id),
 phase text NOT NULL CHECK(phase IN ('before','after')),
 mime text NOT NULL CHECK(mime IN ('image/jpeg','image/png')),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 16 AND 1048576),
 sha256 text NOT NULL CHECK(sha256 ~ '^[a-f0-9]{64}$' AND sha256=encode(pg_catalog.sha256(data),'hex')),
 uploaded_by uuid NOT NULL REFERENCES auditar_sst.identities(id),uploaded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,report_id,phase)
);

ALTER TABLE auditar_sst.cipa_correction_photos_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_correction_photos_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_correction_photos_v1(c uuid,oid uuid,rid uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; l auditar_sst.cipa_member_links%ROWTYPE; o auditar_sst.cipa_member_observations%ROWTYPE; e auditar_sst.cipa_correction_reports_v1%ROWTYPE; existing jsonb; photo jsonb; k text; mt text; raw bytea; hs text; old auditar_sst.cipa_correction_photos_v1%ROWTYPE; hashes text[]:='{}';
BEGIN
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('list','get','save') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='save' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT staff OR mode='save' THEN
  l:=auditar_sst.cipa_member_scope();
  IF l.company_id<>c THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO o FROM auditar_sst.cipa_member_observations WHERE company_id=c AND id=oid AND EXISTS(SELECT 1 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=c AND s.observation_id=oid) FOR UPDATE;
 IF NOT FOUND OR ((NOT staff OR mode='save') AND (o.member_id<>l.id OR o.mandate_id<>l.mandate_id)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO e FROM auditar_sst.cipa_correction_reports_v1 WHERE company_id=c AND observation_id=oid AND id=rid AND member_id=o.member_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('phase',phase,'mime',mime,'sha256',sha256,'bytes',octet_length(data),'uploadedAt',uploaded_at) ORDER BY phase),'[]'::jsonb) INTO existing FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c AND report_id=rid;
  RETURN jsonb_build_object('ok',true,'reportId',rid,'reviewId',e.review_id,'photos',existing,'canUpload',NOT staff AND o.status='Orientado' AND o.review_id=e.review_id AND jsonb_array_length(existing)=0);
 END IF;
 IF mode='get' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['phase'])<>'{}'::jsonb OR coalesce(p->>'phase','') NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid photo phase' USING ERRCODE='22023'; END IF;
  SELECT * INTO old FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c AND report_id=rid AND phase=p->>'phase';
  IF NOT FOUND THEN RAISE EXCEPTION 'photo unavailable' USING ERRCODE='P0002'; END IF;
  RETURN jsonb_build_object('ok',true,'reportId',rid,'phase',old.phase,'mime',old.mime,'sha256',old.sha256,'base64',replace(encode(old.data,'base64'),E'\n',''));
 END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['before','after','confirmedPrivacyReview'])<>'{}'::jsonb OR p->'confirmedPrivacyReview' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'privacy review required' USING ERRCODE='22023'; END IF;
 IF o.status<>'Orientado' OR o.review_id IS DISTINCT FROM e.review_id OR NOT o.feedback_read THEN RAISE EXCEPTION 'current correction required' USING ERRCODE='23514'; END IF;
 FOREACH k IN ARRAY ARRAY['before','after'] LOOP
  photo:=p->k;mt:=photo->>'mime';
  IF jsonb_typeof(photo) IS DISTINCT FROM 'object' OR (photo-ARRAY['mime','base64'])<>'{}'::jsonb OR mt IS NULL OR mt NOT IN ('image/jpeg','image/png') OR jsonb_typeof(photo->'base64') IS DISTINCT FROM 'string' OR length(photo->>'base64') NOT BETWEEN 24 AND 1398104 OR (photo->>'base64') !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid image' USING ERRCODE='22023'; END IF;
  raw:=decode(photo->>'base64','base64');
  IF octet_length(raw) NOT BETWEEN 16 AND 1048576 OR replace(encode(raw,'base64'),E'\n','')<>photo->>'base64' OR
  (mt='image/png' AND (substring(raw from 1 for 8)<>decode('89504e470d0a1a0a','hex') OR substring(raw from octet_length(raw)-11 for 12)<>decode('0000000049454e44ae426082','hex'))) OR
  (mt='image/jpeg' AND (substring(raw from 1 for 3)<>decode('ffd8ff','hex') OR substring(raw from octet_length(raw)-1 for 2)<>decode('ffd9','hex'))) THEN RAISE EXCEPTION 'invalid image bytes' USING ERRCODE='22023'; END IF;
  hs:=encode(sha256(raw),'hex');hashes:=array_append(hashes,hs);
  SELECT * INTO old FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c AND report_id=rid AND phase=k;
  IF FOUND THEN
   IF old.sha256<>hs OR old.mime<>mt THEN RAISE EXCEPTION 'immutable photo conflict' USING ERRCODE='23514'; END IF;
  ELSE
   IF (SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c)+octet_length(raw)>104857600 THEN RAISE EXCEPTION 'company photo limit' USING ERRCODE='23514'; END IF;
   INSERT INTO auditar_sst.cipa_correction_photos_v1(company_id,report_id,phase,mime,data,sha256,uploaded_by) VALUES(c,rid,k,mt,raw,hs,a);
  END IF;
 END LOOP;
 IF hashes[1]=hashes[2] THEN RAISE EXCEPTION 'before and after must differ' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('ok',true,'reportId',rid,'reviewId',e.review_id,'saved',2);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_correction_photos_v1(uuid,uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_correction_photos_v1(uuid,uuid,uuid,text,jsonb) TO auditar_sst_api;
