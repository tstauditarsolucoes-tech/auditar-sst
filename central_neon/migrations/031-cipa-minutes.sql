CREATE TABLE auditar_sst.cipa_minutes_v1(
 company_id uuid NOT NULL, meeting_id uuid NOT NULL, revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 content text NOT NULL CHECK(length(btrim(content)) BETWEEN 1 AND 20000),
 status text NOT NULL CHECK(status IN ('draft','validated')),
 attendance_snapshot jsonb, attendance_fingerprint text,
 author_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 author_name text NOT NULL, recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,meeting_id,revision),
 FOREIGN KEY(company_id,meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id,id),
 CHECK((status='draft' AND attendance_snapshot IS NULL AND attendance_fingerprint IS NULL) OR
 (status='validated' AND attendance_snapshot IS NOT NULL AND attendance_fingerprint ~ '^[a-f0-9]{64}$'))
);

ALTER TABLE auditar_sst.cipa_minutes_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_minutes_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_minutes_v1(c uuid,m uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); mt auditar_sst.cipa_meetings_v1%ROWTYPE; old auditar_sst.cipa_minutes_v1%ROWTYPE; saved auditar_sst.cipa_minutes_v1%ROWTYPE; validator boolean; staff boolean; roster jsonb; recorded jsonb; snapshot jsonb; hash text; complete boolean; own_present boolean; b bigint; body text; nm text;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('save','validate') THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 validator:=auditar_sst.cipa_is_attendance_validator_v1(c,m,a);
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT validator AND (mode IS DISTINCT FROM 'read' OR NOT staff) THEN RAISE EXCEPTION 'designated member required' USING ERRCODE='42501'; END IF;
 SELECT * INTO mt FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'meeting unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_minutes_v1 WHERE company_id=c AND meeting_id=m ORDER BY revision DESC LIMIT 1;
 IF old.status='validated' THEN
  snapshot:=old.attendance_snapshot; hash:=old.attendance_fingerprint; complete:=true; own_present:=false;
 ELSE
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.member_id),'[]'::jsonb) INTO roster FROM (
   SELECT l.id AS member_id,i.display_name AS member_name,l.cipa_role AS member_role
   FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id
   WHERE l.company_id=c AND l.mandate_id=mt.mandate_id AND l.active AND (mt.starts_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on
   ORDER BY l.id LIMIT 201
  ) x;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.member_id),'[]'::jsonb) INTO recorded FROM (
   SELECT member_id,member_name,member_role,status,participation,note,revision,checked_at,checked_by
   FROM auditar_sst.cipa_attendance_v1 WHERE company_id=c AND meeting_id=m ORDER BY member_id LIMIT 201
  ) x;
  IF jsonb_array_length(roster)>200 OR jsonb_array_length(recorded)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  complete:=jsonb_array_length(roster)>0 AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(roster) r WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(recorded) v WHERE v->>'member_id'=r->>'member_id'));
  own_present:=EXISTS(SELECT 1 FROM auditar_sst.cipa_attendance_v1 t JOIN auditar_sst.cipa_member_links l ON l.company_id=t.company_id AND l.mandate_id=t.mandate_id AND l.id=t.member_id WHERE t.company_id=c AND t.meeting_id=m AND l.identity_id=a AND t.status='present');
  snapshot:=jsonb_build_object('meeting',to_jsonb(mt)-ARRAY['company_id','updated_by','updated_at','meet_url'],'roster',roster,'recorded',recorded);
  hash:=encode(sha256(convert_to(snapshot::text,'UTF8')),'hex');
 END IF;
 IF mode='read' THEN RETURN jsonb_build_object('ok',true,'meetingId',m,'revision',coalesce(old.revision,0),'item',CASE WHEN old.revision IS NULL THEN NULL ELSE to_jsonb(old)-ARRAY['company_id','author_id','attendance_snapshot'] END,'attendance',snapshot,'attendanceFingerprint',hash,'attendanceComplete',complete,'canValidate',validator AND own_present AND complete AND mt.status='held' AND old.status IS DISTINCT FROM 'validated','certifiedSignature',false); END IF;
 IF mode NOT IN ('save','validate') OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid minutes' USING ERRCODE='22023'; END IF;
 IF mt.status<>'held' OR mt.ends_at>clock_timestamp() THEN RAISE EXCEPTION 'meeting not held' USING ERRCODE='23514'; END IF;
 IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 IF b>9007199254740990 THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  IF (p-ARRAY['baseVersion','content'])<>'{}'::jsonb OR jsonb_typeof(p->'content') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid content' USING ERRCODE='22023'; END IF;
  body:=p->>'content';
  IF length(btrim(body)) NOT BETWEEN 1 AND 20000 THEN RAISE EXCEPTION 'invalid content' USING ERRCODE='22023'; END IF;
  IF old.status='draft' AND old.content=body THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','author_id','attendance_snapshot']); END IF;
 ELSE
  IF (p-ARRAY['baseVersion','attendanceFingerprint','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR coalesce(p->>'attendanceFingerprint','') !~ '^[a-f0-9]{64}$' THEN RAISE EXCEPTION 'explicit confirmation required' USING ERRCODE='22023'; END IF;
  IF old.status='validated' AND old.revision=b+1 AND old.attendance_fingerprint=p->>'attendanceFingerprint' THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','author_id','attendance_snapshot']); END IF;
  IF old.status IS DISTINCT FROM 'draft' OR NOT complete OR NOT own_present OR hash IS DISTINCT FROM p->>'attendanceFingerprint' THEN RAISE EXCEPTION 'minutes review required' USING ERRCODE='23514'; END IF;
  body:=old.content;
 END IF;
 IF old.status='validated' OR b<>coalesce(old.revision,0) OR b>=100 THEN RAISE EXCEPTION 'minutes conflict' USING ERRCODE='23514'; END IF;
 SELECT display_name INTO nm FROM auditar_sst.identities WHERE id=a;
 INSERT INTO auditar_sst.cipa_minutes_v1(company_id,meeting_id,revision,content,status,attendance_snapshot,attendance_fingerprint,author_id,author_name)
 VALUES(c,m,b+1,body,CASE WHEN mode='validate' THEN 'validated' ELSE 'draft' END,CASE WHEN mode='validate' THEN snapshot ELSE NULL END,CASE WHEN mode='validate' THEN hash ELSE NULL END,a,nm) RETURNING * INTO saved;
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','author_id','attendance_snapshot']);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_minutes_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_attendance_v1(c uuid, m uuid, mode text, member uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); meeting auditar_sst.cipa_meetings_v1%ROWTYPE; old auditar_sst.cipa_attendance_v1%ROWTYPE; saved auditar_sst.cipa_attendance_v1%ROWTYPE; roster jsonb; recorded jsonb; day_on date; b bigint; st text; part text; nt text; nm text; rl text; existed boolean;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='save' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 SELECT * INTO meeting FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'meeting unavailable' USING ERRCODE='42501'; END IF;
 day_on:=(meeting.starts_at AT TIME ZONE 'America/Fortaleza')::date;
 IF mode='save' THEN
  IF NOT auditar_sst.cipa_is_attendance_validator_v1(c,m,a) THEN RAISE EXCEPTION 'designated member required' USING ERRCODE='42501'; END IF;
 ELSIF NOT auditar_sst.cipa_is_attendance_validator_v1(c,m,a) AND NOT (coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.id),'[]'::jsonb) INTO roster FROM (
   SELECT l.id,i.display_name AS name,l.cipa_role AS role FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id
   WHERE l.company_id=c AND l.mandate_id=meeting.mandate_id AND l.active AND day_on BETWEEN l.starts_on AND l.ends_on ORDER BY i.display_name,l.id LIMIT 201
  ) x;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.member_name,x.member_id),'[]'::jsonb) INTO recorded FROM (
   SELECT member_id,member_name,member_role,status,participation,note,revision,checked_at,checked_by FROM auditar_sst.cipa_attendance_v1 WHERE company_id=c AND meeting_id=m ORDER BY member_name,member_id LIMIT 201
  ) x;
  IF jsonb_array_length(roster)>200 OR jsonb_array_length(recorded)>200 THEN RAISE EXCEPTION 'roster exceeds pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'meetingId',m,'mandateId',meeting.mandate_id,'meetingStatus',meeting.status,'roster',roster,'recorded',recorded,'automaticAttendance',false,'canValidate',auditar_sst.cipa_is_attendance_validator_v1(c,m,a),'validatorMemberId',(SELECT member_id FROM auditar_sst.cipa_attendance_validators_v1 WHERE company_id=c AND meeting_id=m));
 END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.cipa_minutes_v1 WHERE company_id=c AND meeting_id=m AND status='validated') THEN RAISE EXCEPTION 'attendance locked by minutes' USING ERRCODE='23514'; END IF;
 IF mode IS DISTINCT FROM 'save' OR member IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid attendance' USING ERRCODE='22023'; END IF;
 IF (p-ARRAY['baseVersion','status','participation','note'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid attendance fields' USING ERRCODE='22023'; END IF;
 IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 st:=p->>'status'; part:=p->>'participation'; nt:=btrim(coalesce(p->>'note',''));
 IF b>9007199254740990 OR st IS NULL OR st NOT IN ('present','absent','justified') OR part IS NULL OR part NOT IN ('in_person','online','none') OR length(nt)>1000 THEN RAISE EXCEPTION 'invalid attendance' USING ERRCODE='22023'; END IF;
 IF (st='present' AND part='none') OR (st<>'present' AND part<>'none') OR (st='justified' AND nt='') THEN RAISE EXCEPTION 'invalid attendance state' USING ERRCODE='22023'; END IF;
 IF (part='online' AND meeting.format='in_person') OR (part='in_person' AND meeting.format='online') THEN RAISE EXCEPTION 'invalid participation' USING ERRCODE='22023'; END IF;
 IF meeting.status<>'held' OR meeting.ends_at>clock_timestamp() THEN RAISE EXCEPTION 'meeting not held' USING ERRCODE='23514'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_attendance_v1 WHERE company_id=c AND meeting_id=m AND member_id=member;
 existed:=FOUND;
 IF existed THEN
  IF old.status=st AND old.participation=part AND old.note=nt THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','checked_by']); END IF;
  IF old.revision<>b THEN RAISE EXCEPTION 'attendance conflict' USING ERRCODE='23514'; END IF;
  nm:=old.member_name; rl:=old.member_role;
 ELSE
  IF b<>0 THEN RAISE EXCEPTION 'attendance conflict' USING ERRCODE='23514'; END IF;
  SELECT i.display_name,l.cipa_role INTO nm,rl FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id WHERE l.id=member AND l.company_id=c AND l.mandate_id=meeting.mandate_id AND l.active AND day_on BETWEEN l.starts_on AND l.ends_on;
  IF NOT FOUND THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='42501'; END IF;
  IF (SELECT count(*) FROM auditar_sst.cipa_attendance_v1 WHERE company_id=c AND meeting_id=m)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 END IF;
 INSERT INTO auditar_sst.cipa_attendance_v1(company_id,meeting_id,mandate_id,member_id,member_name,member_role,status,participation,note,revision,checked_by) VALUES(c,m,meeting.mandate_id,member,nm,rl,st,part,nt,b+1,a)
 ON CONFLICT(company_id,meeting_id,member_id) DO UPDATE SET status=excluded.status,participation=excluded.participation,note=excluded.note,revision=excluded.revision,checked_by=a,checked_at=now() RETURNING * INTO saved;
 INSERT INTO auditar_sst.cipa_attendance_audit_v1(company_id,actor_id,event_type,meeting_id,metadata) VALUES(c,a,'cipa_attendance_checked',m,jsonb_build_object('memberId',member,'status',st,'revision',saved.revision,'source','designated_member'));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','checked_by']);
END $function$;
