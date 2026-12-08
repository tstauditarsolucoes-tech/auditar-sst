CREATE TABLE auditar_sst.cipa_correction_reports_v1(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 observation_id uuid NOT NULL REFERENCES auditar_sst.cipa_member_observations(id),
 review_id uuid NOT NULL,member_id uuid NOT NULL REFERENCES auditar_sst.cipa_member_links(id),
 before_note text NOT NULL CHECK(length(btrim(before_note)) BETWEEN 8 AND 1600),
 after_note text NOT NULL CHECK(length(btrim(after_note)) BETWEEN 8 AND 1600),
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(company_id,observation_id,review_id)
);

CREATE TABLE auditar_sst.cipa_recommendation_history_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 observation_id uuid NOT NULL REFERENCES auditar_sst.cipa_member_observations(id),
 review_id uuid NOT NULL,actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 status text NOT NULL CHECK(status IN ('Em análise','Orientado','Validado')),
 feedback text NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,observation_id,review_id)
);

ALTER TABLE auditar_sst.cipa_correction_reports_v1 ENABLE ROW LEVEL SECURITY;

ALTER TABLE auditar_sst.cipa_recommendation_history_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_correction_reports_v1,auditar_sst.cipa_recommendation_history_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_staff_review(p_company uuid, p_id uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); o auditar_sst.cipa_member_observations%ROWTYPE; next_status text:=p->>'status'; msg text:=btrim(coalesce(p->>'feedback','')); expected uuid; BEGIN
IF NOT auditar_sst.staff_access(a,p_company) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR next_status IS NULL OR next_status NOT IN ('Em análise','Orientado','Validado') OR length(msg) NOT BETWEEN 8 AND 1600 THEN RAISE EXCEPTION 'invalid review' USING ERRCODE='22023'; END IF;
expected:=nullif(p->>'expectedReviewId','')::uuid;
SELECT * INTO o FROM auditar_sst.cipa_member_observations WHERE company_id=p_company AND id=p_id FOR UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
IF o.review_id IS DISTINCT FROM expected THEN RAISE EXCEPTION 'review conflict' USING ERRCODE='23505'; END IF;
IF next_status='Validado' AND EXISTS(SELECT 1 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=p_company AND s.observation_id=o.id) THEN
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_correction_reports_v1 e WHERE e.company_id=p_company AND e.observation_id=o.id AND e.review_id=o.review_id AND e.id=nullif(p->>'expectedEvidenceId','')::uuid) THEN RAISE EXCEPTION 'current correction report required' USING ERRCODE='23514'; END IF;
END IF;
IF NOT ((o.status='Recebido' AND next_status IN ('Em análise','Orientado')) OR (o.status='Em análise' AND next_status='Orientado') OR (o.status='Orientado' AND next_status IN ('Orientado','Validado'))) THEN RAISE EXCEPTION 'invalid transition' USING ERRCODE='22023'; END IF;
UPDATE auditar_sst.cipa_member_observations SET status=next_status,feedback=msg,review_id=gen_random_uuid(),feedback_read=false,reviewed_by=a,updated_at=now() WHERE id=o.id RETURNING * INTO o;
INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(p_company,a,'cipa_observation_review','cipa_observation',o.id,jsonb_build_object('status',next_status,'reviewId',o.review_id));
IF EXISTS(SELECT 1 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=p_company AND s.observation_id=o.id) THEN
 INSERT INTO auditar_sst.cipa_recommendation_history_v1(company_id,observation_id,review_id,actor_id,status,feedback) VALUES(p_company,o.id,o.review_id,a,o.status,o.feedback);
