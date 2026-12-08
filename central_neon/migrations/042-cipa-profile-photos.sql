CREATE TABLE auditar_sst.cipa_profile_photos_v1(
 company_id uuid NOT NULL,mandate_id uuid NOT NULL,member_id uuid NOT NULL,
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 data bytea,sha256 text,
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id),updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,mandate_id,member_id),
 FOREIGN KEY(company_id,mandate_id,member_id) REFERENCES auditar_sst.cipa_member_profiles_v1(company_id,mandate_id,member_id),
 CHECK((data IS NULL AND sha256 IS NULL) OR (data IS NOT NULL AND octet_length(data) BETWEEN 16 AND 262144 AND sha256 IS NOT NULL AND sha256=encode(pg_catalog.sha256(data),'hex')))
);

ALTER TABLE auditar_sst.cipa_profile_photos_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_profile_photos_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_profile_photo_v1(c uuid,m uuid,member uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); own boolean; staff boolean; old auditar_sst.cipa_profile_photos_v1%ROWTYPE; saved auditar_sst.cipa_profile_photos_v1%ROWTYPE; b bigint; raw bytea; h text; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('read','save','remove') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'read' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 SELECT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links l JOIN auditar_sst.cipa_member_profiles_v1 p ON p.company_id=l.company_id AND p.mandate_id=l.mandate_id AND p.member_id=l.id
 JOIN auditar_sst.cipa_mandates_v1 md ON md.company_id=l.company_id AND md.id=l.mandate_id AND md.status='active'
 JOIN auditar_sst.companies co ON co.id=l.company_id AND co.active
 JOIN auditar_sst.device_records w ON w.company_id=l.company_id AND w.table_name='workers' AND w.record_id=p.worker_id AND NOT w.deleted
 WHERE l.company_id=c AND l.mandate_id=m AND l.id=member AND l.identity_id=a AND l.active AND today BETWEEN l.starts_on AND l.ends_on AND today BETWEEN md.starts_on AND md.ends_on) INTO own;
 IF NOT own AND NOT (staff AND mode='read') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_profiles_v1 WHERE company_id=c AND mandate_id=m AND member_id=member) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_profile_photos_v1 WHERE company_id=c AND mandate_id=m AND member_id=member;
 IF mode='read' THEN
  RETURN jsonb_build_object('ok',true,'memberId',member,'revision',coalesce(old.revision,0),'hasPhoto',old.data IS NOT NULL,'base64',CASE WHEN old.data IS NULL THEN NULL ELSE replace(encode(old.data,'base64'),E'\n','') END,'sha256',old.sha256,'canEdit',own);
 END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid photo revision' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 IF b>9007199254740990 THEN RAISE EXCEPTION 'invalid photo revision' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  IF (p-ARRAY['baseVersion','base64','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'base64') IS DISTINCT FROM 'string' OR length(p->>'base64') NOT BETWEEN 24 AND 349528 OR (p->>'base64') !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid photo' USING ERRCODE='22023'; END IF;
  raw:=decode(p->>'base64','base64');
  IF octet_length(raw) NOT BETWEEN 16 AND 262144 OR replace(encode(raw,'base64'),E'\n','')<>p->>'base64' OR substring(raw from 1 for 3)<>decode('ffd8ff','hex') OR substring(raw from octet_length(raw)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'invalid JPEG' USING ERRCODE='22023'; END IF;
  h:=encode(sha256(raw),'hex');
 ELSE
  IF (p-ARRAY['baseVersion','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'confirm removal' USING ERRCODE='22023'; END IF;
 END IF;
 IF old.sha256 IS NOT DISTINCT FROM h THEN RETURN jsonb_build_object('ok',true,'memberId',member,'revision',coalesce(old.revision,0),'hasPhoto',old.data IS NOT NULL); END IF;
 IF b<>coalesce(old.revision,0) THEN RAISE EXCEPTION 'photo conflict' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.cipa_profile_photos_v1(company_id,mandate_id,member_id,revision,data,sha256,updated_by) VALUES(c,m,member,b+1,raw,h,a)
 ON CONFLICT(company_id,mandate_id,member_id) DO UPDATE SET revision=excluded.revision,data=excluded.data,sha256=excluded.sha256,updated_by=a,updated_at=now() RETURNING * INTO saved;
 RETURN jsonb_build_object('ok',true,'memberId',member,'revision',saved.revision,'hasPhoto',saved.data IS NOT NULL);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_profile_photo_v1(uuid,uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_profile_photo_v1(uuid,uuid,uuid,text,jsonb) TO auditar_sst_api;
