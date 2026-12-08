CREATE TABLE auditar_sst.cipa_minutes_receipts_v1(
 company_id uuid NOT NULL,meeting_id uuid NOT NULL,minutes_revision bigint NOT NULL,
 member_id uuid NOT NULL REFERENCES auditar_sst.cipa_member_links(id),
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 document_fingerprint text NOT NULL CHECK(document_fingerprint ~ '^[a-f0-9]{64}$'),
 acknowledged_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,meeting_id,minutes_revision,member_id),
 FOREIGN KEY(company_id,meeting_id,minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id,meeting_id,revision)
);

ALTER TABLE auditar_sst.cipa_minutes_receipts_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_minutes_receipts_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_minutes_receipt_v1(c uuid,m uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); l auditar_sst.cipa_member_links%ROWTYPE; v auditar_sst.cipa_minutes_v1%ROWTYPE; receipt auditar_sst.cipa_minutes_receipts_v1%ROWTYPE; h text; published jsonb;
BEGIN
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('read','ack') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='ack' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 l:=auditar_sst.cipa_member_scope();
 IF l.company_id<>c THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 published:=auditar_sst.cipa_minutes_publication_v1(c,m,'read');
 IF published->>'mandateId' IS DISTINCT FROM l.mandate_id::text OR NOT auditar_sst.cipa_minutes_shared_for_v1(c,m,a) THEN RAISE EXCEPTION 'shared minutes required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v FROM auditar_sst.cipa_minutes_v1 WHERE company_id=c AND meeting_id=m AND revision=(published->>'revision')::bigint AND status='validated';
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 h:=encode(sha256(convert_to(jsonb_build_object('companyId',c,'meetingId',m,'revision',v.revision,'content',v.content,'attendanceFingerprint',v.attendance_fingerprint)::text,'UTF8')),'hex');
 IF mode='ack' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['revision','documentFingerprint','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'revision') IS DISTINCT FROM 'number' OR coalesce(p->>'revision','') !~ '^[0-9]{1,16}$' OR p->>'documentFingerprint' IS DISTINCT FROM h OR (p->>'revision')::bigint<>v.revision THEN RAISE EXCEPTION 'review current minutes' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_minutes_receipts_v1(company_id,meeting_id,minutes_revision,member_id,actor_id,document_fingerprint)
  VALUES(c,m,v.revision,l.id,a,h) ON CONFLICT DO NOTHING;
 END IF;
 SELECT * INTO receipt FROM auditar_sst.cipa_minutes_receipts_v1 WHERE company_id=c AND meeting_id=m AND minutes_revision=v.revision AND member_id=l.id;
 RETURN jsonb_build_object('ok',true,'meetingId',m,'revision',v.revision,'documentFingerprint',h,'acknowledged',receipt.member_id IS NOT NULL,'acknowledgedAt',receipt.acknowledged_at,'certifiedSignature',false,'attendanceConfirmed',false);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_receipt_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_minutes_receipt_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;