END IF;
RETURN jsonb_build_object('ok',true,'id',o.id,'status',o.status,'reviewId',o.review_id); END $function$;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_recommendation_v1(c uuid, oid uuid, mode text, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; l auditar_sst.cipa_member_links%ROWTYPE; o auditar_sst.cipa_member_observations%ROWTYPE; e auditar_sst.cipa_correction_reports_v1%ROWTYPE; rid uuid; bef text; aft text; history jsonb; reports jsonb;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS NULL OR mode NOT IN ('read','submit','review','ack') THEN RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023'; END IF;
 IF mode<>'read' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT staff OR mode IN ('submit','ack') THEN
  l:=auditar_sst.cipa_member_scope();
  IF l.company_id<>c THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO o FROM auditar_sst.cipa_member_observations WHERE company_id=c AND id=oid AND EXISTS(SELECT 1 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=c AND s.observation_id=oid) FOR UPDATE;
 IF NOT FOUND OR ((NOT staff OR mode IN ('submit','ack')) AND (o.member_id<>l.id OR o.mandate_id<>l.mandate_id)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='read' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at,x.review_id),'[]'::jsonb) INTO history FROM (SELECT review_id,status,feedback,created_at FROM auditar_sst.cipa_recommendation_history_v1 WHERE company_id=c AND observation_id=oid ORDER BY created_at DESC,review_id LIMIT 201)x;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at,x.id),'[]'::jsonb) INTO reports FROM (SELECT id,review_id,before_note,after_note,created_at FROM auditar_sst.cipa_correction_reports_v1 WHERE company_id=c AND observation_id=oid ORDER BY created_at DESC,id LIMIT 201)x;
  IF jsonb_array_length(history)>200 OR jsonb_array_length(reports)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'observation',to_jsonb(o)-ARRAY['request_id','reviewed_by'],'history',history,'reports',reports,'canReview',staff,'photoEvidenceSupported',false);
 END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023'; END IF;
 IF mode='review' THEN
  IF NOT staff THEN RAISE EXCEPTION 'technical review required' USING ERRCODE='42501'; END IF;
  IF (p-ARRAY['status','feedback','expectedReviewId','expectedEvidenceId'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  IF (SELECT count(*) FROM auditar_sst.cipa_recommendation_history_v1 WHERE company_id=c AND observation_id=oid)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN auditar_sst.cipa_staff_review(c,oid,p);
 END IF;
 rid:=(p->>'reviewId')::uuid;
 IF rid IS NULL OR o.review_id IS DISTINCT FROM rid THEN RAISE EXCEPTION 'review conflict' USING ERRCODE='23514'; END IF;
 IF mode='ack' THEN
  IF (p-ARRAY['reviewId'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  RETURN auditar_sst.cipa_member_ack_feedback(oid,rid);
 END IF;
 IF (p-ARRAY['reviewId','beforeNote','afterNote'])<>'{}'::jsonb OR jsonb_typeof(p->'beforeNote') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'afterNote') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
 bef:=btrim(p->>'beforeNote');aft:=btrim(p->>'afterNote');
 IF length(bef) NOT BETWEEN 8 AND 1600 OR length(aft) NOT BETWEEN 8 AND 1600 THEN RAISE EXCEPTION 'invalid evidence notes' USING ERRCODE='22023'; END IF;
 IF o.status<>'Orientado' OR NOT o.feedback_read THEN RAISE EXCEPTION 'acknowledge current guidance first' USING ERRCODE='23514'; END IF;
 SELECT * INTO e FROM auditar_sst.cipa_correction_reports_v1 WHERE company_id=c AND observation_id=oid AND review_id=rid;
 IF FOUND THEN
  IF e.before_note=bef AND e.after_note=aft THEN RETURN jsonb_build_object('ok',true,'id',e.id,'reviewId',rid,'status','awaiting_technical_review'); END IF;
  RAISE EXCEPTION 'correction conflict' USING ERRCODE='23514';
 END IF;
 IF (SELECT count(*) FROM auditar_sst.cipa_correction_reports_v1 WHERE company_id=c AND observation_id=oid)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.cipa_correction_reports_v1(company_id,observation_id,review_id,member_id,before_note,after_note,created_by) VALUES(c,oid,rid,l.id,bef,aft,a) RETURNING * INTO e;
 RETURN jsonb_build_object('ok',true,'id',e.id,'reviewId',rid,'status','awaiting_technical_review');
END $function$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_recommendation_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_recommendation_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;
