CREATE OR REPLACE FUNCTION auditar_sst.cipa_minutes_export_v1(c uuid,m uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE p jsonb; v auditar_sst.cipa_minutes_v1%ROWTYPE; h text; sig jsonb;
BEGIN
 p:=auditar_sst.cipa_minutes_publication_v1(c,m,'read');
 SELECT * INTO v FROM auditar_sst.cipa_minutes_v1 WHERE company_id=c AND meeting_id=m AND revision=(p->>'revision')::bigint AND status='validated';
 IF NOT FOUND THEN RAISE EXCEPTION 'validated minutes required' USING ERRCODE='23514'; END IF;
 h:=encode(sha256(convert_to(jsonb_build_object('companyId',c,'meetingId',m,'revision',v.revision,'content',v.content,'attendanceFingerprint',v.attendance_fingerprint)::text,'UTF8')),'hex');
 SELECT coalesce(jsonb_agg(jsonb_build_object('memberName',r->>'member_name','role',r->>'member_role','signed',s.member_id IS NOT NULL,'signedAt',s.signed_at) ORDER BY r->>'member_name',r->>'member_id'),'[]'::jsonb) INTO sig
 FROM jsonb_array_elements(v.attendance_snapshot->'recorded') r
 LEFT JOIN auditar_sst.cipa_minutes_signatures_v1 s ON s.company_id=c AND s.meeting_id=m AND s.minutes_revision=v.revision AND s.member_id=(r->>'member_id')::uuid AND s.document_fingerprint=h
 WHERE r->>'status'='present';
 RETURN p||jsonb_build_object('signatures',sig,'documentFingerprint',h,'exportedAt',statement_timestamp(),'signatureMethod','authenticated_explicit_acceptance');
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_export_v1(uuid,uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_minutes_export_v1(uuid,uuid) TO auditar_sst_api;
