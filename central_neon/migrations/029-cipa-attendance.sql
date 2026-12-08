CREATE TABLE auditar_sst.cipa_attendance_v1(
 company_id uuid NOT NULL, meeting_id uuid NOT NULL, mandate_id uuid NOT NULL, member_id uuid NOT NULL,
 member_name text NOT NULL, member_role text NOT NULL,
 status text NOT NULL CHECK(status IN ('present','absent','justified')),
 participation text NOT NULL CHECK(participation IN ('in_person','online','none')),
 note text NOT NULL DEFAULT '' CHECK(length(note)<=1000),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 checked_by uuid NOT NULL REFERENCES auditar_sst.identities(id), checked_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,meeting_id,member_id),
 FOREIGN KEY(company_id,meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id,id),
 FOREIGN KEY(company_id,mandate_id,member_id) REFERENCES auditar_sst.cipa_member_links(company_id,mandate_id,id),
 CHECK((status='present' AND participation<>'none') OR (status<>'present' AND participation='none')),
 CHECK(status<>'justified' OR length(btrim(note))>0)
);

ALTER TABLE auditar_sst.cipa_attendance_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.cipa_attendance_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_attendance_v1(c uuid,m uuid,mode text,member uuid DEFAULT NULL,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); meeting auditar_sst.cipa_meetings_v1%ROWTYPE; old auditar_sst.cipa_attendance_v1%ROWTYPE; saved auditar_sst.cipa_attendance_v1%ROWTYPE; roster jsonb; recorded jsonb; day_on date; b bigint; st text; part text; nt text; nm text; rl text; existed boolean;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO meeting FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'meeting unavailable' USING ERRCODE='42501'; END IF;
 day_on:=(meeting.starts_at AT TIME ZONE 'America/Fortaleza')::date;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.id),'[]'::jsonb) INTO roster FROM (
   SELECT l.id,i.display_name AS name,l.cipa_role AS role FROM auditar_sst.cipa_member_links l JOIN auditar_sst.identities i ON i.id=l.identity_id
   WHERE l.company_id=c AND l.mandate_id=meeting.mandate_id AND l.active AND day_on BETWEEN l.starts_on AND l.ends_on ORDER BY i.display_name,l.id LIMIT 201
  ) x;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.member_name,x.member_id),'[]'::jsonb) INTO recorded FROM (
   SELECT member_id,member_name,member_role,status,participation,note,revision,checked_at FROM auditar_sst.cipa_attendance_v1 WHERE company_id=c AND meeting_id=m ORDER BY member_name,member_id LIMIT 201
  ) x;
  IF jsonb_array_length(roster)>200 OR jsonb_array_length(recorded)>200 THEN RAISE EXCEPTION 'roster exceeds pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'meetingId',m,'mandateId',meeting.mandate_id,'meetingStatus',meeting.status,'roster',roster,'recorded',recorded,'automaticAttendance',false);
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
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'cipa_attendance_checked','cipa_meeting',m,jsonb_build_object('memberId',member,'status',st,'revision',saved.revision,'source','manual'));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','checked_by']);
END $$;

REVOKE ALL ON FUNCTION auditar_sst.cipa_attendance_v1(uuid,uuid,text,uuid,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.cipa_attendance_v1(uuid,uuid,text,uuid,jsonb) TO auditar_sst_api;
