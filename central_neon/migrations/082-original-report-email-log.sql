-- Additive QA migration. Never store PDF bytes or credentials in the log.
CREATE TABLE IF NOT EXISTS auditar_sst.original_report_email_log_v1 (
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 request_id text NOT NULL CHECK(request_id ~ '^[a-zA-Z0-9._-]{12,100}$'),
 inspection_id text NOT NULL CHECK(length(inspection_id)<=120),
 recipient text NOT NULL CHECK(length(recipient) BETWEEN 3 AND 254),
 cc text NOT NULL CHECK(length(cc)<=254),
 filename text NOT NULL CHECK(length(filename) BETWEEN 5 AND 164),
 fingerprint text NOT NULL CHECK(fingerprint ~ '^[a-f0-9]{64}$'),
 status text NOT NULL CHECK(status IN ('SENDING','SENT','UNKNOWN')),
 created_at timestamptz NOT NULL DEFAULT now(), finished_at timestamptz,
 PRIMARY KEY(actor_id,company_id,request_id)
);
ALTER TABLE auditar_sst.original_report_email_log_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.original_report_email_log_v1 FROM PUBLIC,auditar_sst_api;
CREATE OR REPLACE FUNCTION auditar_sst.original_report_email_log_operate_v1(c uuid, op text, p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst'
AS $fn$
DECLARE a uuid:=auditar_sst.actor_id(); r auditar_sst.original_report_email_log_v1%ROWTYPE;
 rid text; h text; st text; inserted integer;
BEGIN
 IF a IS NULL OR c IS NULL OR NOT EXISTS(
 SELECT 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico'))
 OR NOT coalesce(auditar_sst.staff_access(a,c),false)
 OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND active)
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF op IS NULL OR op NOT IN ('reserve','finish') OR jsonb_typeof(p) IS DISTINCT FROM 'object'
 OR octet_length(p::text)>4096 THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023'; END IF;
 rid:=p->>'requestId';h:=p->>'fingerprint';
 IF coalesce(rid,'') !~ '^[a-zA-Z0-9._-]{12,100}$' OR coalesce(h,'') !~ '^[a-f0-9]{64}$'
 THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023'; END IF;
 IF op='reserve' THEN
  IF (p-ARRAY['requestId','fingerprint','inspectionId','to','cc','fileName'])<>'{}'::jsonb
   OR NOT (p ?& ARRAY['requestId','fingerprint','inspectionId','to','cc','fileName'])
   OR EXISTS(SELECT 1 FROM jsonb_each(p) x WHERE jsonb_typeof(x.value)<>'string')
  THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023'; END IF;
  INSERT INTO auditar_sst.original_report_email_log_v1(actor_id,company_id,request_id,inspection_id,recipient,cc,filename,fingerprint,status)
  VALUES(a,c,rid,p->>'inspectionId',p->>'to',p->>'cc',p->>'fileName',h,'SENDING')
  ON CONFLICT(actor_id,company_id,request_id) DO NOTHING;
  GET DIAGNOSTICS inserted=ROW_COUNT;
  SELECT * INTO STRICT r FROM auditar_sst.original_report_email_log_v1 WHERE actor_id=a AND company_id=c AND request_id=rid;
  RETURN jsonb_build_object('created',inserted=1,'fingerprint',r.fingerprint,'status',r.status);
 END IF;
 st:=p->>'status';
 IF (p-ARRAY['requestId','fingerprint','status'])<>'{}'::jsonb OR st IS NULL OR st NOT IN ('SENT','UNKNOWN')
 THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023'; END IF;
 UPDATE auditar_sst.original_report_email_log_v1 SET status=st,finished_at=now()
 WHERE actor_id=a AND company_id=c AND request_id=rid AND fingerprint=h AND status='SENDING';
 IF NOT FOUND THEN RAISE EXCEPTION 'reservation conflict' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true);
END $fn$;
REVOKE ALL ON FUNCTION auditar_sst.original_report_email_log_operate_v1(uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.original_report_email_log_operate_v1(uuid,text,jsonb) TO auditar_sst_api;
