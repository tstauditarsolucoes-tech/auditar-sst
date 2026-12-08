CREATE TABLE auditar_sst.cipa_minutes_signatures_v1(
 company_id uuid NOT NULL,meeting_id uuid NOT NULL,minutes_revision bigint NOT NULL,
 member_id uuid NOT NULL REFERENCES auditar_sst.cipa_member_links(id),
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 signer_name text NOT NULL CHECK(length(btrim(signer_name)) BETWEEN 1 AND 300),
 document_fingerprint text NOT NULL CHECK(document_fingerprint ~ '^[a-f0-9]{64}$'),
 declaration_version text NOT NULL CHECK(declaration_version='cipa-minutes-agreement-v1'),
 signed_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,meeting_id,minutes_revision,member_id),
 FOREIGN KEY(company_id,meeting_id,minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id,meeting_id,revision)
);

ALTER TABLE auditar_sst.cipa_minutes_signatures_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_minutes_signatures_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_minutes_signature_v1(c uuid,m uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); l auditar_sst.cipa_member_links%ROWTYPE; v auditar_sst.cipa_minutes_v1%ROWTYPE; s auditar_sst.cipa_minutes_signatures_v1%ROWTYPE; receipt jsonb; pub jsonb; h text; nm text; eligible boolean; staff boolean; validator boolean; signatures jsonb;
BEGIN
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('read','sign','summary') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='sign' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 pub:=auditar_sst.cipa_minutes_publication_v1(c,m,'read');
 SELECT * INTO v FROM auditar_sst.cipa_minutes_v1 WHERE company_id=c AND meeting_id=m AND revision=(pub->>'revision')::bigint AND status='validated';
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 h:=encode(sha256(convert_to(jsonb_build_object('companyId',c,'meetingId',m,'revision',v.revision,'content',v.content,'attendanceFingerprint',v.attendance_fingerprint)::text,'UTF8')),'hex');
 IF mode='summary' THEN
  staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
  validator:=auditar_sst.cipa_is_attendance_validator_v1(c,m,a);
  IF NOT staff AND NOT validator THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('memberName',r->>'member_name','role',r->>'member_role','signed',q.member_id IS NOT NULL,'signedAt',q.signed_at) ORDER BY r->>'member_name',r->>'member_id'),'[]'::jsonb) INTO signatures
  FROM jsonb_array_elements(v.attendance_snapshot->'recorded') r
  LEFT JOIN auditar_sst.cipa_minutes_signatures_v1 q ON q.company_id=c AND q.meeting_id=m AND q.minutes_revision=v.revision AND q.member_id=(r->>'member_id')::uuid AND q.document_fingerprint=h
  WHERE r->>'status'='present';
  RETURN jsonb_build_object('ok',true,'meetingId',m,'revision',v.revision,'participants',signatures,'certifiedSignature',false);
 END IF;
 l:=auditar_sst.cipa_member_scope();
 IF l.company_id<>c OR pub->>'mandateId' IS DISTINCT FROM l.mandate_id::text OR NOT auditar_sst.cipa_minutes_shared_for_v1(c,m,a) THEN RAISE EXCEPTION 'shared minutes required' USING ERRCODE='42501'; END IF;
 SELECT r->>'member_name' INTO nm FROM jsonb_array_elements(v.attendance_snapshot->'recorded') r WHERE r->>'member_id'=l.id::text AND r->>'status'='present';
 eligible:=FOUND;
 SELECT * INTO s FROM auditar_sst.cipa_minutes_signatures_v1 WHERE company_id=c AND meeting_id=m AND minutes_revision=v.revision AND member_id=l.id;
 IF mode='sign' THEN
  IF NOT eligible THEN RAISE EXCEPTION 'present participant required' USING ERRCODE='42501'; END IF;
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['revision','documentFingerprint','declarationVersion','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'revision') IS DISTINCT FROM 'number' OR coalesce(p->>'revision','') !~ '^[0-9]{1,16}$' OR (p->>'revision')::bigint<>v.revision OR p->>'documentFingerprint' IS DISTINCT FROM h OR p->>'declarationVersion' IS DISTINCT FROM 'cipa-minutes-agreement-v1' THEN RAISE EXCEPTION 'review current minutes' USING ERRCODE='23514'; END IF;
  receipt:=auditar_sst.cipa_minutes_receipt_v1(c,m,'read');
  IF receipt->'acknowledged' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'read acknowledgement required' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_minutes_signatures_v1(company_id,meeting_id,minutes_revision,member_id,actor_id,signer_name,document_fingerprint,declaration_version)
  VALUES(c,m,v.revision,l.id,a,nm,h,'cipa-minutes-agreement-v1') ON CONFLICT DO NOTHING;
  SELECT * INTO s FROM auditar_sst.cipa_minutes_signatures_v1 WHERE company_id=c AND meeting_id=m AND minutes_revision=v.revision AND member_id=l.id;
 END IF;
 RETURN jsonb_build_object('ok',true,'meetingId',m,'revision',v.revision,'documentFingerprint',h,'eligible',eligible,'signed',s.member_id IS NOT NULL,'signedAt',s.signed_at,'signerName',s.signer_name,'declarationVersion','cipa-minutes-agreement-v1','certifiedSignature',false,'method','authenticated_explicit_acceptance');
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_signature_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_minutes_signature_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;
