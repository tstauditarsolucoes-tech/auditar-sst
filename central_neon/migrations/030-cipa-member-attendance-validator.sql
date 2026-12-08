CREATE TABLE auditar_sst.cipa_attendance_validators_v1(
 company_id uuid NOT NULL, meeting_id uuid NOT NULL, mandate_id uuid NOT NULL, member_id uuid NOT NULL,
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 assigned_by uuid NOT NULL REFERENCES auditar_sst.identities(id), assigned_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,meeting_id),
 FOREIGN KEY(company_id,meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id,id),
 FOREIGN KEY(company_id,mandate_id,member_id) REFERENCES auditar_sst.cipa_member_links(company_id,mandate_id,id)
);

ALTER TABLE auditar_sst.cipa_attendance_validators_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_attendance_validators_v1 FROM PUBLIC,auditar_sst_api;

CREATE TABLE auditar_sst.cipa_attendance_audit_v1(
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, company_id uuid NOT NULL, meeting_id uuid NOT NULL,
 actor_id uuid NOT NULL REFERENCES auditar_sst.identities(id),
 event_type text NOT NULL CHECK(event_type IN ('cipa_attendance_checked','cipa_meeting_confirmed_by_member','cipa_attendance_validator_assigned')),
 metadata jsonb NOT NULL, created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(company_id,meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id,id)
);

ALTER TABLE auditar_sst.cipa_attendance_audit_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_attendance_audit_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_is_attendance_validator_v1(c uuid, m uuid, a uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
 SELECT EXISTS(
 SELECT 1 FROM auditar_sst.cipa_attendance_validators_v1 v
 JOIN auditar_sst.cipa_meetings_v1 mt ON mt.company_id=v.company_id AND mt.id=v.meeting_id AND mt.mandate_id=v.mandate_id
 JOIN auditar_sst.cipa_member_links l ON l.company_id=v.company_id AND l.mandate_id=v.mandate_id AND l.id=v.member_id
 JOIN auditar_sst.identities i ON i.id=l.identity_id AND i.active
 JOIN auditar_sst.companies co ON co.id=v.company_id AND co.active
 WHERE v.company_id=c AND v.meeting_id=m AND l.identity_id=a AND l.active
 AND (mt.starts_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on
 AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on
 )
$function$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_is_attendance_validator_v1(uuid,uuid,uuid) FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_attendance_validator_v1(c uuid, m uuid, mode text, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); mt auditar_sst.cipa_meetings_v1%ROWTYPE; v auditar_sst.cipa_attendance_validators_v1%ROWTYPE; member uuid; b bigint; staff boolean; present_row boolean;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('assign','confirm_held') THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 SELECT * INTO mt FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'meeting unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO v FROM auditar_sst.cipa_attendance_validators_v1 WHERE company_id=c AND meeting_id=m;
 present_row:=FOUND;
 IF mode='read' THEN
  IF NOT staff AND NOT auditar_sst.cipa_is_attendance_validator_v1(c,m,a) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('ok',true,'meetingId',m,'memberId',v.member_id,'revision',coalesce(v.revision,0),'canValidate',auditar_sst.cipa_is_attendance_validator_v1(c,m,a),'meetingStatus',mt.status);
 END IF;
 IF mode='confirm_held' THEN
  IF NOT auditar_sst.cipa_is_attendance_validator_v1(c,m,a) THEN RAISE EXCEPTION 'designated member required' USING ERRCODE='42501'; END IF;
  IF p IS DISTINCT FROM '{"confirmed":true}'::jsonb THEN RAISE EXCEPTION 'explicit confirmation required' USING ERRCODE='22023'; END IF;
  IF mt.status='held' THEN RETURN jsonb_build_object('ok',true,'meetingId',m,'status','held','revision',mt.revision); END IF;
  IF mt.status<>'scheduled' OR mt.ends_at>clock_timestamp() OR NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_mandates_v1 md WHERE md.company_id=c AND md.id=mt.mandate_id AND md.status='active') THEN RAISE EXCEPTION 'meeting cannot be confirmed' USING ERRCODE='23514'; END IF;
  UPDATE auditar_sst.cipa_meetings_v1 SET status='held',revision=revision+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=m RETURNING * INTO mt;
  INSERT INTO auditar_sst.cipa_attendance_audit_v1(company_id,actor_id,event_type,meeting_id,metadata) VALUES(c,a,'cipa_meeting_confirmed_by_member',m,jsonb_build_object('memberId',v.member_id,'revision',mt.revision));
  RETURN jsonb_build_object('ok',true,'meetingId',m,'status','held','revision',mt.revision);
 END IF;
 IF mode IS DISTINCT FROM 'assign' OR NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['memberId','baseVersion'])<>'{}'::jsonb OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid assignment' USING ERRCODE='22023'; END IF;
 member:=(p->>'memberId')::uuid; b:=(p->>'baseVersion')::bigint;
 IF member IS NULL OR b>9007199254740990 THEN RAISE EXCEPTION 'invalid assignment' USING ERRCODE='22023'; END IF;
 IF mt.status='cancelled' THEN RAISE EXCEPTION 'cancelled meeting' USING ERRCODE='23514'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id AND i.active WHERE l.company_id=c AND l.mandate_id=mt.mandate_id AND l.id=member AND l.active AND (mt.starts_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on) THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='42501'; END IF;
 IF present_row AND v.member_id=member THEN RETURN jsonb_build_object('ok',true,'meetingId',m,'memberId',member,'revision',v.revision); END IF;
 IF b<>coalesce(v.revision,0) THEN RAISE EXCEPTION 'assignment conflict' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.cipa_attendance_validators_v1(company_id,meeting_id,mandate_id,member_id,revision,assigned_by) VALUES(c,m,mt.mandate_id,member,b+1,a)
 ON CONFLICT(company_id,meeting_id) DO UPDATE SET member_id=excluded.member_id,revision=excluded.revision,assigned_by=a,assigned_at=now() RETURNING * INTO v;
 INSERT INTO auditar_sst.cipa_attendance_audit_v1(company_id,actor_id,event_type,meeting_id,metadata) VALUES(c,a,'cipa_attendance_validator_assigned',m,jsonb_build_object('memberId',member,'revision',v.revision));
 RETURN jsonb_build_object('ok',true,'meetingId',m,'memberId',member,'revision',v.revision);
END $function$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_attendance_validator_v1(uuid,uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_attendance_validator_v1(uuid,uuid,text,jsonb) TO auditar_sst_api;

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
