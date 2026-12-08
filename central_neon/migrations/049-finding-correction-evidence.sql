CREATE TABLE auditar_sst.finding_correction_photos_v1(
 company_id uuid NOT NULL,
 correction_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('before','after')),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 16 AND 524288),
 sha256 text NOT NULL CHECK(sha256=encode(pg_catalog.sha256(data),'hex')),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,correction_id,kind),
 FOREIGN KEY(company_id,correction_id) REFERENCES auditar_sst.corrections(company_id,id)
);

ALTER TABLE auditar_sst.finding_correction_photos_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.finding_correction_photos_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.submit_correction(p_company uuid, p_finding uuid, p_description text, p_operation uuid, p_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE v_actor uuid:=auditar_sst.actor_id(); v_role text:=auditar_sst.company_role(p_company); v_existing auditar_sst.sync_operations%ROWTYPE; v_id uuid; v_result jsonb; v_status text;
BEGIN
IF v_actor IS NULL OR v_role IS NULL OR v_role NOT IN ('client','company_admin','technician','auditar_admin') OR NOT auditar_sst.can_view_finding(p_company,p_finding) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF NOT ((v_role IN ('technician','auditar_admin') AND auditar_sst.staff_access(v_actor,p_company)) OR (v_role IN ('client','company_admin') AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=v_actor AND l.legacy_active AND l.legacy_role='cliente' AND l.permissions->'naoConformidades'='true'::jsonb AND l.permissions->'enviarEvidencia'='true'::jsonb))) OR NOT EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=p_company AND f.id=p_finding AND f.status<>'archived' AND i.status='published') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_description IS NULL OR length(btrim(p_description)) NOT BETWEEN 1 AND 4000 OR p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
PERFORM pg_advisory_xact_lock(hashtextextended(p_company::text||':'||v_actor::text||':'||p_operation::text,0));
SELECT * INTO v_existing FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=v_actor AND operation_id=p_operation;
IF FOUND THEN IF v_existing.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN v_existing.response; END IF;
SELECT status INTO v_status FROM auditar_sst.findings WHERE company_id=p_company AND id=p_finding FOR UPDATE;
IF v_status IS DISTINCT FROM 'open' THEN RAISE EXCEPTION 'finding not open' USING ERRCODE='23514'; END IF;
INSERT INTO auditar_sst.corrections(company_id,finding_id,submitted_by,description) VALUES(p_company,p_finding,v_actor,btrim(p_description)) RETURNING id INTO v_id;
UPDATE auditar_sst.findings SET status='awaiting_validation',revision=revision+1,updated_at=now() WHERE company_id=p_company AND id=p_finding;
INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(p_company,v_actor,'correction_submitted','finding',p_finding,jsonb_build_object('correction_id',v_id));
v_result:=jsonb_build_object('correction_id',v_id,'finding_status','awaiting_validation');
INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(p_company,v_actor,p_operation,p_hash,v_result);
RETURN v_result;
END $function$;

CREATE OR REPLACE FUNCTION auditar_sst.review_correction(p_company uuid, p_correction uuid, p_decision text, p_reason text, p_operation uuid, p_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE v_actor uuid:=auditar_sst.actor_id(); v_role text:=auditar_sst.company_role(p_company); v_existing auditar_sst.sync_operations%ROWTYPE; v_finding uuid; v_status text; v_result jsonb; v_next text;
BEGIN
IF v_actor IS NULL OR v_role IS NULL OR v_role NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF NOT auditar_sst.staff_access(v_actor,p_company) OR NOT EXISTS(SELECT 1 FROM auditar_sst.corrections x JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE x.company_id=p_company AND x.id=p_correction AND f.status<>'archived' AND i.status='published') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_decision IS NULL OR p_decision NOT IN ('approved','rejected') OR length(coalesce(p_reason,''))>4000 OR (p_decision='rejected' AND length(btrim(coalesce(p_reason,'')))=0) OR p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
PERFORM pg_advisory_xact_lock(hashtextextended(p_company::text||':'||v_actor::text||':'||p_operation::text,0));
SELECT * INTO v_existing FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=v_actor AND operation_id=p_operation;
IF FOUND THEN IF v_existing.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN v_existing.response; END IF;
SELECT finding_id INTO v_finding FROM auditar_sst.corrections WHERE company_id=p_company AND id=p_correction;
IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
SELECT status INTO v_status FROM auditar_sst.findings WHERE company_id=p_company AND id=v_finding FOR UPDATE;
IF v_status IS DISTINCT FROM 'awaiting_validation' THEN RAISE EXCEPTION 'finding not awaiting validation' USING ERRCODE='23514'; END IF;
UPDATE auditar_sst.corrections SET status=p_decision,reviewed_by=v_actor,reviewed_at=now(),review_reason=nullif(btrim(coalesce(p_reason,'')),'') WHERE company_id=p_company AND id=p_correction AND status='pending';
IF NOT FOUND THEN RAISE EXCEPTION 'correction already reviewed' USING ERRCODE='23514'; END IF;
v_next:=CASE WHEN p_decision='approved' THEN 'resolved' ELSE 'open' END;
UPDATE auditar_sst.findings SET status=v_next,revision=revision+1,updated_at=now() WHERE company_id=p_company AND id=v_finding;
INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(p_company,v_actor,'correction_'||p_decision,'finding',v_finding,jsonb_build_object('correction_id',p_correction));
v_result:=jsonb_build_object('correction_id',p_correction,'finding_status',v_next);
INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(p_company,v_actor,p_operation,p_hash,v_result);
RETURN v_result;
END $function$;

CREATE OR REPLACE FUNCTION auditar_sst.finding_correction_evidence_v1(c uuid,fid uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(c); staff boolean; client boolean; cid uuid; op uuid; h text; desc_ text; after_ bytea; before_ bytea; v text; result jsonb; row_ auditar_sst.finding_correction_photos_v1%ROWTYPE; items jsonb; old_op auditar_sst.sync_operations%ROWTYPE;
BEGIN
 staff:=coalesce(r IN ('technician','auditar_admin'),false) AND auditar_sst.staff_access(a,c);
 client:=coalesce(r IN ('client','company_admin'),false) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente' AND permissions->'naoConformidades'='true'::jsonb AND permissions->'enviarEvidencia'='true'::jsonb);
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('submit','list','photo') OR NOT(staff OR client) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND f.id=fid AND f.status<>'archived' AND i.status='published') THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002';END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC,x.id),'[]') INTO items FROM (
   SELECT k.id,k.description,k.status,k.created_at,k.reviewed_at,k.review_reason,
    (SELECT coalesce(jsonb_agg(jsonb_build_object('kind',z.kind,'sha256',z.sha256,'size',octet_length(z.data)) ORDER BY z.kind),'[]') FROM auditar_sst.finding_correction_photos_v1 z WHERE z.company_id=c AND z.correction_id=k.id) photos
   FROM auditar_sst.corrections k WHERE k.company_id=c AND k.finding_id=fid AND (staff OR k.submitted_by=a) ORDER BY k.created_at DESC,k.id LIMIT 30
  )x;
  RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'items',items);
 END IF;
 IF mode='photo' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['correctionId','kind'])<>'{}' OR coalesce(p->>'correctionId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR coalesce(p->>'kind','') NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid photo' USING ERRCODE='22023';END IF;
  cid:=(p->>'correctionId')::uuid;
  SELECT z.* INTO row_ FROM auditar_sst.finding_correction_photos_v1 z JOIN auditar_sst.corrections k ON k.company_id=z.company_id AND k.id=z.correction_id WHERE z.company_id=c AND z.correction_id=cid AND k.finding_id=fid AND z.kind=p->>'kind' AND (staff OR k.submitted_by=a);
  IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002';END IF;
  RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'correctionId',cid,'kind',row_.kind,'sha256',row_.sha256,'base64',replace(encode(row_.data,'base64'),E'\n',''));
 END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['operationId','description','after','before','confirmed','reviewedForPrivacy'])<>'{}' OR octet_length(p::text)>1410000 OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR p->'reviewedForPrivacy' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'description') IS DISTINCT FROM 'string' OR length(btrim(p->>'description')) NOT BETWEEN 1 AND 4000 OR coalesce(p->>'operationId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR jsonb_typeof(p->'after') IS DISTINCT FROM 'string' OR (p?'before' AND jsonb_typeof(p->'before') IS DISTINCT FROM 'string') THEN RAISE EXCEPTION 'invalid evidence' USING ERRCODE='22023';END IF;
 FOREACH v IN ARRAY ARRAY['after','before'] LOOP
  IF NOT(p?v) THEN CONTINUE;END IF;
  IF length(p->>v) NOT BETWEEN 24 AND 699052 OR p->>v !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid photo' USING ERRCODE='22023';END IF;
  row_.data:=decode(p->>v,'base64');
  IF octet_length(row_.data) NOT BETWEEN 16 AND 524288 OR replace(encode(row_.data,'base64'),E'\n','')<>p->>v OR substring(row_.data from 1 for 3)<>decode('ffd8ff','hex') OR substring(row_.data from octet_length(row_.data)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'invalid JPEG' USING ERRCODE='22023';END IF;
  IF v='after' THEN after_:=row_.data;ELSE before_:=row_.data;END IF;
 END LOOP;
 IF before_ IS NOT NULL AND before_=after_ THEN RAISE EXCEPTION 'same image' USING ERRCODE='22023';END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 op:=(p->>'operationId')::uuid;desc_:=btrim(p->>'description');
 h:=encode(sha256(convert_to(jsonb_build_array('finding_evidence_v1',fid,p)::text,'UTF8')),'hex');
 PERFORM pg_advisory_xact_lock(hashtextextended(c::text||':'||a::text||':'||op::text,0));
 SELECT * INTO old_op FROM auditar_sst.sync_operations WHERE company_id=c AND actor_id=a AND operation_id=op;
 IF FOUND THEN
  IF old_op.request_hash<>h THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505';END IF;
  cid:=(old_op.response->>'correction_id')::uuid;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.finding_correction_photos_v1 z JOIN auditar_sst.corrections k ON k.company_id=z.company_id AND k.id=z.correction_id WHERE z.company_id=c AND z.correction_id=cid AND z.kind='after' AND k.finding_id=fid AND k.submitted_by=a) THEN RAISE EXCEPTION 'incomplete evidence' USING ERRCODE='23514';END IF;
  RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'correctionId',cid,'submissionStatus','submitted');
 END IF;
 IF (SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.finding_correction_photos_v1 WHERE company_id=c)+octet_length(after_)+coalesce(octet_length(before_),0)>52428800 THEN RAISE EXCEPTION 'photo limit' USING ERRCODE='54000';END IF;
 result:=auditar_sst.submit_correction(c,fid,desc_,op,h);
 cid:=(result->>'correction_id')::uuid;
 INSERT INTO auditar_sst.finding_correction_photos_v1(company_id,correction_id,kind,data,sha256) VALUES(c,cid,'after',after_,encode(sha256(after_),'hex'));
 IF before_ IS NOT NULL THEN INSERT INTO auditar_sst.finding_correction_photos_v1(company_id,correction_id,kind,data,sha256) VALUES(c,cid,'before',before_,encode(sha256(before_),'hex'));END IF;
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'correction_evidence_submitted','finding',fid,jsonb_build_object('correctionId',cid,'hasBefore',before_ IS NOT NULL));
 RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'correctionId',cid,'submissionStatus','submitted');
END $$;

REVOKE ALL ON FUNCTION auditar_sst.finding_correction_evidence_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.finding_correction_evidence_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;
