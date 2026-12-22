-- Auditar SST: schema-only installation from verified QA metadata, 22/12/2026.
-- Run on an empty application database with provisioned Neon Auth, in one transaction.
-- No user accounts, operational rows, migration archives, credentials, or old sequences copied.
BEGIN;
SET LOCAL check_function_bodies = off;
DO $guard$ BEGIN IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname='auditar_sst') OR EXISTS (SELECT 1 FROM neon_auth."user") OR EXISTS (SELECT 1 FROM pg_roles WHERE rolname IN ('auditar_sst_api','auditar_sst_native_login','auditar_panel_mail_worker')) THEN RAISE EXCEPTION 'clean initialization target not empty'; END IF; END $guard$;
CREATE ROLE auditar_sst_api NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE INHERIT NOBYPASSRLS;
CREATE ROLE auditar_sst_native_login LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS PASSWORD NULL;
CREATE ROLE auditar_panel_mail_worker NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS;
GRANT auditar_sst_api TO auditar_sst_native_login WITH INHERIT FALSE, SET TRUE;
-- Name: auditar_sst; Type: SCHEMA; Schema: -; Owner: neondb_owner
--

CREATE SCHEMA auditar_sst;


ALTER SCHEMA auditar_sst OWNER TO neondb_owner;

--

-- Name: account_status(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.account_status() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT coalesce((SELECT jsonb_build_object('registered',true,'active',i.active,'name',i.display_name,'role',l.legacy_role,'allCompanies',coalesce(l.all_companies,false),'permissions',coalesce(l.permissions,'{}'::jsonb)) FROM auditar_sst.identities i LEFT JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id WHERE i.auth_subject=nullif(current_setting('auditar.subject',true),'')),jsonb_build_object('registered',false,'active',false)) $$;


ALTER FUNCTION auditar_sst.account_status() OWNER TO neondb_owner;

--

-- Name: actor_id(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.actor_id() RETURNS uuid
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT id FROM auditar_sst.identities WHERE auth_subject=nullif(current_setting('auditar.subject',true),'') AND active $$;


ALTER FUNCTION auditar_sst.actor_id() OWNER TO neondb_owner;

--

-- Name: admin_overview(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.admin_overview() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
BEGIN
IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND legacy_role='admin' AND legacy_active AND all_companies) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
RETURN jsonb_build_object('users',(SELECT count(*) FROM auditar_sst.identities),'activeUsers',(SELECT count(*) FROM auditar_sst.identities WHERE active),'companies',(SELECT count(*) FROM auditar_sst.companies),'pendingCorrections',(SELECT count(*) FROM auditar_sst.corrections WHERE status='pending'),'inspections',(SELECT count(*) FROM auditar_sst.inspections WHERE status<>'archived'),'verifiedDocuments',(SELECT count(*) FROM auditar_sst.documents WHERE status='verified'),'syncRecords',(SELECT count(*) FROM auditar_sst.device_records WHERE NOT deleted)); END $$;


ALTER FUNCTION auditar_sst.admin_overview() OWNER TO neondb_owner;

--

-- Name: admin_users(integer, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.admin_users(p_limit integer, p_offset integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
BEGIN
IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND legacy_role='admin' AND legacy_active AND all_companies) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid page' USING ERRCODE='22023'; END IF;
RETURN (SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) FROM (SELECT i.id,i.display_name AS name,i.active,l.legacy_role AS role,l.all_companies,coalesce(l.legacy_active,false) AS legacy_active FROM auditar_sst.identities i LEFT JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id ORDER BY i.display_name,i.id LIMIT p_limit OFFSET p_offset)x); END $$;


ALTER FUNCTION auditar_sst.admin_users(p_limit integer, p_offset integer) OWNER TO neondb_owner;

--

-- Name: agenda_operate(jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.agenda_operate(p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text; op text:=coalesce(p->>'operation','list'); c uuid; tech uuid; t auditar_sst.operational_tasks%ROWTYPE; title_value text; desc_value text; scheduled timestamptz; due timestamptz; req text; next_status text; reason text; result jsonb; n bigint;
BEGIN
SELECT legacy_role INTO r FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role IN ('admin','tecnico');
IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF coalesce(p->>'companyId','')<>'' THEN c:=(p->>'companyId')::uuid; IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF; END IF;
IF op='list' THEN
SELECT count(*) INTO n FROM auditar_sst.operational_tasks x WHERE (c IS NULL OR x.company_id=c) AND (r='admin' OR x.technician_id=a) AND auditar_sst.staff_access(a,x.company_id);
SELECT coalesce(jsonb_agg(auditar_sst.agenda_task_json(x) ORDER BY x.scheduled_at,x.id),'[]') INTO result FROM (SELECT * FROM auditar_sst.operational_tasks x WHERE (c IS NULL OR x.company_id=c) AND (r='admin' OR x.technician_id=a) AND auditar_sst.staff_access(a,x.company_id) ORDER BY x.scheduled_at,x.id LIMIT 300)x;
RETURN jsonb_build_object('ok',true,'tasks',result,'truncated',n>300,'generatedAt',now());
ELSIF op='create' THEN
IF r<>'admin' OR c IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
tech:=(p->>'technicianId')::uuid; title_value:=btrim(coalesce(p->>'title','')); desc_value:=btrim(coalesce(p->>'description','')); req:=coalesce(p->>'requestId','');
IF length(title_value) NOT BETWEEN 4 AND 140 OR length(desc_value)>1800 OR req !~ '^[A-Za-z0-9_-]{8,120}$' OR coalesce(p->>'scheduledAt','') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,3})?)?(Z|[+-]\d{2}:\d{2})$' OR (coalesce(p->>'dueAt','')<>'' AND (p->>'dueAt') !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,3})?)?(Z|[+-]\d{2}:\d{2})$') THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
scheduled:=(p->>'scheduledAt')::timestamptz; due:=nullif(p->>'dueAt','')::timestamptz;
IF due<scheduled OR NOT auditar_sst.staff_access(tech,c) OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=tech AND legacy_role='tecnico') THEN RAISE EXCEPTION 'invalid technician or date' USING ERRCODE='22023'; END IF;
PERFORM 1 FROM auditar_sst.identities WHERE id=a FOR UPDATE;
SELECT * INTO t FROM auditar_sst.operational_tasks WHERE created_by=a AND request_id=req;
IF FOUND THEN IF (t.company_id,t.technician_id,t.title,t.description,t.scheduled_at,t.due_at) IS DISTINCT FROM (c,tech,title_value,desc_value,scheduled,due) THEN RAISE EXCEPTION 'idempotency conflict' USING ERRCODE='23505'; END IF; RETURN jsonb_build_object('ok',true,'task',auditar_sst.agenda_task_json(t),'idempotent',true); END IF;
INSERT INTO auditar_sst.operational_tasks(company_id,technician_id,title,description,scheduled_at,due_at,created_by,request_id) VALUES(c,tech,title_value,desc_value,scheduled,due,a,req) RETURNING * INTO t;
INSERT INTO auditar_sst.operational_task_events(task_id,actor_id,action,to_status) VALUES(t.id,a,'create','planned');
RETURN jsonb_build_object('ok',true,'task',auditar_sst.agenda_task_json(t));
ELSIF op='status' THEN
SELECT * INTO t FROM auditar_sst.operational_tasks WHERE id=(p->>'taskId')::uuid FOR UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
IF NOT auditar_sst.staff_access(a,t.company_id) OR (r<>'admin' AND t.technician_id<>a) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
next_status:=coalesce(p->>'status',''); reason:=btrim(coalesce(p->>'reason',''));
IF length(reason)>500 OR (next_status IN ('blocked','done') AND length(reason)<5) OR (next_status='cancelled' AND r<>'admin') OR NOT ((t.status='planned' AND next_status IN ('in_progress','blocked','done','cancelled')) OR (t.status='in_progress' AND next_status IN ('blocked','done','cancelled')) OR (t.status='blocked' AND next_status IN ('in_progress','done','cancelled'))) THEN RAISE EXCEPTION 'invalid transition' USING ERRCODE='22023'; END IF;
INSERT INTO auditar_sst.operational_task_events(task_id,actor_id,action,from_status,to_status,note) VALUES(t.id,a,'status',t.status,next_status,reason);
UPDATE auditar_sst.operational_tasks SET status=next_status,last_reason=reason,updated_at=now() WHERE id=t.id RETURNING * INTO t;
RETURN jsonb_build_object('ok',true,'task',auditar_sst.agenda_task_json(t));
END IF; RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023'; END $_$;


ALTER FUNCTION auditar_sst.agenda_operate(p jsonb) OWNER TO neondb_owner;


-- Name: operational_tasks; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.operational_tasks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    technician_id uuid NOT NULL,
    title text NOT NULL,
    description text NOT NULL,
    scheduled_at timestamp with time zone NOT NULL,
    due_at timestamp with time zone,
    status text DEFAULT 'planned'::text NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    last_reason text DEFAULT ''::text NOT NULL,
    request_id text NOT NULL,
    CONSTRAINT operational_tasks_check CHECK ((due_at >= scheduled_at)),
    CONSTRAINT operational_tasks_description_check CHECK ((length(description) <= 1800)),
    CONSTRAINT operational_tasks_request_id_check CHECK ((request_id ~ '^[A-Za-z0-9_-]{8,120}$'::text)),
    CONSTRAINT operational_tasks_status_check CHECK ((status = ANY (ARRAY['planned'::text, 'in_progress'::text, 'blocked'::text, 'done'::text, 'cancelled'::text]))),
    CONSTRAINT operational_tasks_title_check CHECK (((length(title) >= 4) AND (length(title) <= 140)))
);


ALTER TABLE auditar_sst.operational_tasks OWNER TO neondb_owner;

--

-- Name: agenda_task_json(auditar_sst.operational_tasks); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.agenda_task_json(t auditar_sst.operational_tasks) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT jsonb_build_object('id',t.id,'companyId',t.company_id,'technicianId',t.technician_id,'title',t.title,'description',t.description,'scheduledAt',t.scheduled_at,'dueAt',coalesce(t.due_at::text,''),'status',t.status,'createdBy',t.created_by,'createdAt',t.created_at,'updatedAt',t.updated_at,'lastReason',t.last_reason) $$;


ALTER FUNCTION auditar_sst.agenda_task_json(t auditar_sst.operational_tasks) OWNER TO neondb_owner;

--

-- Name: business_catalog(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.business_catalog() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); gs jsonb; us jsonb; profile jsonb;
BEGIN SELECT jsonb_build_object('id',a,'name',display_name,'role','admin','groupId','','unitId','') INTO profile FROM auditar_sst.identities WHERE id=a;
SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'notes',notes,'showCipa',show_cipa) ORDER BY name,id),'[]') INTO gs FROM auditar_sst.business_groups WHERE active;
SELECT coalesce(jsonb_agg(details||jsonb_build_object('id',u.id,'groupId',u.group_id,'companyId',coalesce(u.company_id::text,''),'name',u.name,'cnpj',u.cnpj,'showCipa',u.show_cipa) ORDER BY u.name,u.id),'[]') INTO us FROM auditar_sst.business_units u JOIN auditar_sst.business_groups g ON g.id=u.group_id WHERE u.active AND g.active;
RETURN jsonb_build_object('ok',true,'version','0.8.0','user',profile,'groups',gs,'units',us,'cipa','[]'::jsonb,'visits','[]'::jsonb,'actions','[]'::jsonb,'users','[]'::jsonb,'serverDate',now(),'partial',true); END $$;


ALTER FUNCTION auditar_sst.business_catalog() OWNER TO neondb_owner;

--

-- Name: can_view_finding(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.can_view_finding(p_company uuid, p_finding uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT EXISTS(SELECT 1 FROM auditar_sst.findings f WHERE f.company_id=p_company AND f.id=p_finding AND auditar_sst.can_view_inspection(p_company,f.inspection_id) AND (f.status<>'archived' OR auditar_sst.company_role(p_company) IN ('technician','auditar_admin'))) $$;


ALTER FUNCTION auditar_sst.can_view_finding(p_company uuid, p_finding uuid) OWNER TO neondb_owner;

--

-- Name: can_view_inspection(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.can_view_inspection(p_company uuid, p_inspection uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT coalesce(auditar_sst.company_role(p_company) IN ('technician','auditar_admin') OR (auditar_sst.company_role(p_company) IN ('client','company_admin') AND EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=p_company AND id=p_inspection AND status='published')),false) $$;


ALTER FUNCTION auditar_sst.can_view_inspection(p_company uuid, p_inspection uuid) OWNER TO neondb_owner;

--

-- Name: cipa_attendance_v1(uuid, uuid, text, uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_attendance_v1(c uuid, m uuid, mode text, member uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.cipa_attendance_v1(c uuid, m uuid, mode text, member uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_attendance_validator_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_attendance_validator_v1(c uuid, m uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.cipa_attendance_validator_v1(c uuid, m uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_ballot_result(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_ballot_result(p_company uuid, p_election uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_epi_staff(p_company); st text; counts jsonb; n bigint; cast_count bigint;
BEGIN
SELECT status INTO st FROM auditar_sst.cipa_ballot_elections WHERE id=p_election AND company_id=p_company;
IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT count(*) INTO n FROM auditar_sst.cipa_ballot_voters WHERE election_id=p_election;
SELECT count(*) INTO cast_count FROM auditar_sst.cipa_ballot_voters WHERE election_id=p_election AND used;
IF st='closed' THEN SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.votes DESC,x.id),'[]') INTO counts FROM (SELECT c.id,c.name,count(v.id) votes FROM auditar_sst.cipa_ballot_candidates c LEFT JOIN auditar_sst.cipa_ballot_votes v ON v.election_id=c.election_id AND v.candidate_id=c.id WHERE c.election_id=p_election GROUP BY c.id,c.name)x; ELSE counts:=NULL; END IF;
RETURN jsonb_build_object('ok',true,'status',st,'eligible',n,'participated',cast_count,'results',counts); END $$;


ALTER FUNCTION auditar_sst.cipa_ballot_result(p_company uuid, p_election uuid) OWNER TO neondb_owner;

--

-- Name: cipa_cast_ballot(uuid, text, text, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_cast_ballot(p_election uuid, p_credential text, p_identity text, p_candidate uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE e auditar_sst.cipa_ballot_elections%ROWTYPE;
BEGIN
IF p_credential IS NULL OR p_credential !~ '^[a-f0-9]{64}$' OR p_identity IS NULL OR p_identity !~ '^[a-f0-9]{64}$' OR p_candidate IS NULL THEN RETURN jsonb_build_object('ok',false,'message','Dados de votação inválidos.'); END IF;
SELECT * INTO e FROM auditar_sst.cipa_ballot_elections WHERE id=p_election FOR SHARE;
IF NOT FOUND OR e.status<>'open' OR clock_timestamp()<e.opens_at OR clock_timestamp()>=e.closes_at THEN RETURN jsonb_build_object('ok',false,'message','Votação indisponível.'); END IF;
IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_ballot_candidates WHERE election_id=p_election AND id=p_candidate) THEN RETURN jsonb_build_object('ok',false,'message','Candidato inválido.'); END IF;
UPDATE auditar_sst.cipa_ballot_voters SET used=true WHERE election_id=p_election AND credential_hash=p_credential AND identity_hash=p_identity AND NOT used;
IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'message','Credenciais inválidas ou voto já registrado.'); END IF;
INSERT INTO auditar_sst.cipa_ballot_votes(election_id,candidate_id) VALUES(p_election,p_candidate);
RETURN jsonb_build_object('ok',true,'message','Voto registrado.'); END $_$;


ALTER FUNCTION auditar_sst.cipa_cast_ballot(p_election uuid, p_credential text, p_identity text, p_candidate uuid) OWNER TO neondb_owner;

--

-- Name: cipa_correction_photos_v1(uuid, uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_correction_photos_v1(c uuid, oid uuid, rid uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; l auditar_sst.cipa_member_links%ROWTYPE; o auditar_sst.cipa_member_observations%ROWTYPE; e auditar_sst.cipa_correction_reports_v1%ROWTYPE; existing jsonb; photo jsonb; k text; mt text; raw bytea; hs text; old auditar_sst.cipa_correction_photos_v1%ROWTYPE; hashes text[]:='{}';
BEGIN
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('list','get','save') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='save' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT staff OR mode='save' THEN
  l:=auditar_sst.cipa_member_scope();
  IF l.company_id<>c THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO o FROM auditar_sst.cipa_member_observations WHERE company_id=c AND id=oid AND EXISTS(SELECT 1 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=c AND s.observation_id=oid) FOR UPDATE;
 IF NOT FOUND OR ((NOT staff OR mode='save') AND (o.member_id<>l.id OR o.mandate_id<>l.mandate_id)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO e FROM auditar_sst.cipa_correction_reports_v1 WHERE company_id=c AND observation_id=oid AND id=rid AND member_id=o.member_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('phase',phase,'mime',mime,'sha256',sha256,'bytes',octet_length(data),'uploadedAt',uploaded_at) ORDER BY phase),'[]'::jsonb) INTO existing FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c AND report_id=rid;
  RETURN jsonb_build_object('ok',true,'reportId',rid,'reviewId',e.review_id,'photos',existing,'canUpload',NOT staff AND o.status='Orientado' AND o.review_id=e.review_id AND jsonb_array_length(existing)=0);
 END IF;
 IF mode='get' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['phase'])<>'{}'::jsonb OR coalesce(p->>'phase','') NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid photo phase' USING ERRCODE='22023'; END IF;
  SELECT * INTO old FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c AND report_id=rid AND phase=p->>'phase';
  IF NOT FOUND THEN RAISE EXCEPTION 'photo unavailable' USING ERRCODE='P0002'; END IF;
  RETURN jsonb_build_object('ok',true,'reportId',rid,'phase',old.phase,'mime',old.mime,'sha256',old.sha256,'base64',replace(encode(old.data,'base64'),E'\n',''));
 END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['before','after','confirmedPrivacyReview'])<>'{}'::jsonb OR p->'confirmedPrivacyReview' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'privacy review required' USING ERRCODE='22023'; END IF;
 IF o.status<>'Orientado' OR o.review_id IS DISTINCT FROM e.review_id OR NOT o.feedback_read THEN RAISE EXCEPTION 'current correction required' USING ERRCODE='23514'; END IF;
 FOREACH k IN ARRAY ARRAY['before','after'] LOOP
  photo:=p->k;mt:=photo->>'mime';
  IF jsonb_typeof(photo) IS DISTINCT FROM 'object' OR (photo-ARRAY['mime','base64'])<>'{}'::jsonb OR mt IS NULL OR mt NOT IN ('image/jpeg','image/png') OR jsonb_typeof(photo->'base64') IS DISTINCT FROM 'string' OR length(photo->>'base64') NOT BETWEEN 24 AND 1398104 OR (photo->>'base64') !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid image' USING ERRCODE='22023'; END IF;
  raw:=decode(photo->>'base64','base64');
  IF octet_length(raw) NOT BETWEEN 16 AND 1048576 OR replace(encode(raw,'base64'),E'\n','')<>photo->>'base64' OR
  (mt='image/png' AND (substring(raw from 1 for 8)<>decode('89504e470d0a1a0a','hex') OR substring(raw from octet_length(raw)-11 for 12)<>decode('0000000049454e44ae426082','hex'))) OR
  (mt='image/jpeg' AND (substring(raw from 1 for 3)<>decode('ffd8ff','hex') OR substring(raw from octet_length(raw)-1 for 2)<>decode('ffd9','hex'))) THEN RAISE EXCEPTION 'invalid image bytes' USING ERRCODE='22023'; END IF;
  hs:=encode(sha256(raw),'hex');hashes:=array_append(hashes,hs);
  SELECT * INTO old FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c AND report_id=rid AND phase=k;
  IF FOUND THEN
   IF old.sha256<>hs OR old.mime<>mt THEN RAISE EXCEPTION 'immutable photo conflict' USING ERRCODE='23514'; END IF;
  ELSE
   IF (SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.cipa_correction_photos_v1 WHERE company_id=c)+octet_length(raw)>104857600 THEN RAISE EXCEPTION 'company photo limit' USING ERRCODE='23514'; END IF;
   INSERT INTO auditar_sst.cipa_correction_photos_v1(company_id,report_id,phase,mime,data,sha256,uploaded_by) VALUES(c,rid,k,mt,raw,hs,a);
  END IF;
 END LOOP;
 IF hashes[1]=hashes[2] THEN RAISE EXCEPTION 'before and after must differ' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('ok',true,'reportId',rid,'reviewId',e.review_id,'saved',2);
END $_$;


ALTER FUNCTION auditar_sst.cipa_correction_photos_v1(c uuid, oid uuid, rid uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_inspection_schedules_v1(uuid, uuid, text, uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_inspection_schedules_v1(c uuid, m uuid, mode text, sid uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; l auditar_sst.cipa_member_links%ROWTYPE; md auditar_sst.cipa_mandates_v1%ROWTYPE; old auditar_sst.cipa_inspection_schedules_v1%ROWTYPE; saved auditar_sst.cipa_inspection_schedules_v1%ROWTYPE; obs auditar_sst.cipa_member_observations%ROWTYPE; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; b bigint; member uuid; sector_in text; due date; nt text; loc text; det text; items jsonb;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS DISTINCT FROM 'list' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT staff OR mode='submit' THEN
  l:=auditar_sst.cipa_member_scope();
  IF l.company_id<>c OR l.mandate_id<>m THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.due_on,x.id),'[]'::jsonb) INTO items FROM (
   SELECT s.id,s.member_id,s.sector,s.due_on,s.note,s.status,s.observation_id,s.revision,o.status AS observation_status,
   (s.status='scheduled' AND s.due_on<today) AS overdue
   FROM auditar_sst.cipa_inspection_schedules_v1 s LEFT JOIN auditar_sst.cipa_member_observations o ON o.id=s.observation_id AND o.company_id=s.company_id AND o.mandate_id=s.mandate_id AND o.member_id=s.member_id
   WHERE s.company_id=c AND s.mandate_id=m AND (staff OR s.member_id=l.id) ORDER BY s.due_on,s.id LIMIT 201
  ) x;
  IF jsonb_array_length(items)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF sid IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mode IS NULL OR mode NOT IN ('create','cancel','submit') THEN RAISE EXCEPTION 'invalid schedule' USING ERRCODE='22023'; END IF;
 IF jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 IF b>9007199254740990 THEN RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_inspection_schedules_v1 WHERE company_id=c AND id=sid;
 IF old.id IS NOT NULL AND old.mandate_id<>m THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='create' THEN
  IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF (p-ARRAY['baseVersion','memberId','sector','dueOn','note'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  member:=(p->>'memberId')::uuid; sector_in:=p->>'sector'; nt:=btrim(coalesce(p->>'note',''));
  IF member IS NULL OR sector_in IS NULL OR sector_in NOT IN ('Panificação','Cerâmica','Construção civil','Laticínios','Logística e depósitos','Limpeza urbana','Comércio e escritórios','Organização e circulação','Máquinas e equipamentos','Incêndio e emergência','Ambiente e proteção') OR length(nt)>180 OR coalesce(p->>'dueOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'invalid schedule fields' USING ERRCODE='22023'; END IF;
  due:=(p->>'dueOn')::date;
  IF old.id IS NOT NULL THEN
   IF old.member_id=member AND old.sector=sector_in AND old.due_on=due AND old.note=nt THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514';
  END IF;
  IF b<>0 OR md.status<>'active' OR due<today OR due>today+185 OR due NOT BETWEEN md.starts_on AND md.ends_on THEN RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514'; END IF;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links ml JOIN auditar_sst.identities i ON i.id=ml.identity_id AND i.active WHERE ml.company_id=c AND ml.mandate_id=m AND ml.id=member AND ml.active AND today BETWEEN ml.starts_on AND ml.ends_on AND due BETWEEN ml.starts_on AND ml.ends_on) THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='42501'; END IF;
  IF (SELECT count(*) FROM auditar_sst.cipa_inspection_schedules_v1 WHERE company_id=c AND mandate_id=m)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_inspection_schedules_v1(company_id,mandate_id,id,member_id,sector,due_on,note,status,revision,updated_by) VALUES(c,m,sid,member,sector_in,due,nt,'scheduled',1,a) RETURNING * INTO saved;
 ELSE
  IF old.id IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF mode='cancel' THEN
   IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   IF old.status='cancelled' THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   IF old.status<>'scheduled' OR old.revision<>b THEN RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514'; END IF;
   UPDATE auditar_sst.cipa_inspection_schedules_v1 SET status='cancelled',revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=sid RETURNING * INTO saved;
  ELSE
   IF old.member_id<>l.id THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion','location','detail'])<>'{}'::jsonb OR jsonb_typeof(p->'location') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'detail') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   loc:=btrim(p->>'location');det:=btrim(p->>'detail');
   IF length(loc) NOT BETWEEN 2 AND 120 OR length(det) NOT BETWEEN 8 AND 1200 THEN RAISE EXCEPTION 'invalid report' USING ERRCODE='22023'; END IF;
   IF old.status='submitted' THEN
    SELECT * INTO obs FROM auditar_sst.cipa_member_observations WHERE id=old.observation_id AND company_id=c AND mandate_id=m AND member_id=l.id;
    IF obs.location=loc AND obs.detail=det THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
    RAISE EXCEPTION 'report conflict' USING ERRCODE='23514';
   END IF;
   IF old.status<>'scheduled' OR old.revision<>b OR md.status<>'active' THEN RAISE EXCEPTION 'schedule conflict' USING ERRCODE='23514'; END IF;
   -- Independent request UUID; no reuse of unrelated observations.
   INSERT INTO auditar_sst.cipa_member_observations(company_id,mandate_id,member_id,request_id,location,detail) VALUES(c,m,l.id,gen_random_uuid(),loc,det) RETURNING * INTO obs;
   UPDATE auditar_sst.cipa_inspection_schedules_v1 SET status='submitted',observation_id=obs.id,revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=sid RETURNING * INTO saved;
  END IF;
 END IF;
 INSERT INTO auditar_sst.cipa_inspection_schedule_events_v1(company_id,schedule_id,revision,actor_id,snapshot) VALUES(c,sid,saved.revision,a,to_jsonb(saved));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','updated_by']);
END $_$;


ALTER FUNCTION auditar_sst.cipa_inspection_schedules_v1(c uuid, m uuid, mode text, sid uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_is_attendance_validator_v1(uuid, uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_is_attendance_validator_v1(c uuid, m uuid, a uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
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
$$;


ALTER FUNCTION auditar_sst.cipa_is_attendance_validator_v1(c uuid, m uuid, a uuid) OWNER TO neondb_owner;

--

-- Name: cipa_mandates_v1(uuid, text, uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_mandates_v1(c uuid, mode text, mid uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); old auditar_sst.cipa_mandates_v1%ROWTYPE; saved auditar_sst.cipa_mandates_v1%ROWTYPE; items jsonb; base bigint; st text; title_in text; est text; sd date; ed date; eid uuid; nt text;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.starts_on DESC,x.id),'[]'::jsonb) INTO items FROM
   (SELECT id,establishment_key,title,starts_on,ends_on,status,election_id,notes,revision FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c ORDER BY starts_on DESC,id LIMIT 200) x;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF mode IS DISTINCT FROM 'save' OR mid IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['baseVersion','establishmentKey','title','startsOn','endsOn','status','electionId','notes'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid mandate' USING ERRCODE='22023'; END IF;
 IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 base:=(p->>'baseVersion')::bigint;
 IF base>9007199254740990 THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 title_in:=btrim(p->>'title'); est:=btrim(p->>'establishmentKey'); st:=p->>'status'; nt:=coalesce(p->>'notes','');
 IF title_in IS NULL OR length(title_in) NOT BETWEEN 1 AND 300 OR est IS NULL OR length(est) NOT BETWEEN 1 AND 120 OR st IS NULL OR st NOT IN ('planned','active','ended') OR length(nt)>4000 THEN RAISE EXCEPTION 'invalid mandate fields' USING ERRCODE='22023'; END IF;
 IF coalesce(p->>'startsOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR coalesce(p->>'endsOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'invalid dates' USING ERRCODE='22023'; END IF;
 sd:=(p->>'startsOn')::date; ed:=(p->>'endsOn')::date;
 IF ed<sd THEN RAISE EXCEPTION 'invalid dates' USING ERRCODE='22023'; END IF;
 eid:=nullif(p->>'electionId','')::uuid;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF eid IS NOT NULL AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_ballot_elections WHERE id=eid AND company_id=c) THEN RAISE EXCEPTION 'election scope' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=mid;
 IF FOUND THEN
  IF old.establishment_key=est AND old.title=title_in AND old.starts_on=sd AND old.ends_on=ed AND old.status=st AND old.election_id IS NOT DISTINCT FROM eid AND old.notes=nt THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by','updated_at']); END IF;
  IF old.revision<>base THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23514'; END IF;
  IF old.status='ended' OR old.establishment_key<>est OR (old.status='active' AND st='planned') THEN RAISE EXCEPTION 'invalid transition' USING ERRCODE='23514'; END IF;
 ELSE
  IF base<>0 THEN RAISE EXCEPTION 'version conflict' USING ERRCODE='23514'; END IF;
  IF (SELECT count(*) FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 END IF;
 INSERT INTO auditar_sst.cipa_mandates_v1(company_id,id,establishment_key,title,starts_on,ends_on,status,election_id,notes,revision,updated_by) VALUES(c,mid,est,title_in,sd,ed,st,eid,nt,base+1,a)
 ON CONFLICT(company_id,id) DO UPDATE SET title=excluded.title,starts_on=excluded.starts_on,ends_on=excluded.ends_on,status=excluded.status,election_id=excluded.election_id,notes=excluded.notes,revision=excluded.revision,updated_by=a,updated_at=now() RETURNING * INTO saved;
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'cipa_mandate_saved','cipa_mandate',mid,jsonb_build_object('revision',saved.revision,'status',st));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','updated_by','updated_at']);
END $_$;


ALTER FUNCTION auditar_sst.cipa_mandates_v1(c uuid, mode text, mid uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_meetings_v1(uuid, uuid, text, uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_meetings_v1(c uuid, m uuid, mode text, mid uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); mandate auditar_sst.cipa_mandates_v1%ROWTYPE; prior auditar_sst.cipa_meetings_v1%ROWTYPE; saved auditar_sst.cipa_meetings_v1%ROWTYPE; items jsonb; b bigint; ttl text; k text; f text; loc text; link text; ag text; st text; sa timestamptz; ea timestamptz;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO mandate FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.starts_at,x.id),'[]'::jsonb) INTO items FROM
   (SELECT id,mandate_id,title,starts_at,ends_at,kind,format,location,meet_url,agenda,status,revision FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND mandate_id=m ORDER BY starts_at,id LIMIT 200) x;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF mode IS DISTINCT FROM 'save' OR mid IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid meeting' USING ERRCODE='22023'; END IF;
 IF (p-ARRAY['baseVersion','title','startsAt','endsAt','kind','format','location','meetUrl','agenda','status'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
 IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 IF b>9007199254740990 THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 ttl:=btrim(p->>'title'); k:=p->>'kind'; f:=p->>'format'; st:=p->>'status'; loc:=btrim(coalesce(p->>'location','')); link:=btrim(coalesce(p->>'meetUrl','')); ag:=coalesce(p->>'agenda','');
 IF ttl IS NULL OR length(ttl) NOT BETWEEN 1 AND 300 OR k IS NULL OR k NOT IN ('ordinary','extraordinary') OR f IS NULL OR f NOT IN ('in_person','online','hybrid') OR st IS NULL OR st NOT IN ('scheduled','held','cancelled') OR length(loc)>500 OR length(ag)>12000 THEN RAISE EXCEPTION 'invalid meeting fields' USING ERRCODE='22023'; END IF;
 IF f IN ('in_person','hybrid') AND loc='' THEN RAISE EXCEPTION 'location required' USING ERRCODE='22023'; END IF;
 IF f IN ('online','hybrid') AND link !~ '^https://meet[.]google[.]com/[a-z]{3}-[a-z]{4}-[a-z]{3}$' THEN RAISE EXCEPTION 'invalid meet link' USING ERRCODE='22023'; END IF;
 IF f='in_person' AND link<>'' THEN RAISE EXCEPTION 'unexpected meet link' USING ERRCODE='22023'; END IF;
 IF coalesce(p->>'startsAt','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})$' OR coalesce(p->>'endsAt','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})$' THEN RAISE EXCEPTION 'invalid meeting time' USING ERRCODE='22023'; END IF;
 sa:=(p->>'startsAt')::timestamptz; ea:=(p->>'endsAt')::timestamptz;
 IF ea<=sa OR ea-sa>interval '24 hours' THEN RAISE EXCEPTION 'invalid duration' USING ERRCODE='22023'; END IF;
 IF (sa AT TIME ZONE 'America/Fortaleza')::date<mandate.starts_on OR (ea AT TIME ZONE 'America/Fortaleza')::date>mandate.ends_on THEN RAISE EXCEPTION 'outside mandate' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND id=mid;
 IF FOUND THEN
  IF prior.mandate_id<>m THEN RAISE EXCEPTION 'scope mismatch' USING ERRCODE='42501'; END IF;
  IF prior.title=ttl AND prior.starts_at=sa AND prior.ends_at=ea AND prior.kind=k AND prior.format=f AND prior.location=loc AND prior.meet_url=link AND prior.agenda=ag AND prior.status=st THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(prior)-ARRAY['company_id','updated_by','updated_at']); END IF;
  IF prior.revision<>b OR prior.status<>'scheduled' THEN RAISE EXCEPTION 'meeting conflict' USING ERRCODE='23514'; END IF;
 ELSE
  IF b<>0 OR st<>'scheduled' THEN RAISE EXCEPTION 'meeting conflict' USING ERRCODE='23514'; END IF;
  IF (SELECT count(*) FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND mandate_id=m)>=200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 END IF;
 IF mandate.status='ended' THEN RAISE EXCEPTION 'ended mandate' USING ERRCODE='23514'; END IF;
 IF st='held' AND ea>clock_timestamp() THEN RAISE EXCEPTION 'future meeting' USING ERRCODE='23514'; END IF;
 IF st='held' AND mandate.status<>'active' THEN RAISE EXCEPTION 'inactive mandate' USING ERRCODE='23514'; END IF;
 IF st='scheduled' AND EXISTS(SELECT 1 FROM auditar_sst.cipa_meetings_v1 x WHERE x.company_id=c AND x.mandate_id=m AND x.id<>mid AND x.status='scheduled' AND x.starts_at<ea AND x.ends_at>sa) THEN RAISE EXCEPTION 'overlapping meeting' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.cipa_meetings_v1(company_id,id,mandate_id,title,starts_at,ends_at,kind,format,location,meet_url,agenda,status,revision,updated_by) VALUES(c,mid,m,ttl,sa,ea,k,f,loc,link,ag,st,b+1,a)
 ON CONFLICT(company_id,id) DO UPDATE SET title=excluded.title,starts_at=excluded.starts_at,ends_at=excluded.ends_at,kind=excluded.kind,format=excluded.format,location=excluded.location,meet_url=excluded.meet_url,agenda=excluded.agenda,status=excluded.status,revision=excluded.revision,updated_by=a,updated_at=now() RETURNING * INTO saved;
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'cipa_meeting_saved','cipa_meeting',mid,jsonb_build_object('revision',saved.revision,'status',st));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','updated_by','updated_at']);
END $_$;


ALTER FUNCTION auditar_sst.cipa_meetings_v1(c uuid, m uuid, mode text, mid uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_member_ack_feedback(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_member_ack_feedback(p_id uuid, p_review uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE m auditar_sst.cipa_member_links:=auditar_sst.cipa_member_scope(); o auditar_sst.cipa_member_observations%ROWTYPE; BEGIN SELECT * INTO o FROM auditar_sst.cipa_member_observations WHERE id=p_id AND company_id=m.company_id AND mandate_id=m.mandate_id AND member_id=m.id FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
IF p_review IS NULL OR o.review_id IS DISTINCT FROM p_review THEN RAISE EXCEPTION 'review conflict' USING ERRCODE='23505'; END IF;
UPDATE auditar_sst.cipa_member_observations SET feedback_read=true WHERE id=o.id; RETURN jsonb_build_object('ok',true,'id',o.id,'reviewId',p_review); END $$;


ALTER FUNCTION auditar_sst.cipa_member_ack_feedback(p_id uuid, p_review uuid) OWNER TO neondb_owner;

--

-- Name: cipa_member_dashboard(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_member_dashboard() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE m auditar_sst.cipa_member_links:=auditar_sst.cipa_member_scope(); o jsonb; nm text; cn text;
BEGIN SELECT display_name INTO nm FROM auditar_sst.identities WHERE id=m.identity_id; SELECT name INTO cn FROM auditar_sst.companies WHERE id=m.company_id;
SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'companyId',x.company_id,'mandateId',x.mandate_id,'assignedMemberId',x.member_id,'title',x.location,'description',x.detail,'status',x.status,'date',x.created_at,'feedback',x.feedback,'reviewId',x.review_id,'feedbackRead',x.feedback_read) ORDER BY x.created_at DESC,x.id),'[]') INTO o FROM (SELECT * FROM auditar_sst.cipa_member_observations WHERE company_id=m.company_id AND mandate_id=m.mandate_id AND member_id=m.id ORDER BY created_at DESC,id LIMIT 100)x;
RETURN jsonb_build_object('ok',true,'profile',jsonb_build_object('userId',m.identity_id,'companyId',m.company_id,'mandateId',m.mandate_id,'memberId',m.id,'fullName',nm,'cipaRole',m.cipa_role),'companyName',cn,'mandateTitle',m.mandate_title,'observations',o,'meetings','[]'::jsonb,'actions','[]'::jsonb,'notices','[]'::jsonb,'trainings','[]'::jsonb,'documents','[]'::jsonb,'partial',true); END $$;


ALTER FUNCTION auditar_sst.cipa_member_dashboard() OWNER TO neondb_owner;

--

-- Name: cipa_member_observe(jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_member_observe(p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE m auditar_sst.cipa_member_links:=auditar_sst.cipa_member_scope(); loc text:=btrim(coalesce(p->>'location','')); det text:=btrim(coalesce(p->>'detail','')); req uuid:=(p->>'requestId')::uuid; o auditar_sst.cipa_member_observations%ROWTYPE;
BEGIN IF req IS NULL OR length(loc) NOT BETWEEN 2 AND 120 OR length(det) NOT BETWEEN 8 AND 1200 THEN RAISE EXCEPTION 'invalid observation' USING ERRCODE='22023'; END IF;
PERFORM 1 FROM auditar_sst.cipa_member_links WHERE id=m.id FOR UPDATE;
SELECT * INTO o FROM auditar_sst.cipa_member_observations WHERE member_id=m.id AND request_id=req;
IF FOUND THEN IF o.location<>loc OR o.detail<>det THEN RAISE EXCEPTION 'request conflict' USING ERRCODE='23505'; END IF; RETURN jsonb_build_object('ok',true,'id',o.id,'duplicate',true); END IF;
INSERT INTO auditar_sst.cipa_member_observations(company_id,mandate_id,member_id,request_id,location,detail) VALUES(m.company_id,m.mandate_id,m.id,req,loc,det) RETURNING * INTO o; RETURN jsonb_build_object('ok',true,'id',o.id); END $$;


ALTER FUNCTION auditar_sst.cipa_member_observe(p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_member_portal_reminders_v1(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_member_portal_reminders_v1() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE d jsonb:=auditar_sst.cipa_member_portal_v2(); c uuid:=(d->'profile'->>'companyId')::uuid; md uuid:=(d->'profile'->>'mandateId')::uuid; l uuid:=(d->'profile'->>'memberId')::uuid; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; result jsonb; total int;
BEGIN
 WITH meetings AS (SELECT x AS j FROM jsonb_array_elements(d->'meetings') x),
 tasks AS (SELECT x AS j FROM jsonb_array_elements(d->'actions') x),
 inspections AS (SELECT x AS j FROM jsonb_array_elements(d->'scheduledInspections') x),
 observations AS (SELECT x AS j FROM jsonb_array_elements(d->'observations') x),
 documents AS (SELECT x AS j FROM jsonb_array_elements(d->'documents') x),
 candidates AS (
  SELECT 'meeting' AS kind,j->>'id' AS source,'Reunião próxima' AS title,j->>'title' AS description,
   ((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date AS due,
   CASE WHEN ((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date=today THEN 1 ELSE 3 END AS urgency
  FROM meetings WHERE j->>'status'='Agendada' AND (j->>'endsAt')::timestamptz>now() AND ((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date BETWEEN today AND today+7
  UNION ALL
  SELECT 'confirm-meeting',j->>'id','Confirmar realização da reunião',j->>'title',((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date,1
  FROM meetings WHERE j->>'status'='Agendada' AND j->'canValidate'='true'::jsonb AND (j->>'endsAt')::timestamptz<=now()
  UNION ALL
  SELECT 'minutes-draft',j->>'id','Concluir presença e ata',j->>'title',((j->>'date')::timestamptz AT TIME ZONE 'America/Fortaleza')::date,2
  FROM meetings WHERE j->>'status'='Realizada' AND j->'canValidate'='true'::jsonb
  AND NOT EXISTS(SELECT 1 FROM documents x WHERE x.j->>'id'=meetings.j->>'id' AND x.j->>'status'='Validada')
  UNION ALL
  SELECT 'inspection',j->>'id',CASE WHEN (j->>'dueDate')::date<today THEN 'Vistoria atrasada' ELSE 'Vistoria programada' END,j->>'title',(j->>'dueDate')::date,
   CASE WHEN (j->>'dueDate')::date<=today THEN 1 ELSE 3 END
  FROM inspections WHERE j->>'status'='Programada' AND (j->>'dueDate')::date<=today+7
  UNION ALL
  SELECT 'task',j->>'id',CASE WHEN (j->>'dueDate')::date<today THEN 'Tarefa atrasada' ELSE 'Prazo de tarefa próximo' END,j->>'title',(j->>'dueDate')::date,
   CASE WHEN (j->>'dueDate')::date<=today THEN 1 ELSE 3 END
  FROM tasks WHERE j->>'status' IN ('open','in_progress') AND (j->>'dueDate')::date<=today+7
  UNION ALL
  SELECT 'feedback',j->>'id','Nova orientação do técnico',j->>'title',NULL::date,2
  FROM observations WHERE j->>'status'='Orientado' AND j->'feedbackRead'='false'::jsonb AND j->'hasScheduledRecommendation'='true'::jsonb AND nullif(j->>'reviewId','') IS NOT NULL
  UNION ALL
  SELECT 'share-minutes',j->>'id','Ata validada para revisar compartilhamento',j->>'title',NULL::date,4
  FROM documents WHERE j->>'status'='Validada' AND j->'canManageShare'='true'::jsonb AND j->'shared'='false'::jsonb
  AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_minutes_shares_v1 s WHERE s.company_id=c AND s.meeting_id=(j->>'id')::uuid)
  UNION ALL
  SELECT CASE WHEN eligible.present THEN 'sign-minutes' ELSE 'read-minutes' END,j->>'id',
   CASE WHEN eligible.present THEN 'Ata aguardando sua assinatura' ELSE 'Ata aguardando sua ciência' END,j->>'title',NULL::date,2
  FROM documents
  JOIN auditar_sst.cipa_minutes_v1 v ON v.company_id=c AND v.meeting_id=(j->>'id')::uuid AND v.revision=(j->>'revision')::bigint AND v.status='validated'
  CROSS JOIN LATERAL (SELECT EXISTS(SELECT 1 FROM jsonb_array_elements(v.attendance_snapshot->'recorded') r WHERE r->>'member_id'=l::text AND r->>'status'='present') AS present) eligible
  WHERE j->>'status'='Validada' AND j->'shared'='true'::jsonb
  AND ((eligible.present AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_minutes_signatures_v1 s WHERE s.company_id=c AND s.meeting_id=v.meeting_id AND s.minutes_revision=v.revision AND s.member_id=l))
   OR (NOT eligible.present AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_minutes_receipts_v1 s WHERE s.company_id=c AND s.meeting_id=v.meeting_id AND s.minutes_revision=v.revision AND s.member_id=l)))
 ), ranked AS (
 SELECT *,row_number() OVER(ORDER BY urgency,due NULLS LAST,kind,source) AS rank_no FROM candidates
 )
 SELECT count(*)::int,coalesce(jsonb_agg(jsonb_build_object('id',md5('cipa-reminder-v1:'||kind||':'||source)::uuid,'companyId',c,'mandateId',md,'assignedMemberId',l,'title',title,'description',description,'dueDate',due,'status',CASE WHEN due<today THEN 'Atrasado' WHEN due=today THEN 'Hoje' ELSE 'Pendente' END,'kind',kind,'sourceId',source,'urgency',urgency) ORDER BY rank_no) FILTER(WHERE rank_no<=200),'[]'::jsonb) INTO total,result FROM ranked;
 RETURN d||jsonb_build_object('reminders',result,'remindersTotal',total,'remindersTruncated',total>200,'reminderDate',today,'reminderTimeZone','America/Fortaleza','pushConfigured',false);
END $$;


ALTER FUNCTION auditar_sst.cipa_member_portal_reminders_v1() OWNER TO neondb_owner;

--

-- Name: cipa_member_portal_v2(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_member_portal_v2() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE l auditar_sst.cipa_member_links:=auditar_sst.cipa_member_scope(); md auditar_sst.cipa_mandates_v1%ROWTYPE; profile jsonb; meetings jsonb; actions jsonb; schedules jsonb; obs jsonb; docs jsonb; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=l.company_id AND id=l.mandate_id AND status='active' AND today BETWEEN starts_on AND ends_on;
 IF NOT FOUND THEN RAISE EXCEPTION 'active mandate not mapped' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('userId',l.identity_id,'companyId',l.company_id,'mandateId',l.mandate_id,'memberId',l.id,'fullName',i.display_name,'cipaRole',l.cipa_role,'workerId',p.worker_id,'representation',p.representation,'jobTitle',p.job_title,'profileReady',p.worker_id IS NOT NULL AND l.cipa_role IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado')) INTO profile FROM auditar_sst.identities i LEFT JOIN auditar_sst.cipa_member_profiles_v1 p ON p.company_id=l.company_id AND p.mandate_id=l.mandate_id AND p.member_id=l.id AND EXISTS(SELECT 1 FROM auditar_sst.device_records w WHERE w.company_id=l.company_id AND w.table_name='workers' AND w.record_id=p.worker_id AND NOT w.deleted) WHERE i.id=l.identity_id AND i.active;
 IF profile IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.sort_at,x.id),'[]'::jsonb) INTO meetings FROM (
 SELECT mt.id,mt.starts_at AS sort_at,jsonb_build_object('id',mt.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title',mt.title,'date',mt.starts_at,'endsAt',mt.ends_at,'status',CASE mt.status WHEN 'scheduled' THEN 'Agendada' WHEN 'held' THEN 'Realizada' ELSE 'Cancelada' END,'description',mt.agenda,'format',mt.format,'location',mt.location,'meetUrl',CASE WHEN mt.status='scheduled' THEN mt.meet_url ELSE '' END,'canValidate',auditar_sst.cipa_is_attendance_validator_v1(l.company_id,mt.id,l.identity_id),'revision',mt.revision) AS item
 FROM auditar_sst.cipa_meetings_v1 mt WHERE mt.company_id=l.company_id AND mt.mandate_id=l.mandate_id AND (mt.starts_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on ORDER BY mt.starts_at,mt.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.due_on,x.id),'[]'::jsonb) INTO actions FROM (
 SELECT w.id,w.due_on,jsonb_build_object('id',w.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title',w.title,'description',w.description,'dueDate',w.due_on,'status',w.status,'responsible',w.responsible,'priority',w.priority,'revision',w.revision,'reviewNote',w.review_note,'evidenceNote',w.evidence_note,'overdue',w.due_on<today AND w.status NOT IN ('verified','cancelled')) AS item
 FROM auditar_sst.cipa_work_actions_v1 w WHERE w.company_id=l.company_id AND w.mandate_id=l.mandate_id AND auditar_sst.cipa_is_attendance_validator_v1(l.company_id,w.meeting_id,l.identity_id) ORDER BY w.due_on,w.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.due_on,x.id),'[]'::jsonb) INTO schedules FROM (
 SELECT s.id,s.due_on,jsonb_build_object('id',s.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title','Vistoria: '||s.sector,'description',s.note,'sector',s.sector,'dueDate',s.due_on,'status',CASE s.status WHEN 'scheduled' THEN 'Programada' WHEN 'submitted' THEN 'Relato enviado para análise' ELSE 'Cancelada' END,'revision',s.revision,'observationId',s.observation_id,'overdue',s.status='scheduled' AND s.due_on<today) AS item
 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=l.company_id AND s.mandate_id=l.mandate_id AND s.member_id=l.id ORDER BY s.due_on,s.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.created_at DESC,x.id),'[]'::jsonb) INTO obs FROM (
 SELECT o.id,o.created_at,jsonb_build_object('id',o.id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title',o.location,'description',o.detail,'date',o.created_at,'status',o.status,'feedback',o.feedback,'reviewId',o.review_id,'feedbackRead',o.feedback_read,'hasScheduledRecommendation',EXISTS(SELECT 1 FROM auditar_sst.cipa_inspection_schedules_v1 s WHERE s.company_id=l.company_id AND s.observation_id=o.id)) AS item
 FROM auditar_sst.cipa_member_observations o WHERE o.company_id=l.company_id AND o.mandate_id=l.mandate_id AND o.member_id=l.id ORDER BY o.created_at DESC,o.id LIMIT 201)x;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.recorded_at DESC,x.id),'[]'::jsonb) INTO docs FROM (
 SELECT v.meeting_id AS id,v.recorded_at,jsonb_build_object('id',v.meeting_id,'companyId',l.company_id,'mandateId',l.mandate_id,'assignedMemberId',l.id,'title','Ata: '||mt.title,'status',CASE v.status WHEN 'validated' THEN 'Validada' ELSE 'Rascunho' END,'revision',v.revision,'date',v.recorded_at,'visibleToAllMembers',false,'canOpen',true,'shared',auditar_sst.cipa_minutes_shared_for_v1(l.company_id,mt.id,l.identity_id),'canManageShare',auditar_sst.cipa_is_attendance_validator_v1(l.company_id,mt.id,l.identity_id),'canExport',v.status='validated') AS item
 FROM auditar_sst.cipa_minutes_v1 v JOIN auditar_sst.cipa_meetings_v1 mt ON mt.company_id=v.company_id AND mt.id=v.meeting_id WHERE v.company_id=l.company_id AND mt.mandate_id=l.mandate_id AND (auditar_sst.cipa_is_attendance_validator_v1(l.company_id,mt.id,l.identity_id) OR (v.status='validated' AND auditar_sst.cipa_minutes_shared_for_v1(l.company_id,mt.id,l.identity_id))) AND v.revision=(SELECT max(z.revision) FROM auditar_sst.cipa_minutes_v1 z WHERE z.company_id=v.company_id AND z.meeting_id=v.meeting_id) ORDER BY v.recorded_at DESC,v.meeting_id LIMIT 201)x;
 IF greatest(jsonb_array_length(meetings),jsonb_array_length(actions),jsonb_array_length(schedules),jsonb_array_length(obs),jsonb_array_length(docs))>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'protocol','cipa-member-v2','profile',profile,'companyName',(SELECT name FROM auditar_sst.companies WHERE id=l.company_id),'mandateTitle',md.title,'meetings',meetings,'actions',actions,'scheduledInspections',schedules,'observations',obs,'documents',docs,'notices','[]'::jsonb,'trainings','[]'::jsonb,'reminders','[]'::jsonb,'partial',true,'memberOnly',true);
END $$;


ALTER FUNCTION auditar_sst.cipa_member_portal_v2() OWNER TO neondb_owner;

--

-- Name: cipa_member_profiles_v1(uuid, uuid, text, uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_member_profiles_v1(c uuid, m uuid, mode text, member uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); l auditar_sst.cipa_member_links%ROWTYPE; md auditar_sst.cipa_mandates_v1%ROWTYPE; old auditar_sst.cipa_member_profiles_v1%ROWTYPE; saved auditar_sst.cipa_member_profiles_v1%ROWTYPE; items jsonb; wid text; rep text; job text; b bigint;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='save' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 IF NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO md FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m;
 IF NOT FOUND THEN RAISE EXCEPTION 'mandate unavailable' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.member_id),'[]'::jsonb) INTO items FROM (
   SELECT ml.id AS member_id,i.display_name AS name,ml.cipa_role,ml.starts_on,ml.ends_on,ml.active,
   p.worker_id,p.representation,p.job_title,coalesce(p.revision,0) AS revision,
   (ml.active AND i.active AND p.worker_id IS NOT NULL AND w.record_id IS NOT NULL AND NOT w.deleted AND ml.cipa_role IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado')) AS profile_ready
   FROM auditar_sst.cipa_member_links ml JOIN auditar_sst.identities i ON i.id=ml.identity_id
   LEFT JOIN auditar_sst.cipa_member_profiles_v1 p ON p.company_id=ml.company_id AND p.mandate_id=ml.mandate_id AND p.member_id=ml.id
   LEFT JOIN auditar_sst.device_records w ON w.company_id=ml.company_id AND w.table_name='workers' AND w.record_id=p.worker_id
   WHERE ml.company_id=c AND ml.mandate_id=m ORDER BY i.display_name,ml.id LIMIT 201
  )x;
  IF jsonb_array_length(items)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF mode IS DISTINCT FROM 'save' OR member IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid profile' USING ERRCODE='22023'; END IF;
 IF (p-ARRAY['baseVersion','workerId','representation','jobTitle','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'explicit confirmation required' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 wid:=p->>'workerId'; rep:=p->>'representation';job:=btrim(coalesce(p->>'jobTitle',''));
 IF b>9007199254740990 OR jsonb_typeof(p->'workerId') IS DISTINCT FROM 'string' OR length(wid) NOT BETWEEN 1 AND 200 OR rep IS NULL OR rep NOT IN ('Empregador','Empregados','Designado') OR length(job)>160 THEN RAISE EXCEPTION 'invalid profile fields' USING ERRCODE='22023'; END IF;
 SELECT * INTO l FROM auditar_sst.cipa_member_links WHERE company_id=c AND mandate_id=m AND id=member AND active;
 IF NOT FOUND OR md.status='ended' OR NOT EXISTS(SELECT 1 FROM auditar_sst.identities WHERE id=l.identity_id AND active) THEN RAISE EXCEPTION 'member unavailable' USING ERRCODE='42501'; END IF;
 IF l.cipa_role NOT IN ('Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado') OR (l.cipa_role='Membro designado') IS DISTINCT FROM (rep='Designado') THEN RAISE EXCEPTION 'review role and representation' USING ERRCODE='22023'; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='workers' AND record_id=wid AND NOT deleted AND length(btrim(coalesce(payload->>'name','')))>0) THEN RAISE EXCEPTION 'worker unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_member_profiles_v1 WHERE company_id=c AND mandate_id=m AND member_id=member;
 IF old.worker_id=wid AND old.representation=rep AND old.job_title=job THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','confirmed_by']); END IF;
 IF b<>coalesce(old.revision,0) THEN RAISE EXCEPTION 'profile conflict' USING ERRCODE='23514'; END IF;
 -- A changed worker is a new identity mapping; do not silently reassign an existing account.
 IF old.worker_id IS NOT NULL AND old.worker_id<>wid THEN RAISE EXCEPTION 'worker reassignment requires identity review' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.cipa_member_profiles_v1(company_id,mandate_id,member_id,worker_id,representation,job_title,revision,confirmed_by)
 VALUES(c,m,member,wid,rep,job,b+1,a)
 ON CONFLICT(company_id,mandate_id,member_id) DO UPDATE SET representation=excluded.representation,job_title=excluded.job_title,revision=excluded.revision,confirmed_by=a,confirmed_at=now() RETURNING * INTO saved;
 INSERT INTO auditar_sst.cipa_member_profile_events_v1(company_id,mandate_id,member_id,revision,actor_id,snapshot) VALUES(c,m,member,saved.revision,a,to_jsonb(saved));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','confirmed_by']);
END $_$;


ALTER FUNCTION auditar_sst.cipa_member_profiles_v1(c uuid, m uuid, mode text, member uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_member_links; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_member_links (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    identity_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    mandate_title text NOT NULL,
    cipa_role text NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    active boolean DEFAULT true NOT NULL,
    CONSTRAINT cipa_member_links_check CHECK ((ends_on >= starts_on)),
    CONSTRAINT cipa_member_links_cipa_role_check CHECK (((length(cipa_role) >= 1) AND (length(cipa_role) <= 100))),
    CONSTRAINT cipa_member_links_mandate_title_check CHECK (((length(mandate_title) >= 1) AND (length(mandate_title) <= 200)))
);


ALTER TABLE auditar_sst.cipa_member_links OWNER TO neondb_owner;

--

-- Name: cipa_member_scope(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_member_scope() RETURNS auditar_sst.cipa_member_links
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); m auditar_sst.cipa_member_links%ROWTYPE; n int; d date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN SELECT count(*) INTO n FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on;
IF n<>1 THEN RAISE EXCEPTION 'member scope unavailable' USING ERRCODE='42501'; END IF;
SELECT l.* INTO m FROM auditar_sst.cipa_member_links l JOIN auditar_sst.companies c ON c.id=l.company_id AND c.active WHERE l.identity_id=a AND l.active AND d BETWEEN l.starts_on AND l.ends_on; RETURN m; END $$;


ALTER FUNCTION auditar_sst.cipa_member_scope() OWNER TO neondb_owner;

--

-- Name: cipa_minutes_export_v1(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_minutes_export_v1(c uuid, m uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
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


ALTER FUNCTION auditar_sst.cipa_minutes_export_v1(c uuid, m uuid) OWNER TO neondb_owner;

--

-- Name: cipa_minutes_publication_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_minutes_publication_v1(c uuid, m uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; validator boolean; v auditar_sst.cipa_minutes_v1%ROWTYPE; mt auditar_sst.cipa_meetings_v1%ROWTYPE; old auditar_sst.cipa_minutes_shares_v1%ROWTYPE; saved auditar_sst.cipa_minutes_shares_v1%ROWTYPE; b bigint; want boolean; roster jsonb;
BEGIN
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('read','share') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='share' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 validator:=auditar_sst.cipa_is_attendance_validator_v1(c,m,a);
 IF NOT staff AND NOT validator AND (mode<>'read' OR NOT auditar_sst.cipa_minutes_shared_for_v1(c,m,a)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO mt FROM auditar_sst.cipa_meetings_v1 WHERE company_id=c AND id=m;
 SELECT * INTO v FROM auditar_sst.cipa_minutes_v1 WHERE company_id=c AND meeting_id=m AND status='validated' ORDER BY revision DESC LIMIT 1;
 IF v.revision IS NULL THEN RAISE EXCEPTION 'validated minutes required' USING ERRCODE='23514'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_minutes_shares_v1 WHERE company_id=c AND meeting_id=m;
 IF mode='share' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['baseVersion','shared','confirmedPrivacyReview'])<>'{}'::jsonb OR jsonb_typeof(p->'shared') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid publication' USING ERRCODE='22023'; END IF;
  b:=(p->>'baseVersion')::bigint;want:=(p->>'shared')::boolean;
  IF b>9007199254740990 OR (want AND p->'confirmedPrivacyReview' IS DISTINCT FROM 'true'::jsonb) THEN RAISE EXCEPTION 'privacy review required' USING ERRCODE='22023'; END IF;
  IF want AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_mandates_v1 md WHERE md.company_id=c AND md.id=mt.mandate_id AND md.status='active' AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN md.starts_on AND md.ends_on) THEN RAISE EXCEPTION 'mandate not active' USING ERRCODE='23514'; END IF;
  IF old.revision IS NOT NULL AND old.shared=want AND old.minutes_revision=v.revision THEN RETURN jsonb_build_object('ok',true,'shared',old.shared,'shareRevision',old.revision); END IF;
  IF b<>coalesce(old.revision,0) THEN RAISE EXCEPTION 'publication conflict' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_minutes_shares_v1(company_id,meeting_id,minutes_revision,revision,shared,changed_by) VALUES(c,m,v.revision,b+1,want,a)
  ON CONFLICT(company_id,meeting_id) DO UPDATE SET minutes_revision=excluded.minutes_revision,revision=excluded.revision,shared=excluded.shared,changed_by=a,changed_at=now() RETURNING * INTO saved;
  INSERT INTO auditar_sst.cipa_minutes_share_events_v1(company_id,meeting_id,revision,minutes_revision,shared,actor_id) VALUES(c,m,saved.revision,v.revision,want,a);
  RETURN jsonb_build_object('ok',true,'shared',want,'shareRevision',saved.revision);
 END IF;
 -- Never disclose attendance justification text, identity IDs or private Meet URL in a shared copy.
 SELECT coalesce(jsonb_agg(jsonb_build_object('name',r->>'member_name','role',r->>'member_role','status',r->>'status','participation',r->>'participation') ORDER BY r->>'member_name',r->>'member_id'),'[]'::jsonb) INTO roster FROM jsonb_array_elements(v.attendance_snapshot->'recorded') r;
 RETURN jsonb_build_object('ok',true,'companyId',c,'meetingId',m,'mandateId',mt.mandate_id,'companyName',(SELECT name FROM auditar_sst.companies WHERE id=c),'mandateTitle',(SELECT title FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=mt.mandate_id),'title',v.attendance_snapshot->'meeting'->>'title','startsAt',v.attendance_snapshot->'meeting'->>'starts_at','endsAt',v.attendance_snapshot->'meeting'->>'ends_at','format',v.attendance_snapshot->'meeting'->>'format','kind',v.attendance_snapshot->'meeting'->>'kind','content',v.content,'revision',v.revision,'validatedBy',v.author_name,'validatedAt',v.recorded_at,'attendanceFingerprint',v.attendance_fingerprint,'participants',roster,'shared',coalesce(old.shared,false),'shareRevision',coalesce(old.revision,0),'canManageShare',staff OR validator,'certifiedSignature',false,'attendanceNotesOmitted',true);
END $_$;


ALTER FUNCTION auditar_sst.cipa_minutes_publication_v1(c uuid, m uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_minutes_receipt_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_minutes_receipt_v1(c uuid, m uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.cipa_minutes_receipt_v1(c uuid, m uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_minutes_shared_for_v1(uuid, uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_minutes_shared_for_v1(c uuid, m uuid, a uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
 SELECT EXISTS(
 SELECT 1 FROM auditar_sst.cipa_minutes_shares_v1 s
 JOIN auditar_sst.cipa_minutes_v1 v ON v.company_id=s.company_id AND v.meeting_id=s.meeting_id AND v.revision=s.minutes_revision AND v.status='validated'
 JOIN auditar_sst.cipa_meetings_v1 mt ON mt.company_id=s.company_id AND mt.id=s.meeting_id
 JOIN auditar_sst.cipa_mandates_v1 md ON md.company_id=mt.company_id AND md.id=mt.mandate_id AND md.status='active'
 JOIN auditar_sst.cipa_member_links l ON l.company_id=mt.company_id AND l.mandate_id=mt.mandate_id AND l.identity_id=a AND l.active
 JOIN auditar_sst.identities i ON i.id=a AND i.active JOIN auditar_sst.companies co ON co.id=c AND co.active
 WHERE s.company_id=c AND s.meeting_id=m AND s.shared
 AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on
 AND (now() AT TIME ZONE 'America/Fortaleza')::date BETWEEN md.starts_on AND md.ends_on
 AND (mt.starts_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN l.starts_on AND l.ends_on
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(v.attendance_snapshot->'roster') r WHERE r->>'member_id'=l.id::text)
 )
$$;


ALTER FUNCTION auditar_sst.cipa_minutes_shared_for_v1(c uuid, m uuid, a uuid) OWNER TO neondb_owner;

--

-- Name: cipa_minutes_signature_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_minutes_signature_v1(c uuid, m uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.cipa_minutes_signature_v1(c uuid, m uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_minutes_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_minutes_v1(c uuid, m uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.cipa_minutes_v1(c uuid, m uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_profile_photo_v1(uuid, uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_profile_photo_v1(c uuid, m uuid, member uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.cipa_profile_photo_v1(c uuid, m uuid, member uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_recommendation_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_recommendation_v1(c uuid, oid uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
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
END $$;


ALTER FUNCTION auditar_sst.cipa_recommendation_v1(c uuid, oid uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_staff_observations(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_staff_observations(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ DECLARE a uuid:=auditar_sst.actor_id(); o jsonb; BEGIN IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF; SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC,x.id),'[]') INTO o FROM (SELECT id,mandate_id,member_id,location,detail,status,feedback,review_id,feedback_read,created_at FROM auditar_sst.cipa_member_observations WHERE company_id=c ORDER BY created_at DESC,id LIMIT 100)x; RETURN jsonb_build_object('ok',true,'items',o); END $$;


ALTER FUNCTION auditar_sst.cipa_staff_observations(c uuid) OWNER TO neondb_owner;

--

-- Name: cipa_staff_overview_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_staff_overview_v1(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); elections jsonb; mandates jsonb;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e."opensAt" DESC,e.id),'[]'::jsonb) INTO elections FROM (
  SELECT id,title,status,opens_at AS "opensAt",closes_at AS "closesAt",
   (SELECT count(*) FROM auditar_sst.cipa_ballot_candidates x WHERE x.election_id=b.id) AS candidates
  FROM auditar_sst.cipa_ballot_elections b WHERE company_id=c ORDER BY opens_at DESC,id LIMIT 100
 ) e;
 SELECT coalesce(jsonb_agg(to_jsonb(m) ORDER BY m."endsOn" DESC,m."mandateId"),'[]'::jsonb) INTO mandates FROM (
  SELECT mandate_id AS "mandateId",mandate_title AS title,starts_on AS "startsOn",ends_on AS "endsOn",
   count(*) FILTER (WHERE active) AS "activeLinks"
  FROM auditar_sst.cipa_member_links WHERE company_id=c
  GROUP BY mandate_id,mandate_title,starts_on,ends_on ORDER BY ends_on DESC,mandate_id LIMIT 100
 ) m;
 RETURN jsonb_build_object('ok',true,'elections',elections,'mandateLinks',mandates,'limit',100,'source','existing_neon_records');
END $$;


ALTER FUNCTION auditar_sst.cipa_staff_overview_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: cipa_staff_review(uuid, uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_staff_review(p_company uuid, p_id uuid, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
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
RETURN jsonb_build_object('ok',true,'id',o.id,'status',o.status,'reviewId',o.review_id); END $$;


ALTER FUNCTION auditar_sst.cipa_staff_review(p_company uuid, p_id uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: cipa_work_actions_v1(uuid, uuid, text, uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.cipa_work_actions_v1(c uuid, m uuid, mode text, aid uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; old auditar_sst.cipa_work_actions_v1%ROWTYPE; saved auditar_sst.cipa_work_actions_v1%ROWTYPE; mid uuid; mr bigint; b bigint; ttl text; descr text; resp text; due date; pri text; st text; note text; items jsonb; allowed boolean; event_kind text;
BEGIN
 IF a IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'list' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
 staff:=coalesce(auditar_sst.staff_access(a,c),false) AND coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false);
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_mandates_v1 WHERE company_id=c AND id=m) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  IF NOT staff AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_meetings_v1 mt WHERE mt.company_id=c AND mt.mandate_id=m AND auditar_sst.cipa_is_attendance_validator_v1(c,mt.id,a)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.due_on,x.id),'[]'::jsonb) INTO items FROM (
   SELECT id,meeting_id,minutes_revision,title,description,responsible,due_on,priority,status,evidence_note,review_note,revision,
   (due_on<(now() AT TIME ZONE 'America/Fortaleza')::date AND status NOT IN ('verified','cancelled')) AS overdue
   FROM auditar_sst.cipa_work_actions_v1 WHERE company_id=c AND mandate_id=m AND (staff OR auditar_sst.cipa_is_attendance_validator_v1(c,meeting_id,a)) ORDER BY due_on,id LIMIT 201
  ) x;
  IF jsonb_array_length(items)>200 THEN RAISE EXCEPTION 'pilot limit' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'items',items,'limit',200);
 END IF;
 IF aid IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR mode NOT IN ('create','progress','review') THEN RAISE EXCEPTION 'invalid action' USING ERRCODE='22023'; END IF;
 IF jsonb_typeof(p->'baseVersion') IS DISTINCT FROM 'number' OR coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 b:=(p->>'baseVersion')::bigint;
 IF b>9007199254740990 THEN RAISE EXCEPTION 'invalid version' USING ERRCODE='22023'; END IF;
 SELECT * INTO old FROM auditar_sst.cipa_work_actions_v1 WHERE company_id=c AND id=aid;
 IF old.id IS NOT NULL AND old.mandate_id<>m THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='create' THEN
  IF (p-ARRAY['baseVersion','meetingId','minutesRevision','title','description','responsible','dueOn','priority'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  IF jsonb_typeof(p->'minutesRevision') IS DISTINCT FROM 'number' OR coalesce(p->>'minutesRevision','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid minutes version' USING ERRCODE='22023'; END IF;
  mid:=(p->>'meetingId')::uuid; mr:=(p->>'minutesRevision')::bigint;
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_meetings_v1 mt JOIN auditar_sst.cipa_minutes_v1 ata ON ata.company_id=mt.company_id AND ata.meeting_id=mt.id WHERE mt.company_id=c AND mt.mandate_id=m AND mt.id=mid AND ata.revision=mr AND ata.status='validated') THEN RAISE EXCEPTION 'validated minutes required' USING ERRCODE='23514'; END IF;
  IF NOT staff AND NOT auditar_sst.cipa_is_attendance_validator_v1(c,mid,a) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  ttl:=btrim(p->>'title'); descr:=btrim(p->>'description'); resp:=btrim(p->>'responsible'); pri:=p->>'priority';
  IF ttl IS NULL OR length(ttl) NOT BETWEEN 1 AND 300 OR descr IS NULL OR length(descr) NOT BETWEEN 1 AND 6000 OR resp IS NULL OR length(resp) NOT BETWEEN 1 AND 200 OR pri IS NULL OR pri NOT IN ('low','medium','high','urgent') OR coalesce(p->>'dueOn','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'invalid action fields' USING ERRCODE='22023'; END IF;
  due:=(p->>'dueOn')::date;
  IF old.id IS NOT NULL THEN
   IF old.meeting_id=mid AND old.minutes_revision=mr AND old.title=ttl AND old.description=descr AND old.responsible=resp AND old.due_on=due AND old.priority=pri THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   RAISE EXCEPTION 'action exists' USING ERRCODE='23514';
  END IF;
  IF b<>0 OR (SELECT count(*) FROM auditar_sst.cipa_work_actions_v1 WHERE company_id=c AND mandate_id=m)>=200 THEN RAISE EXCEPTION 'conflict or limit' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.cipa_work_actions_v1(company_id,mandate_id,id,meeting_id,minutes_revision,title,description,responsible,due_on,priority,status,revision,updated_by)
  VALUES(c,m,aid,mid,mr,ttl,descr,resp,due,pri,'open',1,a) RETURNING * INTO saved;
  event_kind:='created';
 ELSE
  IF old.id IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  IF mode='progress' THEN
   IF NOT auditar_sst.cipa_is_attendance_validator_v1(c,old.meeting_id,a) THEN RAISE EXCEPTION 'designated member required' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion','status','evidenceNote'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   st:=p->>'status'; note:=btrim(coalesce(p->>'evidenceNote',''));
   IF st IS NULL OR st NOT IN ('in_progress','review_requested') OR length(note)>4000 OR (st='review_requested' AND note='') THEN RAISE EXCEPTION 'invalid progress' USING ERRCODE='22023'; END IF;
   IF old.status=st AND old.evidence_note=note THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   IF old.revision<>b OR old.status NOT IN ('open','in_progress') THEN RAISE EXCEPTION 'action conflict' USING ERRCODE='23514'; END IF;
   UPDATE auditar_sst.cipa_work_actions_v1 SET status=st,evidence_note=note,revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=aid RETURNING * INTO saved;
   event_kind:='member_progress';
  ELSE
   IF NOT staff THEN RAISE EXCEPTION 'technical review required' USING ERRCODE='42501'; END IF;
   IF (p-ARRAY['baseVersion','decision','reviewNote'])<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
   st:=CASE p->>'decision' WHEN 'verify' THEN 'verified' WHEN 'return' THEN 'in_progress' WHEN 'cancel' THEN 'cancelled' ELSE NULL END;
   note:=btrim(coalesce(p->>'reviewNote',''));
   IF st IS NULL OR length(note) NOT BETWEEN 1 AND 4000 THEN RAISE EXCEPTION 'review reason required' USING ERRCODE='22023'; END IF;
   IF old.status=st AND old.review_note=note AND old.revision=b+1 THEN RETURN jsonb_build_object('ok',true,'item',to_jsonb(old)-ARRAY['company_id','updated_by']); END IF;
   IF old.revision<>b OR old.status IN ('verified','cancelled') OR (st<>'cancelled' AND old.status<>'review_requested') THEN RAISE EXCEPTION 'review conflict' USING ERRCODE='23514'; END IF;
   UPDATE auditar_sst.cipa_work_actions_v1 SET status=st,review_note=note,revision=b+1,updated_by=a,updated_at=now() WHERE company_id=c AND id=aid RETURNING * INTO saved;
   event_kind:='technical_review';
  END IF;
 END IF;
 INSERT INTO auditar_sst.cipa_work_action_events_v1(company_id,action_id,revision,actor_id,event_type,snapshot)
 VALUES(c,aid,saved.revision,a,event_kind,to_jsonb(saved));
 RETURN jsonb_build_object('ok',true,'item',to_jsonb(saved)-ARRAY['company_id','updated_by']);
END $_$;


ALTER FUNCTION auditar_sst.cipa_work_actions_v1(c uuid, m uuid, mode text, aid uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: client_findings_filter_v1(uuid, text, text, integer, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.client_findings_filter_v1(c uuid, classification text DEFAULT NULL::text, s text DEFAULT NULL::text, lim integer DEFAULT 100, off integer DEFAULT 0) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); p text; rows_ jsonb; n bigint; counts jsonb;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente' AND permissions->'naoConformidades'='true'::jsonb) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 p:=auditar_sst.report_priority_v1(classification);
 IF (classification IS NOT NULL AND p IS NULL) OR (s IS NOT NULL AND s NOT IN ('open','awaiting_validation','resolved')) OR lim IS NULL OR lim NOT BETWEEN 1 AND 200 OR off IS NULL OR off NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid filter' USING ERRCODE='22023'; END IF;
 SELECT count(*) INTO n FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND (p IS NULL OR f.priority=p) AND (s IS NULL OR f.status=s);
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.updated_at DESC,x.id),'[]') INTO rows_ FROM (
 SELECT f.id,f.inspection_id,f.title,f.description,f.recommendation,f.priority,CASE f.priority WHEN 'critical' THEN 'Imediata' WHEN 'high' THEN 'Alta' WHEN 'medium' THEN 'Média' WHEN 'low' THEN 'Baixa' END AS classification,f.status,f.due_at,f.updated_at,i.site,CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i.id AND e.status='published') THEN 'external_report' ELSE 'inspection' END AS source
 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND (p IS NULL OR f.priority=p) AND (s IS NULL OR f.status=s) ORDER BY f.updated_at DESC,f.id LIMIT lim OFFSET off)x;
 SELECT jsonb_build_object('immediate',count(*) FILTER(WHERE f.priority='critical'),'high',count(*) FILTER(WHERE f.priority='high'),'medium',count(*) FILTER(WHERE f.priority='medium'),'low',count(*) FILTER(WHERE f.priority='low')) INTO counts FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND (s IS NULL OR f.status=s);
 RETURN jsonb_build_object('ok',true,'companyId',c,'items',rows_,'total',n,'counts',counts,'offset',off,'limit',lim);
END $$;


ALTER FUNCTION auditar_sst.client_findings_filter_v1(c uuid, classification text, s text, lim integer, off integer) OWNER TO neondb_owner;

--

-- Name: client_panel_catalog_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.client_panel_catalog_v1(c uuid DEFAULT NULL::uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE actor uuid:=auditar_sst.actor_id(); access_row auditar_sst.legacy_user_access%ROWTYPE; perms jsonb; companies jsonb; item jsonb; total int;
BEGIN
 SELECT * INTO access_row FROM auditar_sst.legacy_user_access WHERE identity_id=actor AND legacy_active AND legacy_role='cliente';
 IF NOT FOUND THEN RAISE EXCEPTION 'client access required' USING ERRCODE='42501'; END IF;
 SELECT jsonb_object_agg(k,coalesce(access_row.permissions->k='true'::jsonb,false)) INTO perms
 FROM unnest(ARRAY['indicadores','naoConformidades','acoesCorretivas','relatorios','enviarEvidencia','tratativas']) k;
 IF c IS NULL THEN
  SELECT count(*)::int INTO total FROM auditar_sst.memberships m JOIN auditar_sst.companies co ON co.id=m.company_id
   WHERE m.identity_id=actor AND m.active AND co.active AND m.role IN ('client','company_admin');
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.id),'[]'::jsonb) INTO companies FROM (
   SELECT co.id,co.name,coalesce(co.cnpj,'') AS cnpj,perms AS permissions
   FROM auditar_sst.memberships m JOIN auditar_sst.companies co ON co.id=m.company_id
   WHERE m.identity_id=actor AND m.active AND co.active AND m.role IN ('client','company_admin')
   ORDER BY co.name,co.id LIMIT 200)x;
  RETURN jsonb_build_object('ok',true,'protocol','client-panel-v1','companies',companies,'total',total,'truncated',total>200,'profile',jsonb_build_object('name',(SELECT display_name FROM auditar_sst.identities WHERE id=actor),'role','cliente'));
 END IF;
 SELECT jsonb_build_object('id',co.id,'name',co.name,'cnpj',coalesce(co.cnpj,''),'permissions',perms) INTO item
 FROM auditar_sst.companies co JOIN auditar_sst.memberships m ON m.company_id=co.id
 WHERE co.id=c AND co.active AND m.identity_id=actor AND m.active AND m.role IN ('client','company_admin');
 IF item IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF perms->'indicadores'='true'::jsonb THEN
  item:=item||jsonb_build_object('summary',jsonb_build_object(
   'inspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c AND i.status='published'),
   'open',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='open'),
   'awaitingValidation',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='awaiting_validation'),
   'resolved',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='resolved'),
   'overdue',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='open' AND f.due_at<now())
  ));
 END IF;
 IF perms->'naoConformidades'='true'::jsonb THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.updated_at DESC,x.id),'[]'::jsonb) INTO companies FROM (
   SELECT f.id,f.inspection_id,f.title,f.description,f.recommendation,f.priority,f.status,f.due_at,f.updated_at,i.site
   FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
   WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' ORDER BY f.updated_at DESC,f.id LIMIT 201)x;
  item:=item||jsonb_build_object('findings',CASE WHEN jsonb_array_length(companies)>200 THEN companies-200 ELSE companies END,'findingsTruncated',jsonb_array_length(companies)>200);
 END IF;
 IF perms->'relatorios'='true'::jsonb THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.inspected_at DESC,x.id),'[]'::jsonb) INTO companies FROM (
   SELECT i.id,i.title,i.site,i.inspected_at,i.updated_at FROM auditar_sst.inspections i WHERE i.company_id=c AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 201)x;
  item:=item||jsonb_build_object('inspections',CASE WHEN jsonb_array_length(companies)>200 THEN companies-200 ELSE companies END,'inspectionsTruncated',jsonb_array_length(companies)>200);
 END IF;
 RETURN jsonb_build_object('ok',true,'protocol','client-panel-v1','company',item,'source','published_only');
END $$;


ALTER FUNCTION auditar_sst.client_panel_catalog_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: company_followup_v1(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.company_followup_v1(c uuid, params jsonb DEFAULT '{}'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); role_ text:=auditar_sst.company_role(c); staff boolean; can_nc boolean; can_ind boolean; can_reports boolean; from_ date; to_ date; site_ text; priority_ text; status_ text; source_ text; lim int; off_ int; result jsonb;
BEGIN
 staff:=(coalesce(role_ IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) AND auditar_sst.staff_access(a,c);
 SELECT staff OR coalesce(l.permissions->'naoConformidades'='true'::jsonb,false),staff OR coalesce(l.permissions->'indicadores'='true'::jsonb,false),staff OR coalesce(l.permissions->'relatorios'='true'::jsonb,false)
 INTO can_nc,can_ind,can_reports FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND (staff OR (l.legacy_role='cliente' AND role_ IN ('client','company_admin')));
 IF a IS NULL OR NOT coalesce(can_nc,false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(params) IS DISTINCT FROM 'object' OR (params-ARRAY['from','to','site','classification','status','source','limit','offset'])<>'{}'::jsonb OR octet_length(params::text)>4096 THEN RAISE EXCEPTION 'invalid filters' USING ERRCODE='22023'; END IF;
 IF (params?'from' AND coalesce(params->>'from','') !~ '^\d{4}-\d{2}-\d{2}$') OR (params?'to' AND coalesce(params->>'to','') !~ '^\d{4}-\d{2}-\d{2}$') THEN RAISE EXCEPTION 'invalid dates' USING ERRCODE='22023'; END IF;
 to_:=coalesce((params->>'to')::date,(now() AT TIME ZONE 'America/Fortaleza')::date);
 from_:=coalesce((params->>'from')::date,to_-364);
 IF to_<from_ OR to_-from_>730 THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
 site_:=nullif(lower(regexp_replace(btrim(coalesce(params->>'site','')),'[[:space:]]+',' ','g')),'');
 priority_:=auditar_sst.report_priority_v1(params->>'classification');
 status_:=params->>'status';source_:=params->>'source';
 IF length(site_)>500 OR (params?'classification' AND priority_ IS NULL) OR (params?'status' AND coalesce(status_,'') NOT IN ('open','awaiting_validation','resolved','overdue')) OR (params?'source' AND coalesce(source_,'') NOT IN ('inspection','external_report')) OR coalesce(params->>'limit','100') !~ '^[0-9]{1,3}$' OR coalesce(params->>'offset','0') !~ '^[0-9]{1,6}$' THEN RAISE EXCEPTION 'invalid filters' USING ERRCODE='22023'; END IF;
 lim:=coalesce((params->>'limit')::int,100);off_:=coalesce((params->>'offset')::int,0);
 IF lim NOT BETWEEN 1 AND 200 OR off_ NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid page' USING ERRCODE='22023'; END IF;
 WITH base AS MATERIALIZED (
  SELECT f.id,f.inspection_id,f.title,f.description,f.recommendation,f.priority,f.status,f.due_at,f.updated_at,i.site,i.inspected_at,
  lower(regexp_replace(btrim(coalesce(i.site,'')),'[[:space:]]+',' ','g')) site_key,
  lower(regexp_replace(btrim(f.title),'[[:space:]]+',' ','g')) title_key,
  CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i.id AND e.status='published') THEN 'external_report' ELSE 'inspection' END source
  FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
  WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND i.inspected_at >= (from_::timestamp AT TIME ZONE 'America/Fortaleza') AND i.inspected_at < ((to_+1)::timestamp AT TIME ZONE 'America/Fortaleza')
 ), history AS (
  SELECT site_key,title_key,count(DISTINCT inspection_id) visits FROM base WHERE site_key<>'' AND title_key<>'' GROUP BY site_key,title_key HAVING count(DISTINCT inspection_id)>1
 ), selected AS MATERIALIZED (
  SELECT b.*,coalesce(h.visits,0) possible_recurrence_visits FROM base b LEFT JOIN history h USING(site_key,title_key)
  WHERE (site_ IS NULL OR b.site_key=site_) AND (source_ IS NULL OR b.source=source_) AND (priority_ IS NULL OR b.priority=priority_) AND (status_ IS NULL OR b.status=status_ OR (status_='overdue' AND b.status='open' AND b.due_at<now()))
 ), page AS (
  SELECT id,inspection_id,title,description,recommendation,priority,CASE priority WHEN 'critical' THEN 'Imediata' WHEN 'high' THEN 'Alta' WHEN 'medium' THEN 'Média' WHEN 'low' THEN 'Baixa' END classification,status,due_at,updated_at,site,inspected_at,source,possible_recurrence_visits
  FROM selected ORDER BY updated_at DESC,id LIMIT lim OFFSET off_
 )
 SELECT jsonb_build_object('ok',true,'companyId',c,'protocol','company-followup-v1','from',from_,'to',to_,'total',(SELECT count(*) FROM selected),'limit',lim,'offset',off_,
  'items',(SELECT coalesce(jsonb_agg(to_jsonb(page) ORDER BY updated_at DESC,id),'[]') FROM page),
  'summary',CASE WHEN can_ind THEN (SELECT jsonb_build_object('total',count(*),'open',count(*) FILTER(WHERE status='open'),'awaitingValidation',count(*) FILTER(WHERE status='awaiting_validation'),'resolved',count(*) FILTER(WHERE status='resolved'),'overdue',count(*) FILTER(WHERE status='open' AND due_at<now()),'immediate',count(*) FILTER(WHERE priority='critical'),'high',count(*) FILTER(WHERE priority='high'),'medium',count(*) FILTER(WHERE priority='medium'),'low',count(*) FILTER(WHERE priority='low'),'possibleRecurrences',count(*) FILTER(WHERE possible_recurrence_visits>1),'external',count(*) FILTER(WHERE source='external_report')) FROM selected) ELSE NULL END,
  'reportPermission',can_reports,'recurrenceMethod','same normalized title and site, distinct published inspections in selected period; not confirmed') INTO result;
 RETURN result;
END $_$;


ALTER FUNCTION auditar_sst.company_followup_v1(c uuid, params jsonb) OWNER TO neondb_owner;

--

-- Name: company_role(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.company_role(p_company uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT m.role FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id WHERE m.company_id=p_company AND m.identity_id=auditar_sst.actor_id() AND m.active AND c.active $$;


ALTER FUNCTION auditar_sst.company_role(p_company uuid) OWNER TO neondb_owner;

--

-- Name: correction_media_object_v1(uuid, uuid, uuid, text, text, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.correction_media_object_v1(c uuid, fid uuid, cid uuid, k text, mode text, h text DEFAULT NULL::text, n integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.finding_correction_photos_v1%ROWTYPE; row_ auditar_sst.correction_media_objects_v1%ROWTYPE; sz integer; total bigint; company_total bigint;
BEGIN
 -- Copy is staff-only; original client submission and technical review remain unchanged.
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR fid IS NULL OR cid IS NULL OR k IS NULL OR k NOT IN ('before','after') OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761208,52);
  IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT z.* INTO src FROM auditar_sst.finding_correction_photos_v1 z JOIN auditar_sst.corrections x ON x.company_id=z.company_id AND x.id=z.correction_id
 JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE z.company_id=c AND z.correction_id=cid AND z.kind=k AND x.finding_id=fid AND f.status<>'archived' AND i.status='published' AND z.created_at>=timestamptz '2026-12-08 16:16:39+00';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible correction photo not found' USING ERRCODE='P0002'; END IF;
 sz:=octet_length(src.data);
 IF mode<>'metadata' AND (h IS DISTINCT FROM src.sha256 OR n IS DISTINCT FROM sz) THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO row_ FROM auditar_sst.correction_media_objects_v1 WHERE company_id=c AND correction_id=cid AND kind=k;
 IF row_.correction_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM src.sha256 OR row_.size_bytes IS DISTINCT FROM sz) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 IF mode='reserve' AND row_.correction_id IS NULL THEN
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.correction_media_objects_v1;
  IF total+n>536870912 OR company_total+n>52428800 THEN RAISE EXCEPTION 'correction quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.correction_media_objects_v1(company_id,correction_id,kind,sha256,size_bytes,reserved_by) VALUES(c,cid,k,h,n,a) RETURNING * INTO row_;
 END IF;
 IF mode='record_verified' THEN
  IF row_.correction_id IS NULL THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;
  IF row_.verified_at IS NULL THEN UPDATE auditar_sst.correction_media_objects_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND correction_id=cid AND kind=k RETURNING * INTO row_; END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'correctionId',cid,'kind',k,'sha256',src.sha256,'mime','image/jpeg','size',sz,'objectKey','companies/'||c::text||'/findings/'||fid::text||'/corrections/'||cid::text||'/'||k||'/'||src.sha256||'.jpg','reserved',row_.correction_id IS NOT NULL,'verified',row_.verified_at IS NOT NULL);
END $$;


ALTER FUNCTION auditar_sst.correction_media_object_v1(c uuid, fid uuid, cid uuid, k text, mode text, h text, n integer) OWNER TO neondb_owner;

--

-- Name: device_session(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.device_session() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); profile record; companies jsonb;
BEGIN
 SELECT i.auth_subject,i.display_name,l.legacy_user_id,l.legacy_role,l.all_companies INTO profile
 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject
 WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico')
 AND u."emailVerified" AND NOT coalesce(u.banned,false)
 AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0);
 IF NOT FOUND THEN RAISE EXCEPTION 'device access denied' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'legacyId',c.legacy_id,'role',m.role,'cnpj',c.cnpj,'city',c.city,'uf',c.uf) ORDER BY c.name,c.id),'[]'::jsonb)
 INTO companies FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
 WHERE m.identity_id=a AND m.active AND m.role IN ('technician','auditar_admin');
 RETURN jsonb_build_object('ok',true,'account',profile.auth_subject,'legacyUserId',profile.legacy_user_id,'name',profile.display_name,'role',profile.legacy_role,'companies',companies,'requiresCompanyAssignment',jsonb_array_length(companies)=0,'globalLegacyAccess',profile.all_companies);
END $$;


ALTER FUNCTION auditar_sst.device_session() OWNER TO neondb_owner;

--

-- Name: device_sync_pull(uuid, bigint, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.device_sync_pull(p_company uuid, p_since bigint, p_limit integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE r text:=auditar_sst.company_role(p_company); v bigint; c bigint; changes jsonb;
BEGIN
IF r IS NULL OR r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_since IS NULL OR p_since<0 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 500 THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
PERFORM 1 FROM auditar_sst.companies WHERE id=p_company FOR SHARE;
SELECT coalesce(max(server_version),0) INTO v FROM auditar_sst.device_records WHERE company_id=p_company;
IF p_since>v THEN RAISE EXCEPTION 'cursor conflict' USING ERRCODE='23514'; END IF;
SELECT coalesce(max(server_version),p_since),coalesce(jsonb_agg(jsonb_build_object('table',table_name,'id',record_id,'serverVersion',server_version,'deleted',deleted,'payload',payload,'sourceDevice',source_device,'sourcePlatform',source_platform,'updatedAt',updated_at,'companyId',company_id) ORDER BY server_version),'[]') INTO c,changes FROM (SELECT * FROM auditar_sst.device_records WHERE company_id=p_company AND server_version>p_since ORDER BY server_version LIMIT p_limit) s;
RETURN jsonb_build_object('ok',true,'version',v,'nextSinceVersion',c,'hasMore',c<v,'changes',changes);
END $$;


ALTER FUNCTION auditar_sst.device_sync_pull(p_company uuid, p_since bigint, p_limit integer) OWNER TO neondb_owner;

--

-- Name: device_sync_push(uuid, text, text, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.device_sync_push(p_company uuid, p_device text, p_platform text, p_operation uuid, p_hash text, p_changes jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(p_company); c jsonb; t text; k text; d boolean; base bigint; local_v bigint; pl jsonb; v bigint; current_row auditar_sst.device_records%ROWTYPE; prior auditar_sst.sync_operations%ROWTYPE; accepted jsonb:='[]'; conflicts jsonb:='[]'; result jsonb; legacy text;
BEGIN
IF a IS NULL OR r IS NULL OR r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_device IS NULL OR length(btrim(p_device)) NOT BETWEEN 1 AND 200 OR p_platform IS NULL OR p_platform NOT IN ('android','windows','web') OR p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' OR p_changes IS NULL OR jsonb_typeof(p_changes)<>'array' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
IF jsonb_array_length(p_changes)>250 OR octet_length(p_changes::text)>1000000 THEN RAISE EXCEPTION 'batch too large' USING ERRCODE='22023'; END IF;
-- Web writes remain denied unless a specific company is approved in this QA database.
IF p_platform='web' AND NOT EXISTS(SELECT 1 FROM auditar_sst.web_sync_company_gate_v1 WHERE company_id=p_company AND enabled) THEN RAISE EXCEPTION 'web sync not enabled' USING ERRCODE='42501'; END IF;
SELECT legacy_id INTO legacy FROM auditar_sst.companies WHERE id=p_company FOR UPDATE;
IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT * INTO prior FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=a AND operation_id=p_operation;
IF FOUND THEN IF prior.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN prior.response; END IF;
SELECT coalesce(max(server_version),0) INTO v FROM auditar_sst.device_records WHERE company_id=p_company;
FOR c IN SELECT value FROM jsonb_array_elements(p_changes) LOOP
 t:=c->>'table'; k:=c->>'id'; pl:=c->'payload';
 IF jsonb_typeof(c)<>'object' OR t IS NULL OR t NOT IN ('companies','company_units','worksites','sectors','workers','training_controls','training_requirements','pgr_documents','company_roles','checklist_templates','checklist_items','cipa_elections','cipa_candidates','cipa_voters','inspections','answers','non_conformities','action_plans','sst_records','evidence_photos','completion_photos','media_assets') OR k IS NULL OR length(btrim(k)) NOT BETWEEN 1 AND 200 OR jsonb_typeof(c->'deleted') IS DISTINCT FROM 'boolean' OR coalesce(c->>'baseServerVersion','') !~ '^[0-9]{1,16}$' OR coalesce(c->>'localVersion','') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 d:=(c->>'deleted')::boolean; base:=(c->>'baseServerVersion')::bigint; local_v:=(c->>'localVersion')::bigint;
 IF base>9007199254740991 OR local_v>9007199254740991 OR (NOT d AND (jsonb_typeof(pl) IS DISTINCT FROM 'object' OR octet_length(pl::text)>45000)) THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 IF (c ? 'companyId' AND coalesce(c->>'companyId','') NOT IN (p_company::text,coalesce(legacy,p_company::text))) OR (NOT d AND pl ? 'company_id' AND coalesce(pl->>'company_id','') NOT IN (p_company::text,coalesce(legacy,p_company::text))) OR (NOT d AND pl ? 'companyId' AND coalesce(pl->>'companyId','') NOT IN (p_company::text,coalesce(legacy,p_company::text))) THEN RAISE EXCEPTION 'scope mismatch' USING ERRCODE='42501'; END IF;
 IF t='companies' AND k NOT IN (p_company::text,coalesce(legacy,p_company::text)) THEN RAISE EXCEPTION 'scope mismatch' USING ERRCODE='42501'; END IF;
 SELECT * INTO current_row FROM auditar_sst.device_records WHERE company_id=p_company AND table_name=t AND record_id=k;
 IF base<>coalesce(current_row.server_version,0) THEN
 conflicts:=conflicts||jsonb_build_array(jsonb_build_object('table',t,'id',k,'serverVersion',coalesce(current_row.server_version,0),'deleted',coalesce(current_row.deleted,false),'payload',current_row.payload,'localVersion',local_v,'baseServerVersion',base)); CONTINUE;
 END IF;
 v:=v+1;
 INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,server_version,deleted,payload,source_device,source_platform,updated_by) VALUES(p_company,t,k,v,d,CASE WHEN d THEN NULL ELSE pl END,p_device,p_platform,a)
 ON CONFLICT(company_id,table_name,record_id) DO UPDATE SET server_version=excluded.server_version,deleted=excluded.deleted,payload=excluded.payload,source_device=excluded.source_device,source_platform=excluded.source_platform,updated_at=now(),updated_by=excluded.updated_by;
 accepted:=accepted||jsonb_build_array(jsonb_build_object('table',t,'id',k,'localVersion',local_v,'serverVersion',v));
END LOOP;
result:=jsonb_build_object('ok',true,'accepted',jsonb_array_length(accepted),'processed',jsonb_array_length(p_changes),'version',v,'acceptedChanges',accepted,'conflicts',conflicts);
INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(p_company,a,p_operation,p_hash,result);
RETURN result;
END $_$;


ALTER FUNCTION auditar_sst.device_sync_push(p_company uuid, p_device text, p_platform text, p_operation uuid, p_hash text, p_changes jsonb) OWNER TO neondb_owner;

--

-- Name: document_download(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.document_download(p_company uuid, p_document uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT jsonb_build_object('objectKey',d.object_key,'mimeType',d.mime_type,'sha256',d.sha256,'sizeBytes',d.size_bytes) FROM auditar_sst.documents d WHERE d.company_id=p_company AND d.id=p_document AND d.status='verified' AND auditar_sst.company_role(p_company) IS NOT NULL AND ((d.inspection_id IS NOT NULL AND auditar_sst.can_view_inspection(p_company,d.inspection_id)) OR (d.finding_id IS NOT NULL AND auditar_sst.can_view_finding(p_company,d.finding_id)) OR (d.correction_id IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.corrections c WHERE c.company_id=p_company AND c.id=d.correction_id AND auditar_sst.can_view_finding(c.company_id,c.finding_id)))) AND (auditar_sst.company_role(p_company) IN ('technician','auditar_admin') OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=auditar_sst.actor_id() AND l.permissions->'relatorios'='true'::jsonb)) $$;


ALTER FUNCTION auditar_sst.document_download(p_company uuid, p_document uuid) OWNER TO neondb_owner;

--

-- Name: enqueue_treatment_notification(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.enqueue_treatment_notification() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE typ text:=NEW.event->>'type';
BEGIN
INSERT INTO auditar_sst.treatment_notification_queue(company_id,topic_id,request_id,recipient_id,event_type)
SELECT NEW.company_id,NEW.topic_id,NEW.request_id,p.identity_id,typ FROM auditar_sst.treatment_notification_preferences p JOIN auditar_sst.identities i ON i.id=p.identity_id AND i.active JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active JOIN neon_auth."user" n ON n.id::text=i.auth_subject AND n."emailVerified" WHERE p.company_id=NEW.company_id AND p.enabled AND p.identity_id<>NEW.actor_id AND p.updated_at<=NEW.created_at AND ((l.all_companies AND l.legacy_role IN ('admin','tecnico')) OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=NEW.company_id AND m.identity_id=i.id AND m.active)) AND (l.legacy_role<>'cliente' OR (l.permissions->'tratativas'='true'::jsonb AND (NEW.topic_id='GERAL' OR l.permissions->'naoConformidades'='true'::jsonb))) AND ((NEW.actor_role='cliente' AND l.legacy_role IN ('admin','tecnico') AND ((typ='informar_correcao' AND p.correcoes) OR (typ='pedido_apoio' AND p.apoio))) OR (NEW.actor_role IN ('admin','tecnico') AND l.legacy_role='cliente' AND ((typ IN ('resposta_tecnica','solicitar_verificacao','revisao_tecnica') AND p.respostas) OR (typ='eficacia_confirmada' AND p.validacoes)))) ON CONFLICT DO NOTHING;
RETURN NEW; END $$;


ALTER FUNCTION auditar_sst.enqueue_treatment_notification() OWNER TO neondb_owner;

--

-- Name: epi_adjust(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.epi_adjust(c uuid, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ DECLARE a uuid:=auditar_sst.require_epi_staff(c); k text:=p->>'id'; e text:=p->>'epiId'; d numeric:=(p->>'delta')::numeric; old auditar_sst.epi_movements%ROWTYPE; BEGIN IF k IS NULL OR length(k) NOT BETWEEN 1 AND 200 OR k LIKE 'delivery:%' OR d IS NULL OR d=0 OR abs(d)>999999 OR scale(d)>3 THEN RAISE EXCEPTION 'invalid movement' USING ERRCODE='22023'; END IF; PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; SELECT * INTO old FROM auditar_sst.epi_movements WHERE company_id=c AND id=k; IF FOUND THEN IF old.epi_id=e AND old.delta=d AND old.delivery_id IS NULL THEN RETURN jsonb_build_object('ok',true,'duplicate',true); END IF; RAISE EXCEPTION 'movement conflict' USING ERRCODE='23505'; END IF; INSERT INTO auditar_sst.epi_movements(company_id,epi_id,id,delta,created_by) VALUES(c,e,k,d,a); RETURN jsonb_build_object('ok',true,'id',k); END $$;


ALTER FUNCTION auditar_sst.epi_adjust(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: epi_deliver(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.epi_deliver(c uuid, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_epi_staff(c); k text:=p->>'id'; w text:=p->>'workerId'; items jsonb:=p->'items'; normalized jsonb; f jsonb; q numeric; e text; old auditar_sst.epi_deliveries%ROWTYPE; BEGIN
IF k IS NULL OR length(k) NOT BETWEEN 1 AND 200 OR w IS NULL OR length(w) NOT BETWEEN 1 AND 200 OR jsonb_typeof(items) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid delivery' USING ERRCODE='22023'; END IF;
IF jsonb_array_length(items) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'invalid items' USING ERRCODE='22023'; END IF;
FOR f IN SELECT value FROM jsonb_array_elements(items) LOOP e:=f->>'epiId'; q:=(f->>'qty')::numeric; IF e IS NULL OR length(e) NOT BETWEEN 1 AND 200 OR q IS NULL OR q<=0 OR q>999999 OR scale(q)>3 THEN RAISE EXCEPTION 'invalid quantity' USING ERRCODE='22023'; END IF; END LOOP;
SELECT jsonb_agg(jsonb_build_object('epiId',x.epi,'qty',x.qty) ORDER BY x.epi) INTO normalized FROM (SELECT value->>'epiId' epi,sum((value->>'qty')::numeric) qty FROM jsonb_array_elements(items) GROUP BY 1)x;
PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
SELECT * INTO old FROM auditar_sst.epi_deliveries WHERE company_id=c AND id=k;
IF FOUND THEN IF old.worker_id=w AND old.items=normalized THEN RETURN jsonb_build_object('ok',true,'id',k,'duplicate',true); END IF; RAISE EXCEPTION 'delivery conflict' USING ERRCODE='23505'; END IF;
IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='workers' AND record_id=w AND NOT deleted) THEN RAISE EXCEPTION 'worker not found' USING ERRCODE='23514'; END IF;
INSERT INTO auditar_sst.epi_deliveries(company_id,id,worker_id,items,created_by) VALUES(c,k,w,normalized,a);
FOR f IN SELECT value FROM jsonb_array_elements(normalized) LOOP e:=f->>'epiId'; q:=(f->>'qty')::numeric; INSERT INTO auditar_sst.epi_movements(company_id,epi_id,id,delivery_id,delta,created_by) VALUES(c,e,'delivery:'||encode(sha256(convert_to(jsonb_build_array(k,e)::text,'UTF8')),'hex'),k,-q,a); END LOOP;
RETURN jsonb_build_object('ok',true,'id',k,'movements',jsonb_array_length(normalized)); END $$;


ALTER FUNCTION auditar_sst.epi_deliver(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: epi_save(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.epi_save(c uuid, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ DECLARE a uuid:=auditar_sst.require_epi_staff(c); k text:=p->>'id'; n text:=btrim(p->>'name'); m numeric:=coalesce((p->>'minimum')::numeric,5); BEGIN IF k IS NULL OR length(k) NOT BETWEEN 1 AND 200 OR n IS NULL OR length(n) NOT BETWEEN 1 AND 300 OR m<0 OR m>999999 OR scale(m)>3 OR length(coalesce(p->>'ca',''))>40 THEN RAISE EXCEPTION 'invalid epi' USING ERRCODE='22023'; END IF; INSERT INTO auditar_sst.epi_catalog(company_id,id,name,ca,minimum) VALUES(c,k,n,p->>'ca',m) ON CONFLICT(company_id,id) DO UPDATE SET name=excluded.name,ca=excluded.ca,minimum=excluded.minimum; RETURN jsonb_build_object('ok',true,'id',k); END $$;


ALTER FUNCTION auditar_sst.epi_save(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: epi_status(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.epi_status(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ DECLARE a uuid:=auditar_sst.require_epi_staff(c); result jsonb; BEGIN SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name,x.id),'[]') INTO result FROM (SELECT e.id,e.name,e.ca,e.minimum,coalesce(sum(m.delta),0) balance,coalesce(sum(m.delta),0)<e.minimum AS below_minimum FROM auditar_sst.epi_catalog e LEFT JOIN auditar_sst.epi_movements m ON m.company_id=e.company_id AND m.epi_id=e.id WHERE e.company_id=c GROUP BY e.id,e.name,e.ca,e.minimum)x; RETURN jsonb_build_object('ok',true,'epis',result,'deliveries',(SELECT count(*) FROM auditar_sst.epi_deliveries WHERE company_id=c),'stockMovements',(SELECT count(*) FROM auditar_sst.epi_movements WHERE company_id=c)); END $$;


ALTER FUNCTION auditar_sst.epi_status(c uuid) OWNER TO neondb_owner;

--

-- Name: external_finding_photo_v1(uuid, uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.external_finding_photo_v1(c uuid, fid uuid, aid uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; client boolean; rid uuid; old auditar_sst.external_finding_photos_v1%ROWTYPE; raw bytea; h text; page_no int; out_ jsonb; share_ boolean;
BEGIN
 staff:=coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) AND auditar_sst.staff_access(a,c);
 client:=coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente' AND permissions->'naoConformidades'='true'::jsonb);
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('list','get','upload','share','unshare') OR (NOT staff AND NOT (client AND mode IN ('list','get'))) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('upload','share','unshare') THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT r.id INTO rid FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id JOIN auditar_sst.external_reports_v1 r ON r.company_id=i.company_id AND r.inspection_id=i.id
 WHERE f.company_id=c AND f.id=fid AND f.status<>'archived' AND i.status='published' AND r.status='published';
 IF rid IS NULL THEN RAISE EXCEPTION 'finding not found' USING ERRCODE='P0002'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('assetId',x.asset_id,'sourcePage',x.source_page,'sha256',x.sha256,'shared',x.shared,'size',octet_length(x.data)) ORDER BY x.created_at,x.asset_id),'[]') INTO out_ FROM auditar_sst.external_finding_photos_v1 x WHERE x.company_id=c AND x.finding_id=fid AND x.report_id=rid AND (staff OR x.shared);
  RETURN jsonb_build_object('ok',true,'findingId',fid,'items',out_,'canManage',staff);
 END IF;
 IF aid IS NULL THEN RAISE EXCEPTION 'invalid asset' USING ERRCODE='22023'; END IF;
 SELECT * INTO old FROM auditar_sst.external_finding_photos_v1 WHERE company_id=c AND finding_id=fid AND asset_id=aid AND report_id=rid;
 IF mode='upload' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['base64','sourcePage','confirmedSource','reviewedForPrivacy'])<>'{}' OR p->'confirmedSource' IS DISTINCT FROM 'true'::jsonb OR p->'reviewedForPrivacy' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'sourcePage') IS DISTINCT FROM 'number' OR coalesce(p->>'sourcePage','') !~ '^[1-9][0-9]{0,3}$' OR jsonb_typeof(p->'base64') IS DISTINCT FROM 'string' OR length(p->>'base64') NOT BETWEEN 24 AND 699052 OR p->>'base64' !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid photo' USING ERRCODE='22023'; END IF;
  page_no:=(p->>'sourcePage')::int;raw:=decode(p->>'base64','base64');h:=encode(sha256(raw),'hex');
  IF octet_length(raw) NOT BETWEEN 16 AND 524288 OR replace(encode(raw,'base64'),E'\n','')<>p->>'base64' OR substring(raw from 1 for 3)<>decode('ffd8ff','hex') OR substring(raw from octet_length(raw)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'invalid JPEG' USING ERRCODE='22023'; END IF;
  IF old.asset_id IS NOT NULL THEN
   IF old.sha256<>h OR old.source_page<>page_no THEN RAISE EXCEPTION 'photo conflict' USING ERRCODE='23514'; END IF;
  ELSE
   IF (SELECT count(*) FROM auditar_sst.external_finding_photos_v1 WHERE company_id=c AND finding_id=fid)>=5 OR (SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.external_finding_photos_v1 WHERE company_id=c)+octet_length(raw)>52428800 THEN RAISE EXCEPTION 'photo limit' USING ERRCODE='54000'; END IF;
   INSERT INTO auditar_sst.external_finding_photos_v1(company_id,finding_id,report_id,asset_id,source_page,data,sha256,created_by) VALUES(c,fid,rid,aid,page_no,raw,h,a) RETURNING * INTO old;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_photo_uploaded','finding',fid,jsonb_build_object('assetId',aid,'page',page_no,'sha256',h));
  END IF;
 END IF;
 IF old.asset_id IS NULL OR (NOT staff AND NOT old.shared) THEN RAISE EXCEPTION 'photo not found' USING ERRCODE='P0002'; END IF;
 IF mode='get' THEN RETURN jsonb_build_object('ok',true,'findingId',fid,'assetId',aid,'sha256',old.sha256,'base64',replace(encode(old.data,'base64'),E'\n','')); END IF;
 IF mode IN ('share','unshare') THEN
  IF mode='share' AND (p IS NULL OR p IS DISTINCT FROM jsonb_build_object('confirmed',true,'reviewedForPrivacy',true)) THEN RAISE EXCEPTION 'confirm share' USING ERRCODE='22023'; END IF;
  share_:=mode='share';
  IF old.shared IS DISTINCT FROM share_ THEN
   UPDATE auditar_sst.external_finding_photos_v1 SET shared=share_ WHERE company_id=c AND finding_id=fid AND asset_id=aid RETURNING * INTO old;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_photo_'||mode,'finding',fid,jsonb_build_object('assetId',aid));
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'findingId',fid,'assetId',aid,'sourcePage',old.source_page,'sha256',old.sha256,'shared',old.shared);
END $_$;


ALTER FUNCTION auditar_sst.external_finding_photo_v1(c uuid, fid uuid, aid uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: external_photo_object_v1(uuid, uuid, uuid, text, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.external_photo_object_v1(c uuid, fid uuid, aid uuid, mode text, h text DEFAULT NULL::text, n integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); src_hash text; src_size int; row_ auditar_sst.external_photo_objects_v1%ROWTYPE; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) OR c IS NULL OR fid IS NULL OR aid IS NULL OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761208,52);
  IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT p.sha256,octet_length(p.data) INTO src_hash,src_size
 FROM auditar_sst.external_finding_photos_v1 p JOIN auditar_sst.findings f ON f.company_id=p.company_id AND f.id=p.finding_id
 JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 JOIN auditar_sst.external_reports_v1 r ON r.company_id=i.company_id AND r.inspection_id=i.id AND r.id=p.report_id
 WHERE p.company_id=c AND p.finding_id=fid AND p.asset_id=aid AND p.created_at>=timestamptz '2026-12-08 16:16:39+00' AND f.status<>'archived' AND i.status='published' AND r.status='published';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible photo not found' USING ERRCODE='P0002'; END IF;
 IF mode<>'metadata' AND (h IS DISTINCT FROM src_hash OR n IS DISTINCT FROM src_size) THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO row_ FROM auditar_sst.external_photo_objects_v1 WHERE company_id=c AND finding_id=fid AND asset_id=aid;
 IF row_.asset_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM src_hash OR row_.size_bytes IS DISTINCT FROM src_size) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 IF mode='reserve' AND row_.asset_id IS NULL THEN
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.external_photo_objects_v1;
  IF total+n>536870912 OR company_total+n>52428800 THEN RAISE EXCEPTION 'photo quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.external_photo_objects_v1(company_id,finding_id,asset_id,sha256,size_bytes,reserved_by) VALUES(c,fid,aid,h,n,a) RETURNING * INTO row_;
 END IF;
 IF mode='record_verified' THEN
  IF row_.asset_id IS NULL THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;
  IF row_.verified_at IS NULL THEN
   UPDATE auditar_sst.external_photo_objects_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND finding_id=fid AND asset_id=aid RETURNING * INTO row_;
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'assetId',aid,'sha256',src_hash,'size',src_size,'objectKey','companies/'||c::text||'/findings/'||fid::text||'/external-photos/'||aid::text||'/'||src_hash||'.jpg','reserved',row_.asset_id IS NOT NULL,'verified',row_.verified_at IS NOT NULL);
END $$;


ALTER FUNCTION auditar_sst.external_photo_object_v1(c uuid, fid uuid, aid uuid, mode text, h text, n integer) OWNER TO neondb_owner;

--

-- Name: external_report_findings_v1(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.external_report_findings_v1(c uuid, rid uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE r jsonb; items jsonb;
BEGIN
 r:=auditar_sst.external_report_v1(c,rid,'read',NULL);
 IF r->>'status'<>'published' THEN RAISE EXCEPTION 'published report required' USING ERRCODE='23514';END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.title,x.id),'[]') INTO items FROM (SELECT f.id,f.title,f.priority,f.status FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND f.inspection_id=(r->>'inspectionId')::uuid AND f.status<>'archived' AND i.status='published' ORDER BY f.title,f.id LIMIT 100)x;
 RETURN jsonb_build_object('ok',true,'reportId',rid,'items',items);
END $$;


ALTER FUNCTION auditar_sst.external_report_findings_v1(c uuid, rid uuid) OWNER TO neondb_owner;

--

-- Name: external_report_object_v1(uuid, uuid, text, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.external_report_object_v1(c uuid, rid uuid, mode text, h text DEFAULT NULL::text, n integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); source_hash text; source_size int; row_ auditar_sst.external_report_objects_v1%ROWTYPE;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) OR c IS NULL OR rid IS NULL OR mode IS NULL OR mode NOT IN ('metadata','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- Only newly uploaded drafts qualify for explicit shadow-copy QA. No automatic historical migration.
 SELECT r.sha256,octet_length(r.data) INTO source_hash,source_size FROM auditar_sst.external_reports_v1 r WHERE r.company_id=c AND r.id=rid AND r.status='draft' AND r.created_at >= timestamptz '2026-12-08 16:16:39+00';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible draft not found' USING ERRCODE='P0002'; END IF;
 IF mode='record_verified' THEN
  IF h IS DISTINCT FROM source_hash OR n IS DISTINCT FROM source_size THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.external_report_objects_v1(company_id,report_id,sha256,size_bytes,verified_by) VALUES(c,rid,h,n,a) ON CONFLICT(company_id,report_id) DO NOTHING;
 END IF;
 SELECT * INTO row_ FROM auditar_sst.external_report_objects_v1 WHERE company_id=c AND report_id=rid;
 IF row_.report_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM source_hash OR row_.size_bytes IS DISTINCT FROM source_size) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'reportId',rid,'sha256',source_hash,'size',source_size,'objectKey','companies/'||c::text||'/external-reports/'||rid::text||'/'||source_hash||'.pdf','verified',row_.report_id IS NOT NULL);
END $$;


ALTER FUNCTION auditar_sst.external_report_object_v1(c uuid, rid uuid, mode text, h text, n integer) OWNER TO neondb_owner;

--

-- Name: external_report_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.external_report_v1(c uuid, rid uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); row_ auditar_sst.external_reports_v1%ROWTYPE; raw bytea; h text; fname text; iid uuid; f jsonb; priority text; idx int:=0; fids jsonb:='[]'; result jsonb;
BEGIN
 IF a IS NULL OR NOT (coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) OR NOT auditar_sst.staff_access(a,c) OR mode IS NULL OR mode NOT IN ('list','read','file','upload','publish') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('upload','publish') THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT FOUND OR NOT (coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  -- An already authorized global admin may lack an audit FK reference. An inactive
  -- membership is used only to preserve attribution; it never grants company access.
  IF EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies) THEN
   INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING;
  END IF;
 END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC,x.id),'[]') INTO result FROM (SELECT id,filename,sha256,status,inspection_id,created_at,published_at FROM auditar_sst.external_reports_v1 WHERE company_id=c ORDER BY created_at DESC,id LIMIT 201)x;
  RETURN jsonb_build_object('ok',true,'items',CASE WHEN jsonb_array_length(result)>200 THEN result-200 ELSE result END,'truncated',jsonb_array_length(result)>200);
 END IF;
 IF rid IS NULL THEN RAISE EXCEPTION 'invalid report' USING ERRCODE='22023'; END IF;
 SELECT * INTO row_ FROM auditar_sst.external_reports_v1 WHERE company_id=c AND id=rid;
 IF mode='upload' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['filename','base64'])<>'{}' OR jsonb_typeof(p->'filename') IS DISTINCT FROM 'string' OR length(btrim(p->>'filename')) NOT BETWEEN 5 AND 200 OR p->>'filename' !~* '\.pdf$' OR p->>'filename' ~ '[[:cntrl:]/\\]' OR jsonb_typeof(p->'base64') IS DISTINCT FROM 'string' OR length(p->>'base64') NOT BETWEEN 24 AND 2796204 OR p->>'base64' !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid PDF' USING ERRCODE='22023'; END IF;
  fname:=btrim(p->>'filename');raw:=decode(p->>'base64','base64');h:=encode(sha256(raw),'hex');
  IF octet_length(raw) NOT BETWEEN 16 AND 2097152 OR substring(raw from 1 for 5)<>convert_to('%PDF-','UTF8') OR replace(encode(raw,'base64'),E'\n','')<>p->>'base64' THEN RAISE EXCEPTION 'invalid PDF bytes' USING ERRCODE='22023'; END IF;
  IF row_.id IS NOT NULL THEN
   IF row_.sha256<>h OR row_.filename<>fname THEN RAISE EXCEPTION 'report conflict' USING ERRCODE='23514'; END IF;
  ELSE
   IF EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 WHERE company_id=c AND sha256=h) THEN RAISE EXCEPTION 'duplicate report' USING ERRCODE='23505'; END IF;
   IF (SELECT coalesce(sum(octet_length(data)),0) FROM auditar_sst.external_reports_v1 WHERE company_id=c)+octet_length(raw)>104857600 THEN RAISE EXCEPTION 'company limit' USING ERRCODE='54000'; END IF;
   INSERT INTO auditar_sst.external_reports_v1(company_id,id,filename,sha256,data,created_by) VALUES(c,rid,fname,h,raw,a) RETURNING * INTO row_;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_report_uploaded','external_report',rid,jsonb_build_object('sha256',h,'bytes',octet_length(raw)));
  END IF;
 END IF;
 IF row_.id IS NULL THEN RAISE EXCEPTION 'report unavailable' USING ERRCODE='P0002'; END IF;
 IF mode='file' THEN RETURN jsonb_build_object('ok',true,'id',rid,'sha256',row_.sha256,'base64',replace(encode(row_.data,'base64'),E'\n','')); END IF;
 IF mode='publish' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>400000 OR (p-ARRAY['sha256','title','site','inspectedAt','findings','reviewedForPrivacy','confirmed'])<>'{}' OR p->>'sha256' IS DISTINCT FROM row_.sha256 OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR p->'reviewedForPrivacy' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'title') IS DISTINCT FROM 'string' OR length(btrim(p->>'title')) NOT BETWEEN 1 AND 500 OR jsonb_typeof(p->'site') IS DISTINCT FROM 'string' OR length(btrim(p->>'site')) NOT BETWEEN 1 AND 500 OR coalesce(p->>'inspectedAt','') !~ '^\d{4}-\d{2}-\d{2}T' OR jsonb_typeof(p->'findings') IS DISTINCT FROM 'array' OR jsonb_array_length(p->'findings') NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'review required' USING ERRCODE='22023'; END IF;
  IF row_.status='published' THEN
   IF row_.review IS DISTINCT FROM p THEN RAISE EXCEPTION 'published report immutable' USING ERRCODE='23514'; END IF;
  ELSE
   INSERT INTO auditar_sst.inspections(company_id,title,site,inspected_at,author_id,status) VALUES(c,btrim(p->>'title'),btrim(p->>'site'),(p->>'inspectedAt')::timestamptz,a,'published') RETURNING id INTO iid;
   FOR f IN SELECT value FROM jsonb_array_elements(p->'findings') LOOP
    priority:=auditar_sst.report_priority_v1(f->>'classification');
    IF jsonb_typeof(f) IS DISTINCT FROM 'object' OR (f-ARRAY['title','description','recommendation','classification','sourcePage','dueAt'])<>'{}' OR priority IS NULL OR jsonb_typeof(f->'title') IS DISTINCT FROM 'string' OR length(btrim(f->>'title')) NOT BETWEEN 1 AND 500 OR jsonb_typeof(f->'description') IS DISTINCT FROM 'string' OR length(btrim(f->>'description')) NOT BETWEEN 1 AND 12000 OR jsonb_typeof(f->'recommendation') IS DISTINCT FROM 'string' OR length(btrim(f->>'recommendation')) NOT BETWEEN 1 AND 12000 OR jsonb_typeof(f->'sourcePage') IS DISTINCT FROM 'number' OR coalesce(f->>'sourcePage','') !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'invalid reviewed finding' USING ERRCODE='22023'; END IF;
    INSERT INTO auditar_sst.findings(company_id,inspection_id,title,description,recommendation,priority,due_at) VALUES(c,iid,btrim(f->>'title'),btrim(f->>'description'),btrim(f->>'recommendation'),priority,nullif(f->>'dueAt','')::timestamptz);
    idx:=idx+1;
   END LOOP;
   UPDATE auditar_sst.external_reports_v1 SET status='published',inspection_id=iid,review=p,published_by=a,published_at=now() WHERE company_id=c AND id=rid RETURNING * INTO row_;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'external_report_published','inspection',iid,jsonb_build_object('reportId',rid,'sha256',row_.sha256,'findings',idx));
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',rid,'filename',row_.filename,'sha256',row_.sha256,'status',row_.status,'inspectionId',row_.inspection_id,'review',row_.review,'createdAt',row_.created_at,'publishedAt',row_.published_at,'filePrivate',true);
END $_$;


ALTER FUNCTION auditar_sst.external_report_v1(c uuid, rid uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: finalize_document(uuid, uuid, text, bigint); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.finalize_document(p_company uuid, p_document uuid, p_sha text, p_size bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); d auditar_sst.documents%ROWTYPE;
BEGIN
IF a IS NULL OR auditar_sst.company_role(p_company) IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
UPDATE auditar_sst.documents SET status='verified' WHERE company_id=p_company AND id=p_document AND uploaded_by=a AND status='pending' AND sha256=p_sha AND size_bytes=p_size RETURNING * INTO d;
IF NOT FOUND THEN RAISE EXCEPTION 'invalid reservation' USING ERRCODE='23514'; END IF;
INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id) VALUES(p_company,a,'document_verified','document',p_document);
RETURN jsonb_build_object('id',d.id,'status',d.status,'mimeType',d.mime_type,'sizeBytes',d.size_bytes);
END $$;


ALTER FUNCTION auditar_sst.finalize_document(p_company uuid, p_document uuid, p_sha text, p_size bigint) OWNER TO neondb_owner;

--

-- Name: finding_action_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.finding_action_v1(c uuid, fid uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(c); staff boolean; client boolean; f auditar_sst.findings%ROWTYPE; row_ auditar_sst.finding_action_assignments_v1%ROWTYPE; prior jsonb; hist jsonb; op uuid; h text; old_op auditar_sst.sync_operations%ROWTYPE; due date; result jsonb; reason_ text; resp text; act text;
BEGIN
 staff:=(coalesce(r IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) AND auditar_sst.staff_access(a,c);
 client:=coalesce(r IN ('client','company_admin'),false) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='cliente' AND permissions->'naoConformidades'='true'::jsonb AND permissions->'acoesCorretivas'='true'::jsonb);
 IF a IS NULL OR mode IS NULL OR mode NOT IN ('read','save') OR (NOT staff AND NOT(client AND mode='read')) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
  IF NOT FOUND OR NOT (coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 END IF;
 SELECT x.* INTO f FROM auditar_sst.findings x JOIN auditar_sst.inspections i ON i.company_id=x.company_id AND i.id=x.inspection_id WHERE x.company_id=c AND x.id=fid AND x.status<>'archived' AND i.status='published' FOR UPDATE OF x;
 IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002';END IF;
 SELECT * INTO row_ FROM auditar_sst.finding_action_assignments_v1 WHERE company_id=c AND finding_id=fid;
 IF mode='save' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 OR (p-ARRAY['operationId','baseRevision','responsible','action','dueDate','reason','confirmed'])<>'{}' OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'baseRevision') IS DISTINCT FROM 'number' OR coalesce(p->>'baseRevision','') !~ '^[1-9][0-9]{0,15}$' OR jsonb_typeof(p->'responsible') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'action') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'reason') IS DISTINCT FROM 'string' OR coalesce(p->>'dueDate','') !~ '^\d{4}-\d{2}-\d{2}$' OR coalesce(p->>'operationId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid action' USING ERRCODE='22023';END IF;
  resp:=btrim(p->>'responsible');act:=btrim(p->>'action');reason_:=btrim(p->>'reason');due:=(p->>'dueDate')::date;op:=(p->>'operationId')::uuid;
  IF length(resp) NOT BETWEEN 1 AND 120 OR length(act) NOT BETWEEN 1 AND 2000 OR length(reason_) NOT BETWEEN 5 AND 500 OR due<'1990-01-01'::date OR due>'2100-12-31'::date THEN RAISE EXCEPTION 'invalid action fields' USING ERRCODE='22023';END IF;
  h:=encode(sha256(convert_to(jsonb_build_array('finding_action_v1',fid,p)::text,'UTF8')),'hex');
  PERFORM pg_advisory_xact_lock(hashtextextended(c::text||':'||a::text||':'||op::text,0));
  SELECT * INTO old_op FROM auditar_sst.sync_operations WHERE company_id=c AND actor_id=a AND operation_id=op;
  IF FOUND THEN
   IF old_op.request_hash<>h THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505';END IF;
   RETURN old_op.response;
  END IF;
  IF f.status<>'open' OR f.revision<>(p->>'baseRevision')::bigint THEN RAISE EXCEPTION 'finding changed or closed' USING ERRCODE='23514';END IF;
  IF EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies) THEN INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING; END IF;
  prior:=jsonb_build_object('responsible',row_.responsible,'action',row_.action_text,'dueAt',f.due_at,'revision',f.revision);
  INSERT INTO auditar_sst.finding_action_assignments_v1(company_id,finding_id,responsible,action_text,updated_by) VALUES(c,fid,resp,act,a)
  ON CONFLICT(company_id,finding_id) DO UPDATE SET responsible=excluded.responsible,action_text=excluded.action_text,updated_by=a,updated_at=now() RETURNING * INTO row_;
  UPDATE auditar_sst.findings SET due_at=((due+1)::timestamp AT TIME ZONE 'America/Fortaleza')-interval '1 millisecond',revision=revision+1,updated_at=now() WHERE company_id=c AND id=fid RETURNING * INTO f;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'finding_action_updated','finding',fid,jsonb_build_object('previous',prior,'responsible',resp,'action',act,'dueDate',due,'reason',reason_,'revision',f.revision));
 END IF;
 SELECT coalesce(jsonb_agg(x ORDER BY x->>'at' DESC),'[]') INTO hist FROM (
 SELECT jsonb_build_object('at',e.created_at,'responsible',e.metadata->>'responsible','action',e.metadata->>'action','dueDate',e.metadata->>'dueDate','reason',e.metadata->>'reason','revision',e.metadata->'revision') x FROM auditar_sst.audit_events e WHERE e.company_id=c AND e.entity_type='finding' AND e.entity_id=fid AND e.event_type='finding_action_updated' ORDER BY e.created_at DESC LIMIT 30)y;
 result:=jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'revision',f.revision,'status',f.status,'canEdit',staff AND f.status='open','responsible',row_.responsible,'action',row_.action_text,'recommendation',f.recommendation,'dueAt',f.due_at,'history',hist);
 IF mode='save' THEN INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(c,a,op,h,result);END IF;
 RETURN result;
END $_$;


ALTER FUNCTION auditar_sst.finding_action_v1(c uuid, fid uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: finding_correction_evidence_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.finding_correction_evidence_v1(c uuid, fid uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(c); staff boolean; client boolean; cid uuid; op uuid; h text; desc_ text; after_ bytea; before_ bytea; v text; result jsonb; row_ auditar_sst.finding_correction_photos_v1%ROWTYPE; items jsonb; old_op auditar_sst.sync_operations%ROWTYPE;
BEGIN
 staff:=(coalesce(r IN ('technician','auditar_admin'),false) OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) AND auditar_sst.staff_access(a,c);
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
END $_$;


ALTER FUNCTION auditar_sst.finding_correction_evidence_v1(c uuid, fid uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: incident_snapshot_valid_v1(jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.incident_snapshot_valid_v1(j jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE e record;
BEGIN
 IF jsonb_typeof(j) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF j->>'kind' IS DISTINCT FROM 'incident' THEN RETURN false; END IF;
 IF jsonb_typeof(j->'answers') IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (j - ARRAY['version','id','kind','companyId','location','asset','date','eventNarrative','eventTime','reviewedAt','answers']) <> '{}'::jsonb THEN RETURN false; END IF;
 FOR e IN SELECT key,value FROM jsonb_each(j - ARRAY['version','answers']) LOOP
  IF jsonb_typeof(e.value) IS DISTINCT FROM 'string' THEN RETURN false; END IF;
  IF length(e.value #>> '{}') > 2400 THEN RETURN false; END IF;
 END LOOP;
 FOR e IN SELECT key,value FROM jsonb_each(j->'answers') LOOP
  IF e.key !~ '^incident-0[1-9]$' THEN RETURN false; END IF;
  IF jsonb_typeof(e.value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
  IF (e.value - ARRAY['status','observation','recommendation']) <> '{}'::jsonb THEN RETURN false; END IF;
  IF jsonb_typeof(e.value->'status') IS DISTINCT FROM 'string' THEN RETURN false; END IF;
  IF jsonb_typeof(e.value->'observation') IS DISTINCT FROM 'string' THEN RETURN false; END IF;
  IF jsonb_typeof(e.value->'recommendation') IS DISTINCT FROM 'string' THEN RETURN false; END IF;
  IF length(e.value->>'observation')>1800 THEN RETURN false; END IF;
  IF length(e.value->>'recommendation')>1200 THEN RETURN false; END IF;
 END LOOP;
 RETURN true;
END $_$;


ALTER FUNCTION auditar_sst.incident_snapshot_valid_v1(j jsonb) OWNER TO neondb_owner;

--

-- Name: internal_media_object_v1(uuid, text, text, uuid, text, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.internal_media_object_v1(c uuid, r text, k text, aid uuid, mode text, h text DEFAULT NULL::text, n integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); src auditar_sst.private_media_pilot_v1%ROWTYPE; row_ auditar_sst.internal_media_objects_v1%ROWTYPE; sz integer; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) OR r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR k IS NULL OR k NOT IN ('photo','pdf') OR aid IS NULL OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode<>'metadata' THEN
  PERFORM pg_advisory_xact_lock(20761208,52);
  IF NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO src FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND created_at>=timestamptz '2026-12-08 16:16:39+00';
 IF NOT FOUND THEN RAISE EXCEPTION 'eligible media not found' USING ERRCODE='P0002'; END IF;
 sz:=octet_length(src.data);
 IF mode<>'metadata' AND (h IS DISTINCT FROM src.checksum OR n IS DISTINCT FROM sz) THEN RAISE EXCEPTION 'object mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO row_ FROM auditar_sst.internal_media_objects_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid;
 IF row_.asset_id IS NOT NULL AND (row_.sha256 IS DISTINCT FROM src.checksum OR row_.size_bytes IS DISTINCT FROM sz OR row_.mime IS DISTINCT FROM src.mime) THEN RAISE EXCEPTION 'manifest mismatch' USING ERRCODE='23514'; END IF;
 IF mode='reserve' AND row_.asset_id IS NULL THEN
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.internal_media_objects_v1;
  IF total+n>536870912 OR company_total+n>31457280 THEN RAISE EXCEPTION 'media quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.internal_media_objects_v1(company_id,record_id,kind,asset_id,sha256,mime,size_bytes,reserved_by) VALUES(c,r,k,aid,h,src.mime,n,a) RETURNING * INTO row_;
 END IF;
 IF mode='record_verified' THEN
  IF row_.asset_id IS NULL THEN RAISE EXCEPTION 'reservation required' USING ERRCODE='23514'; END IF;
  IF row_.verified_at IS NULL THEN UPDATE auditar_sst.internal_media_objects_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid RETURNING * INTO row_; END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'sha256',src.checksum,'mime',src.mime,'size',sz,'objectKey','companies/'||c::text||'/inspections/'||r||'/'||k||'/'||aid::text||'/'||src.checksum,'reserved',row_.asset_id IS NOT NULL,'verified',row_.verified_at IS NOT NULL);
END $_$;


ALTER FUNCTION auditar_sst.internal_media_object_v1(c uuid, r text, k text, aid uuid, mode text, h text, n integer) OWNER TO neondb_owner;

--

-- Name: knowledge_sync(jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.knowledge_sync(p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); batch jsonb:=coalesce(p->'changes','[]'); item jsonb; k text; field_name text; val text; max_len int; base bigint; v bigint; cur int; lim int; n bigint; accepted jsonb:='[]'; conflicts jsonb:='[]'; result jsonb; ids text[]:='{}'; clean jsonb;
BEGIN
IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role IN ('admin','tecnico')) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF jsonb_typeof(batch) IS DISTINCT FROM 'array' OR coalesce(p->>'cursor','0') !~ '^[0-9]{1,5}$' OR coalesce(p->>'limit','80') !~ '^[0-9]{1,2}$' THEN RAISE EXCEPTION 'invalid batch' USING ERRCODE='22023'; END IF;
cur:=coalesce((p->>'cursor')::int,0); lim:=coalesce((p->>'limit')::int,80);
IF cur>10000 OR lim NOT BETWEEN 1 AND 80 OR jsonb_array_length(batch)>20 THEN RAISE EXCEPTION 'invalid batch' USING ERRCODE='22023'; END IF;
IF jsonb_array_length(batch)>0 THEN PERFORM pg_advisory_xact_lock(471902601); END IF;
FOR item IN SELECT value FROM jsonb_array_elements(batch) LOOP
IF jsonb_typeof(item) IS DISTINCT FROM 'object' OR coalesce(item->>'id','') !~ '^auto-[A-Za-z0-9_-]{10,180}$' OR coalesce(item->>'ruleId','') !~ '^[a-z][a-z0-9-]{1,70}$' OR coalesce(item->>'priority','') NOT IN ('Baixa','Média','Alta','Crítica') OR coalesce(item->>'baseVersion','0') !~ '^[0-9]{1,16}$' THEN RAISE EXCEPTION 'invalid model' USING ERRCODE='22023'; END IF;
k:=item->>'id'; IF k=ANY(ids) THEN RAISE EXCEPTION 'duplicate batch id' USING ERRCODE='22023'; END IF; ids:=array_append(ids,k); clean:='{}';
FOR field_name,max_len IN SELECT * FROM (VALUES ('id',190),('ruleId',80),('title',110),('description',220),('risk',350),('possibleConsequence',350),('recommendation',650),('priority',15)) f LOOP
val:=btrim(coalesce(item->>field_name,'')); IF length(val)>max_len OR val ~ '^[=+@-]' OR val ~ '[[:cntrl:]]' OR val ~* '(@|\mcpf\M|\mcnpj\M|\m[0-9]{11}\M|\m[0-9]{14}\M)' OR (field_name IN ('title','description','risk','recommendation') AND val='') THEN RAISE EXCEPTION 'invalid model field' USING ERRCODE='22023'; END IF;
clean:=clean||jsonb_build_object(field_name,val); END LOOP;
base:=coalesce((item->>'baseVersion')::bigint,0); SELECT revision INTO v FROM auditar_sst.knowledge_models WHERE id=k; v:=coalesce(v,0);
IF v<>base THEN conflicts:=conflicts||jsonb_build_array(jsonb_build_object('id',k,'version',v)); CONTINUE; END IF;
INSERT INTO auditar_sst.knowledge_models(id,record,revision,updated_by) VALUES(k,clean,v+1,a) ON CONFLICT(id) DO UPDATE SET record=excluded.record,revision=excluded.revision,updated_by=excluded.updated_by,updated_at=now();
accepted:=accepted||jsonb_build_array(jsonb_build_object('id',k,'version',v+1));
END LOOP;
SELECT count(*) INTO n FROM auditar_sst.knowledge_models;
SELECT coalesce(jsonb_agg(x.record||jsonb_build_object('version',x.revision,'updatedAt',x.updated_at,'source','manual_cloud_approved') ORDER BY x.updated_at DESC,x.id),'[]') INTO result FROM (SELECT * FROM auditar_sst.knowledge_models ORDER BY updated_at DESC,id LIMIT lim OFFSET cur)x;
RETURN jsonb_build_object('ok',true,'accepted',accepted,'conflicts',conflicts,'items',result,'total',n,'nextCursor',CASE WHEN cur+jsonb_array_length(result)<n THEN cur+jsonb_array_length(result) ELSE NULL END); END $_$;


ALTER FUNCTION auditar_sst.knowledge_sync(p jsonb) OWNER TO neondb_owner;

--

-- Name: legacy_client_users(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.legacy_client_users() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
BEGIN
IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND legacy_role='admin' AND legacy_active AND all_companies) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
RETURN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.display_name,'email',u.email,'username',split_part(u.email,'@',1),'active',i.active,'role','cliente','clientPermissions',l.permissions,'companyIds',(SELECT coalesce(jsonb_agg(m.company_id),'[]'::jsonb) FROM auditar_sst.memberships m WHERE m.identity_id=i.id)) ORDER BY i.display_name,i.id),'[]'::jsonb) FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id LEFT JOIN neon_auth."user" u ON u.id::text=i.auth_subject WHERE l.legacy_role='cliente'); END $$;


ALTER FUNCTION auditar_sst.legacy_client_users() OWNER TO neondb_owner;

--

-- Name: legacy_portal_admin_stats(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.legacy_portal_admin_stats() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE result jsonb; active_total bigint;
BEGIN
IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND legacy_role='admin' AND legacy_active AND all_companies) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
WITH counts AS (SELECT c.id,count(r.record_id) AS total,count(r.record_id) FILTER(WHERE coalesce(lower(r.payload->>'active'),'true') NOT IN ('0','false') AND coalesce(lower(r.payload->>'status'),'') !~ 'inativ|deslig') AS active FROM auditar_sst.companies c LEFT JOIN auditar_sst.device_records r ON r.company_id=c.id AND r.table_name='workers' AND NOT r.deleted WHERE c.active GROUP BY c.id)
SELECT coalesce(jsonb_object_agg(x.id::text,jsonb_build_object('total',x.total,'active',x.active)),'{}'),coalesce(sum(x.active),0) INTO result,active_total FROM counts x;
RETURN jsonb_build_object('ok',true,'totalWorkers',active_total,'companies',result); END $$;


ALTER FUNCTION auditar_sst.legacy_portal_admin_stats() OWNER TO neondb_owner;

--

-- Name: legacy_portal_catalog(uuid, boolean); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.legacy_portal_catalog(p_company uuid DEFAULT NULL::uuid, p_full boolean DEFAULT false) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); l auditar_sst.legacy_user_access%ROWTYPE; profile jsonb; perms jsonb; result jsonb;
BEGIN
SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
IF NOT FOUND OR l.legacy_role NOT IN ('admin','tecnico','cliente') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT jsonb_build_object('name',display_name,'role',l.legacy_role) INTO profile FROM auditar_sst.identities WHERE id=a;
perms:=CASE WHEN l.legacy_role='cliente' THEN l.permissions ELSE '{"indicadores":true,"naoConformidades":true,"acoesCorretivas":true,"relatorios":true,"enviarEvidencia":true,"tratativas":true}'::jsonb END;
WITH allowed AS (
SELECT c.* FROM auditar_sst.companies c WHERE c.active AND (p_company IS NULL OR c.id=p_company)
AND CASE WHEN l.legacy_role IN ('admin','tecnico') THEN auditar_sst.staff_access(a,c.id) WHEN l.legacy_role='cliente' THEN coalesce(auditar_sst.company_role(c.id) IN ('client','company_admin'),false) ELSE false END
), rows AS (
SELECT c.id,c.name, jsonb_build_object('id',c.id,'name',c.name,'cnpj',coalesce(c.cnpj,''),'city','','uf','','permissions',perms,'dataLevel',CASE WHEN p_full THEN 'full' ELSE 'summary' END,'updatedAt',(SELECT max(i.updated_at) FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published'))
|| CASE WHEN perms->'indicadores'='true'::jsonb THEN jsonb_build_object('summary',jsonb_build_object('inspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published'),'openNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status IN ('open','awaiting_validation')),'overdueNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status='open' AND f.due_at<now()),'resolvedNcs',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status='resolved')),'trainingSummary',jsonb_build_object('current',NULL,'expired',NULL,'pending',NULL,'total',NULL,'missing',NULL)) ELSE '{}'::jsonb END
|| CASE WHEN p_full AND perms->'naoConformidades'='true'::jsonb THEN jsonb_build_object('nonConformities',(SELECT coalesce(jsonb_agg(x),'[]'::jsonb) FROM (SELECT f.id,f.title,f.description,f.recommendation,f.priority,CASE f.status WHEN 'open' THEN CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.audit_events e WHERE e.company_id=f.company_id AND e.entity_type='finding' AND e.entity_id=f.id AND e.event_type='live_plan_started' AND e.created_at>coalesce((SELECT max(k.reviewed_at) FROM auditar_sst.corrections k WHERE k.company_id=f.company_id AND k.finding_id=f.id AND k.status='rejected'),'-infinity'::timestamptz)) THEN 'EM ANDAMENTO' ELSE 'PENDENTE' END WHEN 'awaiting_validation' THEN 'AGUARDANDO VALIDACAO' WHEN 'resolved' THEN 'RESOLVIDA' END AS status,f.due_at AS "dueDate",i.site,(SELECT z.responsible FROM auditar_sst.finding_action_assignments_v1 z WHERE z.company_id=f.company_id AND z.finding_id=f.id) responsible,(SELECT z.action_text FROM auditar_sst.finding_action_assignments_v1 z WHERE z.company_id=f.company_id AND z.finding_id=f.id) action FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c.id AND i.status='published' AND f.status<>'archived' ORDER BY f.updated_at DESC,f.id LIMIT 200)x)) ELSE '{}'::jsonb END
|| CASE WHEN p_full AND perms->'relatorios'='true'::jsonb THEN jsonb_build_object('inspections',(SELECT coalesce(jsonb_agg(x),'[]'::jsonb) FROM (SELECT i.id,i.title,i.site,i.inspected_at AS date,i.status FROM auditar_sst.inspections i WHERE i.company_id=c.id AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 200)x)) ELSE '{}'::jsonb END AS row
FROM allowed c), scoped AS (
 SELECT id,name,CASE WHEN l.legacy_role='cliente' AND perms->'indicadores'='true'::jsonb THEN jsonb_set(row,'{summary}',(row->'summary') - CASE WHEN perms->'relatorios'='true'::jsonb THEN ARRAY[]::text[] ELSE ARRAY['inspections'] END - CASE WHEN perms->'naoConformidades'='true'::jsonb THEN ARRAY[]::text[] ELSE ARRAY['openNcs','overdueNcs','resolvedNcs'] END) ELSE row END row FROM rows
)
SELECT coalesce(jsonb_agg(row ORDER BY name,id),'[]'::jsonb) INTO result FROM scoped;
IF p_company IS NOT NULL THEN
 IF jsonb_array_length(result)=0 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'company',result->0);
END IF;
RETURN jsonb_build_object('ok',true,'partial',NOT p_full,'user',profile,'companies',result);
END $$;


ALTER FUNCTION auditar_sst.legacy_portal_catalog(p_company uuid, p_full boolean) OWNER TO neondb_owner;

--

-- Name: management_snapshot_draft_v1(uuid, text, bigint, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.management_snapshot_draft_v1(c uuid, mode text, base bigint DEFAULT NULL::bigint, raw text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); s auditar_sst.management_snapshot_drafts_v1%ROWTYPE; j jsonb; h text; current_rev bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS NULL OR mode NOT IN ('metadata','save') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('management-draft:'||c::text||':'||a::text,0));
  IF NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO s FROM auditar_sst.management_snapshot_drafts_v1 WHERE company_id=c AND owner_id=a;
 current_rev:=coalesce(s.revision,0);
 IF mode='save' THEN
  IF base IS NULL OR base<0 OR base>9007199254740990 OR raw IS NULL OR octet_length(raw) NOT BETWEEN 2 AND 2097152 THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
  j:=raw::jsonb;
  IF jsonb_typeof(j) IS DISTINCT FROM 'object' OR j#>>'{company,id}' IS DISTINCT FROM c::text OR jsonb_typeof(j->'summary') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'updatedAt') IS DISTINCT FROM 'string' OR j ?| ARRAY['accessToken','syncKey','authToken','sessionToken','medicalExams','medicalAlerts','workforceDetails','credentials','notifications'] THEN RAISE EXCEPTION 'invalid scope or restricted fields' USING ERRCODE='22023'; END IF;
  h:=encode(pg_catalog.sha256(convert_to(raw,'UTF8')),'hex');
  IF current_rev>0 AND s.sha256=h AND s.snapshot=raw THEN
   RETURN jsonb_build_object('ok',true,'companyId',c,'revision',current_rev,'sha256',s.sha256,'updatedAt',s.updated_at,'published',false);
  END IF;
  IF base<>current_rev THEN RETURN jsonb_build_object('ok',false,'code','DRAFT_CONFLICT','companyId',c,'revision',current_rev,'published',false); END IF;
  INSERT INTO auditar_sst.management_snapshot_drafts_v1(company_id,owner_id,revision,snapshot,sha256) VALUES(c,a,base+1,raw,h)
   ON CONFLICT(company_id,owner_id) DO UPDATE SET revision=excluded.revision,snapshot=excluded.snapshot,sha256=excluded.sha256,updated_at=now() RETURNING * INTO s;
  current_rev:=s.revision;
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'revision',current_rev,'sha256',s.sha256,'updatedAt',s.updated_at,'published',false);
END $$;


ALTER FUNCTION auditar_sst.management_snapshot_draft_v1(c uuid, mode text, base bigint, raw text) OWNER TO neondb_owner;

--

-- Name: native_device_login_eligible_v1(text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.native_device_login_eligible_v1(p_email text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
 SELECT coalesce(length(p_email) BETWEEN 3 AND 254 AND EXISTS(
 SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text AND i.active
 JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role IN ('admin','tecnico')
 WHERE lower(u.email)=lower(p_email) AND u."emailVerified" AND NOT coalesce(u.banned,false)
 AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
 WHERE m.identity_id=i.id AND m.active AND m.role IN ('technician','auditar_admin'))
 ),false)
$$;


ALTER FUNCTION auditar_sst.native_device_login_eligible_v1(p_email text) OWNER TO neondb_owner;

--

-- Name: native_login_allow_v1(text, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.native_login_allow_v1(p_ip text, p_account text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE k text; cap integer; n integer; w timestamptz:=date_bin(interval '10 minutes',clock_timestamp(),timestamptz '2020-01-01 00:00:00+00'); allowed boolean:=true;
BEGIN
 IF p_ip IS NULL OR p_ip !~ '^[a-f0-9]{64}$' OR p_account IS NULL OR p_account !~ '^[a-f0-9]{64}$' THEN RETURN false; END IF;
 -- Global first, bounding new bucket creation even under distributed abuse.
 FOR k,cap IN SELECT * FROM (VALUES ('global:'||repeat('0',64),300),('ip:'||p_ip,30),('account:'||p_account,10)) AS v(key,quota)
 LOOP
  INSERT INTO auditar_sst.native_login_limits_v1 AS l(bucket,window_start,attempts) VALUES(k,w,1)
  ON CONFLICT(bucket) DO UPDATE SET
   window_start=greatest(l.window_start,excluded.window_start),
   attempts=CASE WHEN l.window_start<excluded.window_start THEN 1 ELSE least(l.attempts+1,100001) END
  RETURNING attempts INTO n;
  IF n>cap THEN allowed:=false; EXIT; END IF;
 END LOOP;
 RETURN allowed;
END $_$;


ALTER FUNCTION auditar_sst.native_login_allow_v1(p_ip text, p_account text) OWNER TO neondb_owner;

--

-- Name: notification_queue_status(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.notification_queue_status() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ BEGIN PERFORM auditar_sst.require_global_admin(); RETURN jsonb_build_object('ok',true,'deliveryConfigured',false,'ready',(SELECT count(*) FROM auditar_sst.treatment_notification_queue WHERE status='ready'),'sent',(SELECT count(*) FROM auditar_sst.treatment_notification_queue WHERE status='sent'),'failed',(SELECT count(*) FROM auditar_sst.treatment_notification_queue WHERE status='failed'),'cancelled',(SELECT count(*) FROM auditar_sst.treatment_notification_queue WHERE status='cancelled')); END $$;


ALTER FUNCTION auditar_sst.notification_queue_status() OWNER TO neondb_owner;

--

-- Name: operational_draft_v1(uuid, text, text, text, bigint, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.operational_draft_v1(c uuid, k text, d text, mode text, base bigint DEFAULT NULL::bigint, raw text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); s auditar_sst.operational_drafts_v1%ROWTYPE; j jsonb; hash text; found_row boolean; result jsonb;
BEGIN
 IF a IS NULL OR NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF k IS NULL OR k NOT IN ('apr','ar','pt','pet','incident') OR d IS NULL OR d !~ '^[A-Za-z0-9_-]{5,80}$' OR mode IS NULL OR mode NOT IN ('read','save') THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT auditar_sst.staff_access(a,c) OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO s FROM auditar_sst.operational_drafts_v1 WHERE company_id=c AND owner_id=a AND kind=k AND draft_id=d;
 found_row:=FOUND;
 result:=jsonb_build_object('ok',true,'kind',k,'draftId',d,'revision',coalesce(s.revision,0),'snapshot',s.snapshot,'fingerprint',s.fingerprint,'status','draft','authorizesWork',false);
 IF mode='read' THEN RETURN result; END IF;
 IF base IS NULL OR base<0 OR base>9007199254740990 OR raw IS NULL OR octet_length(raw) NOT BETWEEN 2 AND 200000 THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
 j:=raw::jsonb;
 IF jsonb_typeof(j) IS DISTINCT FROM 'object' OR j->'version' IS DISTINCT FROM '1'::jsonb OR j->>'id' IS DISTINCT FROM d OR j->>'companyId' IS DISTINCT FROM c::text THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
 IF k='incident' THEN
  IF NOT auditar_sst.incident_snapshot_valid_v1(j) THEN RAISE EXCEPTION 'invalid incident draft' USING ERRCODE='22023'; END IF;
 ELSIF k='pet' THEN
  IF j->>'userId' IS DISTINCT FROM current_setting('auditar.subject',true) OR jsonb_typeof(j->'values') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'checks') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'checkNotes') IS DISTINCT FROM 'object' OR jsonb_typeof(j->'readings') IS DISTINCT FROM 'array' OR j-ARRAY['version','id','companyId','userId','values','checks','checkNotes','readings'] <> '{}'::jsonb THEN RAISE EXCEPTION 'invalid PET draft' USING ERRCODE='22023'; END IF;
  IF jsonb_array_length(j->'readings')>30 THEN RAISE EXCEPTION 'invalid readings' USING ERRCODE='22023'; END IF;
 ELSE
  IF j->>'kind' IS DISTINCT FROM k OR jsonb_typeof(j->'items') IS DISTINCT FROM 'array' OR j-ARRAY['version','id','kind','companyId','activity','sector','date','preparedBy','blockers','emergency','team','validUntil','authorizer','referenceAr','items'] <> '{}'::jsonb THEN RAISE EXCEPTION 'invalid risk draft' USING ERRCODE='22023'; END IF;
  IF jsonb_array_length(j->'items')>50 THEN RAISE EXCEPTION 'invalid items' USING ERRCODE='22023'; END IF;
 END IF;
 -- Preserve the exact UTF-8 content used for local document fingerprints.
 hash:=encode(sha256(convert_to(raw,'UTF8')),'hex');
 IF found_row AND s.fingerprint=hash AND s.snapshot=raw THEN RETURN result; END IF;
 IF base<>coalesce(s.revision,0) THEN RETURN result||jsonb_build_object('ok',false,'code','DRAFT_CONFLICT'); END IF;
 IF NOT found_row AND (SELECT count(*) FROM auditar_sst.operational_drafts_v1 WHERE company_id=c AND owner_id=a)>=200 THEN RAISE EXCEPTION 'pilot draft limit' USING ERRCODE='23514'; END IF;
 INSERT INTO auditar_sst.operational_drafts_v1(company_id,owner_id,kind,draft_id,revision,snapshot,fingerprint) VALUES(c,a,k,d,base+1,raw,hash)
 ON CONFLICT(company_id,owner_id,kind,draft_id) DO UPDATE SET revision=excluded.revision,snapshot=excluded.snapshot,fingerprint=excluded.fingerprint,updated_at=now() RETURNING * INTO s;
 RETURN jsonb_build_object('ok',true,'kind',k,'draftId',d,'revision',s.revision,'snapshot',s.snapshot,'fingerprint',s.fingerprint,'status','draft','authorizesWork',false);
END $_$;


ALTER FUNCTION auditar_sst.operational_draft_v1(c uuid, k text, d text, mode text, base bigint, raw text) OWNER TO neondb_owner;

--

-- Name: original_admin_pending_v1(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_admin_pending_v1() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE items jsonb; n bigint;
BEGIN
 PERFORM auditar_sst.require_global_admin();
 SELECT count(*) INTO n FROM auditar_sst.corrections k JOIN auditar_sst.companies c ON c.id=k.company_id AND c.active JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE k.status='pending' AND f.status<>'archived' AND i.status='published';
 IF n>500 THEN RAISE EXCEPTION 'too many results' USING ERRCODE='54000'; END IF;
 SELECT coalesce(jsonb_agg(x ORDER BY x->>'date' DESC,x->>'id'),'[]'::jsonb) INTO items FROM (
 SELECT jsonb_build_object('id',k.id,'companyId',c.id,'companyName',c.name,'ncId',f.id,'date',k.created_at,'note',k.description,'hasPhoto',EXISTS(SELECT 1 FROM auditar_sst.finding_correction_photos_v1 z WHERE z.company_id=k.company_id AND z.correction_id=k.id AND z.kind='after')) x
 FROM auditar_sst.corrections k JOIN auditar_sst.companies c ON c.id=k.company_id AND c.active JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE k.status='pending' AND f.status<>'archived' AND i.status='published'
 ) q;
 RETURN jsonb_build_object('ok',true,'items',items);
END $$;


ALTER FUNCTION auditar_sst.original_admin_pending_v1() OWNER TO neondb_owner;

--

-- Name: original_ai_reserve_v1(uuid, integer, integer, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_ai_reserve_v1(p_company uuid, p_attempts integer, p_global_cap integer, p_user_cap integer) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid; p jsonb; w date:=(clock_timestamp() AT TIME ZONE 'UTC')::date;
 g integer; u integer; k text;
BEGIN
 IF p_company IS NULL OR p_attempts IS NULL OR p_attempts NOT BETWEEN 1 AND 4
 OR p_global_cap IS NULL OR p_global_cap NOT BETWEEN 1 AND 1000
 OR p_user_cap IS NULL OR p_user_cap NOT BETWEEN 1 AND 100
 OR p_attempts>p_global_cap OR p_attempts>p_user_cap THEN RETURN false; END IF;
 a:=auditar_sst.actor_id(); IF a IS NULL THEN RETURN false; END IF;
 p:=auditar_sst.device_session();
 IF p->>'role' NOT IN ('admin','tecnico') OR NOT EXISTS(
 SELECT 1 FROM jsonb_array_elements(p->'companies') AS c
 WHERE c->>'id'=p_company::text AND c->>'role' IN ('technician','auditar_admin')
 ) THEN RETURN false; END IF;
 k:='user:'||a::text;
 -- Global lock first, so simultaneous instances cannot overrun either cap.
 INSERT INTO auditar_sst.original_ai_budget_v1 VALUES('global',w,0) ON CONFLICT DO NOTHING;
 SELECT CASE WHEN day_utc=w THEN attempts ELSE 0 END INTO g
 FROM auditar_sst.original_ai_budget_v1 WHERE bucket='global' FOR UPDATE;
 IF g+p_attempts>p_global_cap THEN RETURN false; END IF;
 INSERT INTO auditar_sst.original_ai_budget_v1 VALUES(k,w,0) ON CONFLICT DO NOTHING;
 SELECT CASE WHEN day_utc=w THEN attempts ELSE 0 END INTO u
 FROM auditar_sst.original_ai_budget_v1 WHERE bucket=k FOR UPDATE;
 IF u+p_attempts>p_user_cap THEN RETURN false; END IF;
 UPDATE auditar_sst.original_ai_budget_v1 SET day_utc=w,attempts=g+p_attempts WHERE bucket='global';
 UPDATE auditar_sst.original_ai_budget_v1 SET day_utc=w,attempts=u+p_attempts WHERE bucket=k;
 RETURN true;
END $$;


ALTER FUNCTION auditar_sst.original_ai_reserve_v1(p_company uuid, p_attempts integer, p_global_cap integer, p_user_cap integer) OWNER TO neondb_owner;

--

-- Name: original_alert_center_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_alert_center_v1(c uuid DEFAULT NULL::uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r text; perms jsonb; result jsonb;
BEGIN
 SELECT legacy_role,permissions INTO r,perms FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
 IF r IS NULL OR r NOT IN ('admin','tecnico','cliente') OR (c IS NULL AND r<>'admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF c IS NOT NULL THEN
  PERFORM auditar_sst.original_visible_catalog_v1(c,false);
  IF (r='cliente' AND NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false)) OR (r<>'cliente' AND NOT auditar_sst.staff_access(a,c)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 END IF;
 WITH companies AS (
  SELECT x.id,x.name FROM auditar_sst.companies x WHERE x.active AND (c IS NULL OR x.id=c) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=x.id AND z.archived)
  AND CASE WHEN r='cliente' THEN x.id=c ELSE auditar_sst.staff_access(a,x.id) END
 ), findings AS (
  SELECT f.*,co.name company_name FROM auditar_sst.findings f JOIN companies co ON co.id=f.company_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.status<>'archived'
 ), alerts AS (
  SELECT 'overdue' kind, f.company_id,f.company_name,f.id::text topic,f.title,f.due_at at,1::bigint quantity FROM findings f WHERE f.status='open' AND (f.due_at AT TIME ZONE 'America/Fortaleza')::date < (now() AT TIME ZONE 'America/Fortaleza')::date AND (r<>'cliente' OR perms->'naoConformidades'='true'::jsonb)
  UNION ALL SELECT 'critical',f.company_id,f.company_name,f.id::text,f.title,f.updated_at,1 FROM findings f WHERE f.status IN ('open','awaiting_validation') AND f.priority='critical' AND (r<>'cliente' OR perms->'naoConformidades'='true'::jsonb)
  UNION ALL SELECT 'validation',f.company_id,f.company_name,f.id::text,f.title,k.created_at,1 FROM findings f JOIN auditar_sst.corrections k ON k.company_id=f.company_id AND k.finding_id=f.id AND k.status='pending' WHERE r<>'cliente'
  UNION ALL SELECT 'reviewed',f.company_id,f.company_name,f.id::text,f.title||CASE k.status WHEN 'approved' THEN ' — correção validada' ELSE ' — correção devolvida' END,k.reviewed_at,1 FROM findings f JOIN auditar_sst.corrections k ON k.company_id=f.company_id AND k.finding_id=f.id AND k.status IN ('approved','rejected') WHERE r='cliente' AND k.submitted_by=a AND perms->'acoesCorretivas'='true'::jsonb AND perms->'naoConformidades'='true'::jsonb AND k.reviewed_at>=now()-interval '30 days'
 ), actual AS (
  SELECT * FROM alerts
  UNION ALL SELECT x.kind||'_expiry',co.id,co.name,x.id::text,x.title,(x.expires_on::timestamp AT TIME ZONE 'America/Fortaleza'),1 FROM companies co JOIN auditar_sst.original_validity_register_v1 x ON x.company_id=co.id WHERE r<>'cliente' AND NOT x.archived AND x.expires_on<=(now() AT TIME ZONE 'America/Fortaleza')::date+30
  UNION ALL SELECT 'visit',co.id,co.name,v.id::text,v.title,v.starts_at,1 FROM companies co JOIN auditar_sst.original_visit_agenda_v1 v ON v.company_id=co.id WHERE v.status='scheduled' AND v.starts_at>=now() AND v.starts_at<now()+interval '7 days' AND (r='admin' OR (r='tecnico' AND v.technician_id=a))
  UNION ALL SELECT 'report',co.id,co.name,i.id::text,i.title,i.updated_at,1 FROM companies co JOIN auditar_sst.inspections i ON i.company_id=co.id AND i.status='published' WHERE r='cliente' AND perms->'relatorios'='true'::jsonb AND i.updated_at>=now()-interval '30 days'
  UNION ALL SELECT 'message',co.id,co.name,e.topic_id,coalesce(f.title,'Comunicação geral'),max(e.created_at),count(*) FROM companies co JOIN auditar_sst.treatment_events e ON e.company_id=co.id LEFT JOIN findings f ON f.company_id=e.company_id AND f.id::text=e.topic_id LEFT JOIN auditar_sst.original_conversation_seen_v1 s ON s.company_id=e.company_id AND s.identity_id=a AND s.topic_id=e.topic_id
  WHERE (e.topic_id='GERAL' OR f.id IS NOT NULL) AND e.actor_id<>a AND e.created_at>coalesce(s.seen_at,'-infinity'::timestamptz) AND (CASE WHEN r='cliente' THEN e.actor_role IN ('admin','tecnico') AND perms->'tratativas'='true'::jsonb AND (e.topic_id='GERAL' OR perms->'naoConformidades'='true'::jsonb) ELSE e.actor_role='cliente' END) GROUP BY co.id,co.name,e.topic_id,f.title
 ), identified AS (SELECT *,md5(company_id::text||'|'||kind||'|'||topic||'|'||coalesce(extract(epoch from at)::text,'')||'|'||quantity::text)::uuid notification_id FROM actual),
 ranked AS (SELECT i.*,CASE WHEN i.kind='message' THEN false ELSE EXISTS(SELECT 1 FROM auditar_sst.original_alert_receipts_v1 z WHERE z.identity_id=a AND z.company_id=i.company_id AND z.notification_id=i.notification_id) END AS is_read,row_number() OVER(PARTITION BY i.kind ORDER BY i.at DESC NULLS LAST,i.company_id,i.topic) rn FROM identified i),
 counts AS (SELECT kind,sum(quantity) n FROM actual GROUP BY kind)
 SELECT jsonb_build_object('ok',true,'generatedAt',now(),'counts',coalesce((SELECT jsonb_object_agg(kind,n) FROM counts),'{}'::jsonb),'items',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q.at DESC NULLS LAST) FROM (SELECT kind,company_id AS "companyId",company_name AS "companyName",topic,title,at,quantity,notification_id AS "notificationId",is_read AS "read" FROM ranked WHERE rn<=50)q),'[]'::jsonb),'unreadVisible',(SELECT count(*) FROM ranked WHERE rn<=50 AND NOT is_read),'limited',EXISTS(SELECT 1 FROM ranked WHERE rn>50)) INTO result;
 RETURN result;
END $$;


ALTER FUNCTION auditar_sst.original_alert_center_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: original_alert_mark_read_v1(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_alert_mark_read_v1(c uuid, n uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); j jsonb;
BEGIN
 IF a IS NULL OR c IS NULL OR n IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 j:=auditar_sst.original_alert_center_v1(c);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(j->'items') AS e WHERE e->>'notificationId'=n::text AND e->>'kind'<>'message') THEN RAISE EXCEPTION 'notification no longer available' USING ERRCODE='P0002'; END IF;
 INSERT INTO auditar_sst.original_alert_receipts_v1(identity_id,company_id,notification_id) VALUES(a,c,n) ON CONFLICT DO NOTHING;
 RETURN jsonb_build_object('ok',true,'notificationId',n);
END $$;


ALTER FUNCTION auditar_sst.original_alert_mark_read_v1(c uuid, n uuid) OWNER TO neondb_owner;

--

-- Name: original_client_login_profile_v1(text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_client_login_profile_v1(p_email text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
 SELECT coalesce((SELECT jsonb_build_object('ok',true,'role','cliente','name',i.display_name,'account',i.auth_subject)
 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject
 WHERE i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active AND l.legacy_role='cliente'
 AND u."emailVerified" AND NOT coalesce(u.banned,false) AND (p_email IS NULL OR lower(u.email)=lower(p_email))
 AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active
 WHERE m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin')
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived))
 ),'{"ok":false}'::jsonb)
$$;


ALTER FUNCTION auditar_sst.original_client_login_profile_v1(p_email text) OWNER TO neondb_owner;

--

-- Name: original_client_pdfs_v1(uuid, uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_client_pdfs_v1(c uuid, i uuid DEFAULT NULL::uuid, u uuid DEFAULT NULL::uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r jsonb; item jsonb; raw bytea; fname text; h text;
BEGIN
 IF a IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='cliente' AND l.permissions->'relatorios'='true'::jsonb)
 OR NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF i IS NULL AND u IS NULL THEN
  WITH visible AS (SELECT id,legacy_id,inspected_at FROM auditar_sst.inspections WHERE company_id=c AND status='published' ORDER BY inspected_at DESC,id LIMIT 200),
  files AS (
   SELECT v.id AS "inspectionId",e.id AS "fileId",e.filename,'external' AS source,octet_length(e.data) size FROM visible v JOIN auditar_sst.external_reports_v1 e ON e.company_id=c AND e.inspection_id=v.id AND e.status='published'
   UNION ALL SELECT v.id,l.asset_id,'relatorio-'||l.asset_id||'.pdf','app',octet_length(p.data) FROM visible v JOIN auditar_sst.portal_media_links_v1 l ON l.company_id=c AND l.inspection_id=v.id AND l.record_id=v.legacy_id AND l.kind='pdf' JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id) WHERE p.mime='application/pdf')
  SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') INTO r FROM (SELECT * FROM files ORDER BY "inspectionId","fileId" LIMIT 1000)x;
  RETURN jsonb_build_object('ok',true,'items',r,'limited',jsonb_array_length(r)>=1000);
 END IF;
 IF i IS NULL OR u IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published') THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 SELECT e.data,e.filename,e.sha256 INTO raw,fname,h FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i AND e.id=u AND e.status='published';
 IF NOT FOUND THEN
 SELECT p.data,'relatorio-'||p.asset_id||'.pdf',p.checksum INTO raw,fname,h FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id) JOIN auditar_sst.inspections z ON z.company_id=l.company_id AND z.id=l.inspection_id AND z.legacy_id=l.record_id
 WHERE l.company_id=c AND l.inspection_id=i AND l.asset_id=u AND l.kind='pdf' AND p.mime='application/pdf' AND z.status='published';
 END IF;
 IF raw IS NULL OR octet_length(raw) NOT BETWEEN 16 AND 4194304 OR substring(raw from 1 for 5)<>convert_to('%PDF-','UTF8') OR encode(sha256(raw),'hex') IS DISTINCT FROM h THEN RAISE EXCEPTION 'unavailable' USING ERRCODE='P0002'; END IF;
 RETURN jsonb_build_object('ok',true,'inspectionId',i,'fileId',u,'filename',fname,'mime','application/pdf','base64',replace(encode(raw,'base64'),E'\n',''));
END $$;


ALTER FUNCTION auditar_sst.original_client_pdfs_v1(c uuid, i uuid, u uuid) OWNER TO neondb_owner;

--

-- Name: original_company_create_v1(text, text, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_company_create_v1(p_legacy_id text, p_name text, p_cnpj text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.require_global_admin(); c auditar_sst.companies%ROWTYPE; was_created boolean:=false;
BEGIN
 IF p_legacy_id IS NULL OR p_legacy_id !~ '^[A-Za-z0-9_-]{1,80}$' OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 1 AND 200 OR (p_cnpj IS NOT NULL AND p_cnpj !~ '^[0-9]{14}$') THEN
  RAISE EXCEPTION 'invalid company' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902602);
 SELECT * INTO c FROM auditar_sst.companies WHERE legacy_id=p_legacy_id FOR UPDATE;
 IF FOUND THEN
  IF NOT c.active OR c.name IS DISTINCT FROM p_name OR c.cnpj IS DISTINCT FROM p_cnpj OR NOT EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=c.id AND identity_id=a AND active AND role='auditar_admin') THEN
   RAISE EXCEPTION 'company conflict; archived or different registration' USING ERRCODE='23505';
  END IF;
 ELSE
  IF p_cnpj IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.companies WHERE cnpj=p_cnpj) THEN RAISE EXCEPTION 'cnpj conflict' USING ERRCODE='23505'; END IF;
  INSERT INTO auditar_sst.companies(legacy_id,name,cnpj,active) VALUES(p_legacy_id,p_name,p_cnpj,true) RETURNING * INTO c;
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c.id,a,'auditar_admin',true);
  was_created:=true;
 END IF;
 RETURN jsonb_build_object('ok',true,'created',was_created,'company',jsonb_build_object('id',c.id,'legacyId',c.legacy_id,'name',c.name,'cnpj',c.cnpj,'role','auditar_admin'));
END $_$;


ALTER FUNCTION auditar_sst.original_company_create_v1(p_legacy_id text, p_name text, p_cnpj text) OWNER TO neondb_owner;

--

-- Name: original_company_create_v2(text, text, text, text, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_company_create_v2(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE result jsonb; target uuid; c auditar_sst.companies%ROWTYPE;
BEGIN
 PERFORM auditar_sst.require_global_admin();
 IF (p_city IS NOT NULL AND (p_city<>btrim(p_city) OR length(p_city) NOT BETWEEN 1 AND 120 OR p_city ~ '[[:cntrl:]]')) OR (p_uf IS NOT NULL AND p_uf NOT IN ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO')) THEN
  RAISE EXCEPTION 'invalid location' USING ERRCODE='22023';
 END IF;
 -- Existing v1 owns identity creation, conflict checking and authorization.
 result:=auditar_sst.original_company_create_v1(p_legacy_id,p_name,p_cnpj);
 target:=(result->'company'->>'id')::uuid;
 SELECT * INTO STRICT c FROM auditar_sst.companies WHERE id=target FOR UPDATE;
 IF result->>'created'='true' THEN
  UPDATE auditar_sst.companies SET city=p_city,uf=p_uf WHERE id=target RETURNING * INTO c;
 ELSIF c.city IS DISTINCT FROM p_city OR c.uf IS DISTINCT FROM p_uf THEN
  RAISE EXCEPTION 'company location conflict' USING ERRCODE='23505';
 END IF;
 RETURN jsonb_set(result,'{company}',(result->'company')||jsonb_build_object('city',c.city,'uf',c.uf));
END $$;


ALTER FUNCTION auditar_sst.original_company_create_v2(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) OWNER TO neondb_owner;

--

-- Name: original_company_create_v3(text, text, text, text, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_company_create_v3(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); r jsonb; target uuid;
BEGIN
 r:=auditar_sst.original_company_create_v2(p_legacy_id,p_name,p_cnpj,p_city,p_uf);
 target:=(r->'company'->>'id')::uuid;
 IF r->>'created'='true' THEN
  INSERT INTO auditar_sst.original_company_enrollment_v1(company_id,enrolled_by) VALUES(target,a);
 ELSIF NOT EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 WHERE company_id=target) THEN
  RAISE EXCEPTION 'company not enrolled in lifecycle' USING ERRCODE='42501';
 END IF;
 RETURN r;
END $$;


ALTER FUNCTION auditar_sst.original_company_create_v3(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) OWNER TO neondb_owner;

--

-- Name: original_company_directory_v1(integer, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_company_directory_v1(p_limit integer, p_offset integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin();
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid page' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('ok',true,'limit',p_limit,'offset',p_offset,'items',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM (
 SELECT c.id,c.legacy_id AS "legacyId",c.name,c.cnpj,c.city,c.uf,c.active,
 EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 e WHERE e.company_id=c.id) AS "lifecycleEligible"
 FROM auditar_sst.companies c JOIN auditar_sst.memberships m ON m.company_id=c.id
 WHERE m.identity_id=a AND m.active AND m.role='auditar_admin' AND (c.active OR EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 e WHERE e.company_id=c.id))
 ORDER BY c.name,c.id LIMIT p_limit OFFSET p_offset)x),'[]'::jsonb));
END $$;


ALTER FUNCTION auditar_sst.original_company_directory_v1(p_limit integer, p_offset integer) OWNER TO neondb_owner;

--

-- Name: original_company_edit_v1(uuid, text, text, text, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_company_edit_v1(p_id uuid, p_name text, p_cnpj text, p_city text, p_uf text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.require_global_admin(); c auditar_sst.companies%ROWTYPE;
BEGIN
 IF p_id IS NULL OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 1 AND 200 OR p_name ~ '[[:cntrl:]]' OR (p_cnpj IS NOT NULL AND p_cnpj !~ '^[0-9]{14}$') OR (p_city IS NOT NULL AND (p_city<>btrim(p_city) OR length(p_city) NOT BETWEEN 1 AND 120 OR p_city ~ '[[:cntrl:]]')) OR (p_uf IS NOT NULL AND p_uf NOT IN ('AC','AL','AP','AM','BA','CE','DF','ES','GO','MA','MT','MS','MG','PA','PB','PR','PE','PI','RJ','RN','RS','RO','RR','SC','SP','SE','TO')) THEN
  RAISE EXCEPTION 'invalid company' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902602);
 SELECT * INTO c FROM auditar_sst.companies WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR NOT c.active OR NOT EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=p_id AND identity_id=a AND active AND role='auditar_admin') THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 IF p_cnpj IS NOT NULL AND EXISTS(SELECT 1 FROM auditar_sst.companies WHERE cnpj=p_cnpj AND id<>p_id) THEN RAISE EXCEPTION 'cnpj conflict' USING ERRCODE='23505'; END IF;
 UPDATE auditar_sst.companies SET name=p_name,cnpj=p_cnpj,city=p_city,uf=p_uf WHERE id=p_id RETURNING * INTO c;
 RETURN jsonb_build_object('ok',true,'company',jsonb_build_object('id',c.id,'legacyId',c.legacy_id,'name',c.name,'cnpj',c.cnpj,'city',c.city,'uf',c.uf,'role','auditar_admin'));
END $_$;


ALTER FUNCTION auditar_sst.original_company_edit_v1(p_id uuid, p_name text, p_cnpj text, p_city text, p_uf text) OWNER TO neondb_owner;

--

-- Name: original_company_management_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_company_management_v1(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); result jsonb; app jsonb; sync jsonb; recent jsonb; technicians jsonb; pub jsonb;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','') <> 'admin' OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 WITH types(k) AS (VALUES ('inspections'),('non_conformities'),('action_plans'),('training_controls'),('training_requirements'),('workers'),('sst_records'),('pgr_documents'),('worksites'),('company_units'),('sectors'),('evidence_photos'),('completion_photos'),('media_assets'),('checklist_templates'),('checklist_items'),('answers')),
 counts AS (SELECT d.table_name,count(*) FILTER(WHERE NOT d.deleted) n,count(*) total,max(d.updated_at) updated FROM auditar_sst.device_records d WHERE d.company_id=c GROUP BY d.table_name)
 SELECT jsonb_object_agg(k,jsonb_build_object('count',CASE WHEN total IS NOT NULL THEN n ELSE NULL END,'received',total IS NOT NULL,'lastSync',updated)) INTO app FROM types LEFT JOIN counts ON table_name=k;
 SELECT jsonb_build_object('lastSync',max(updated_at),'records',count(*) FILTER(WHERE NOT deleted),'received',count(*)>0,'android',count(*) FILTER(WHERE NOT deleted AND source_platform='android'),'windows',count(*) FILTER(WHERE NOT deleted AND source_platform='windows')) INTO sync FROM auditar_sst.device_records WHERE company_id=c;
 SELECT jsonb_build_object(
 'publishedInspections',(SELECT count(*) FROM auditar_sst.inspections WHERE company_id=c AND status='published'),
 'publishedAppInspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c AND i.status='published' AND i.legacy_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i.id AND e.status='published')),
 'publishedExternalReports',(SELECT count(*) FROM auditar_sst.external_reports_v1 WHERE company_id=c AND status='published'),
 'externalDrafts',(SELECT count(*) FROM auditar_sst.external_reports_v1 WHERE company_id=c AND status='draft'),
 'internalPdfLinks',(SELECT count(*) FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.inspections i ON i.company_id=l.company_id AND i.id=l.inspection_id WHERE l.company_id=c AND l.kind='pdf' AND i.status='published'),
 'photoLinks',(SELECT count(*) FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.inspections i ON i.company_id=l.company_id AND i.id=l.inspection_id WHERE l.company_id=c AND l.kind='photo' AND i.status='published'),
 'documents',(SELECT count(*) FROM auditar_sst.documents WHERE company_id=c),
 'open',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='open'),
 'awaiting',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='awaiting_validation'),
 'resolved',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status='resolved'),
 'immediate',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status IN ('open','awaiting_validation') AND f.priority='critical'),
 'tasks',(SELECT count(*) FROM auditar_sst.operational_tasks WHERE company_id=c),
 'managementDrafts',(SELECT count(*) FROM auditar_sst.management_snapshot_drafts_v1 WHERE company_id=c),
 'operationalDrafts',(SELECT count(*) FROM auditar_sst.operational_drafts_v1 WHERE company_id=c)
 ) INTO pub;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.inspected_at DESC,x.id),'[]'::jsonb) INTO recent FROM (
 SELECT i.id,i.title,i.site,i.inspected_at,coalesce(a.display_name,'Não informado') author,CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=i.id AND e.status='published') THEN 'external' WHEN i.legacy_id IS NOT NULL THEN 'app_linked' ELSE 'portal' END source
 FROM auditar_sst.inspections i LEFT JOIN auditar_sst.identities a ON a.id=i.author_id WHERE i.company_id=c AND i.status='published' ORDER BY i.inspected_at DESC,i.id LIMIT 12)x;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.last_sync DESC,x.name),'[]'::jsonb) INTO technicians FROM (
 SELECT coalesce(i.display_name,'Não informado') name,d.updated_by,max(d.updated_at) last_sync,count(*) FILTER(WHERE NOT d.deleted) records,array_agg(DISTINCT d.source_platform) platforms FROM auditar_sst.device_records d LEFT JOIN auditar_sst.identities i ON i.id=d.updated_by WHERE d.company_id=c GROUP BY d.updated_by,i.display_name ORDER BY last_sync DESC LIMIT 30)x;
 RETURN jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),'app',app,'sync',sync,'published',pub,'recentInspections',recent,'technicians',technicians,'lastClientAccessAt',(SELECT last_access_at FROM auditar_sst.original_client_panel_access_v1 WHERE company_id=c));
END $$;


ALTER FUNCTION auditar_sst.original_company_management_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: original_company_set_active_v1(uuid, boolean); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_company_set_active_v1(p_id uuid, p_active boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); c auditar_sst.companies%ROWTYPE;
BEGIN
 IF p_id IS NULL OR p_active IS NULL THEN RAISE EXCEPTION 'invalid company status' USING ERRCODE='22023'; END IF;
 -- Same locks as company creation and technician enrollment; deterministic order.
 PERFORM pg_advisory_xact_lock(471902602);
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO c FROM auditar_sst.companies WHERE id=p_id FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM auditar_sst.original_company_enrollment_v1 e WHERE e.company_id=p_id)
 OR NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=p_id AND m.identity_id=a AND m.active AND m.role='auditar_admin') THEN
  RAISE EXCEPTION 'company lifecycle unavailable' USING ERRCODE='42501';
 END IF;
 IF c.active IS DISTINCT FROM p_active THEN
  -- Never restore access for existing technical/client/CIPA links implicitly.
  IF EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=p_id AND m.active AND m.role<>'auditar_admin')
  OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links l WHERE l.company_id=p_id AND l.active) THEN
   RAISE EXCEPTION 'review active company links first' USING ERRCODE='23514';
  END IF;
  UPDATE auditar_sst.companies SET active=p_active WHERE id=p_id RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',c.id,'active',c.active);
END $$;


ALTER FUNCTION auditar_sst.original_company_set_active_v1(p_id uuid, p_active boolean) OWNER TO neondb_owner;

--

-- Name: original_conversation_v1(uuid, text, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_conversation_v1(c uuid, t text, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r text; result jsonb; stamp timestamptz;
BEGIN
 IF mode IS NULL OR mode NOT IN ('inbox','read','post') THEN RAISE EXCEPTION 'invalid' USING ERRCODE='22023';END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 r:=auditar_sst.treatment_role(c,CASE WHEN mode='inbox' THEN 'GERAL' ELSE t END);
 IF r='cliente' AND NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF r IN ('admin','tecnico') AND NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF mode='inbox' THEN
  WITH topics AS (SELECT 'GERAL'::text id,'Comunicação geral'::text title UNION ALL SELECT f.id::text,f.title FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND (r<>'cliente' OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND permissions->'naoConformidades'='true'::jsonb))),
  counts AS (SELECT e.topic_id,max(e.created_at) latest,count(*) FILTER(WHERE e.actor_id<>a AND CASE WHEN r='cliente' THEN e.actor_role IN ('admin','tecnico') ELSE e.actor_role='cliente' END AND e.created_at>coalesce(s.seen_at,'-infinity'::timestamptz)) unread FROM auditar_sst.treatment_events e LEFT JOIN auditar_sst.original_conversation_seen_v1 s ON s.company_id=e.company_id AND s.identity_id=a AND s.topic_id=e.topic_id WHERE e.company_id=c GROUP BY e.topic_id),
  rows AS (SELECT t.id,t.title,coalesce(k.unread,0) unread,k.latest FROM topics t LEFT JOIN counts k ON k.topic_id=t.id ORDER BY coalesce(k.unread,0) DESC,k.latest DESC NULLS LAST,t.title LIMIT 251)
  SELECT jsonb_build_object('ok',true,'companyId',c,'items',coalesce(jsonb_agg(to_jsonb(rows)),'[]'),'unread',coalesce(sum(unread),0),'limited',count(*)>=251) INTO result FROM rows;
  RETURN result;
 END IF;
 IF mode='post' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-ARRAY['requestId','message'])<>'{}' OR jsonb_typeof(p->'message') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'requestId') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid' USING ERRCODE='22023';END IF;
  PERFORM auditar_sst.treatment_post(c,t,p||jsonb_build_object('type','mensagem'));
 END IF;
 -- Serialize read watermark with the existing posting lock, so concurrent posts cannot be skipped.
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 result:=auditar_sst.treatment_list(c,t);
 SELECT max(created_at) INTO stamp FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t;
 IF stamp IS NOT NULL THEN INSERT INTO auditar_sst.original_conversation_seen_v1 AS s(company_id,identity_id,topic_id,seen_at) VALUES(c,a,t,stamp) ON CONFLICT(company_id,identity_id,topic_id) DO UPDATE SET seen_at=greatest(s.seen_at,excluded.seen_at);END IF;
 RETURN result;
END $$;


ALTER FUNCTION auditar_sst.original_conversation_v1(c uuid, t text, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: original_deadline_center_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_deadline_center_v1(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; result jsonb;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 WITH f AS (
 SELECT x.id,x.title,x.due_at,x.priority,coalesce(y.responsible,'') responsible FROM auditar_sst.findings x
 JOIN auditar_sst.inspections i ON i.company_id=x.company_id AND i.id=x.inspection_id AND i.status='published'
 LEFT JOIN auditar_sst.finding_action_assignments_v1 y ON y.company_id=x.company_id AND y.finding_id=x.id
 WHERE x.company_id=c AND x.status='open'
 ), items AS (
 SELECT 'action' kind,id,title,(due_at AT TIME ZONE 'America/Fortaleza')::date deadline,priority,responsible,NULL::timestamptz planned_at FROM f
 UNION ALL SELECT 'contract',id,label,ends,NULL::text,''::text,NULL::timestamptz FROM auditar_sst.original_visit_contracts_v1 WHERE company_id=c AND starts<=today+30
 UNION ALL SELECT 'visit',x.id,x.title,(x.ends_at AT TIME ZONE 'America/Fortaleza')::date,NULL::text,coalesce(i.display_name,''),x.starts_at FROM auditar_sst.original_visit_agenda_v1 x LEFT JOIN auditar_sst.identities i ON i.id=x.technician_id WHERE x.company_id=c AND x.status='scheduled'
 UNION ALL SELECT x.kind,x.id,x.title,x.expires_on,NULL::text,x.subject_label,NULL::timestamptz FROM auditar_sst.original_validity_register_v1 x WHERE x.company_id=c AND NOT x.archived
 ), classified AS (
 SELECT *,deadline-today days,CASE WHEN deadline IS NULL THEN 'no_date' WHEN deadline<today THEN 'overdue' WHEN deadline=today THEN 'today' WHEN deadline<=today+7 THEN 'week' WHEN deadline<=today+30 THEN 'month' ELSE 'later' END bucket FROM items
 ), counts AS (SELECT bucket,count(*) n FROM classified GROUP BY bucket),
 ranked AS (SELECT *,row_number() OVER(PARTITION BY bucket ORDER BY deadline NULLS LAST,kind,id) rn FROM classified)
 SELECT jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),'today',today,'counts',coalesce((SELECT jsonb_object_agg(bucket,n) FROM counts),'{}'::jsonb),'items',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY deadline NULLS LAST,kind,id) FROM (SELECT kind,id,title,deadline,priority,responsible,planned_at,days,bucket FROM ranked WHERE rn<=100)q),'[]'::jsonb),'limited',EXISTS(SELECT 1 FROM ranked WHERE rn>100)) INTO result;
 RETURN result;
END $$;


ALTER FUNCTION auditar_sst.original_deadline_center_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: original_evidence_photo_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_evidence_photo_v1(k uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); c uuid; n bigint; bytes bytea; h text;
BEGIN
 IF a IS NULL OR k IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT count(*) INTO n
 FROM auditar_sst.corrections x JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id
 JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE x.id=k AND f.status<>'archived' AND i.status='published' AND auditar_sst.staff_access(a,x.company_id);
 IF n<>1 THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 SELECT x.company_id INTO STRICT c
 FROM auditar_sst.corrections x JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id
 JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
 WHERE x.id=k AND f.status<>'archived' AND i.status='published' AND auditar_sst.staff_access(a,x.company_id);
 SELECT z.data,z.sha256 INTO bytes,h FROM auditar_sst.finding_correction_photos_v1 z
 WHERE z.company_id=c AND z.correction_id=k AND z.kind='after';
 IF NOT FOUND OR bytes IS NULL OR octet_length(bytes) NOT BETWEEN 16 AND 524288 OR
 substring(bytes from 1 for 3)<>decode('ffd8ff','hex') OR substring(bytes from octet_length(bytes)-1 for 2)<>decode('ffd9','hex')
 OR h IS DISTINCT FROM encode(sha256(bytes),'hex') THEN RAISE EXCEPTION 'photo unavailable' USING ERRCODE='P0002'; END IF;
 RETURN jsonb_build_object('ok',true,'mimeType','image/jpeg','base64',replace(encode(bytes,'base64'),E'\n',''));
END $$;


ALTER FUNCTION auditar_sst.original_evidence_photo_v1(k uuid) OWNER TO neondb_owner;

--

-- Name: original_evidence_queue_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_evidence_queue_v1(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); items jsonb; n bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR NOT (
 coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)
 ) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT count(*) INTO n FROM auditar_sst.corrections k JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE k.company_id=c AND k.status='pending' AND f.status<>'archived' AND i.status='published';
 IF n>500 THEN RAISE EXCEPTION 'too many results' USING ERRCODE='54000'; END IF;
 SELECT coalesce(jsonb_agg(x ORDER BY x->>'date' DESC,x->>'id'),'[]'::jsonb) INTO items FROM (
 SELECT jsonb_build_object('id',k.id,'ncId',f.id,'date',k.created_at,'note',k.description,'status','PENDENTE_VALIDACAO','hasPhoto',EXISTS(SELECT 1 FROM auditar_sst.finding_correction_photos_v1 z WHERE z.company_id=k.company_id AND z.correction_id=k.id AND z.kind='after')) x
 FROM auditar_sst.corrections k JOIN auditar_sst.findings f ON f.company_id=k.company_id AND f.id=k.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE k.company_id=c AND k.status='pending' AND f.status<>'archived' AND i.status='published'
 ) q;
 RETURN jsonb_build_object('ok',true,'evidences',items);
END $$;


ALTER FUNCTION auditar_sst.original_evidence_queue_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: original_global_agenda_v1(date, date); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_global_agenda_v1(lo date, hi date) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); result jsonb;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF lo IS NULL OR hi IS NULL OR hi<=lo OR hi-lo>42 OR lo<'2000-01-01' OR hi>'2100-01-01' THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
 WITH allowed AS (
 SELECT c.id,c.name FROM auditar_sst.companies c WHERE c.active AND auditar_sst.staff_access(a,c.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived)
 ), scoped AS (
 SELECT v.id,v.company_id AS "companyId",co.name AS "companyName",v.technician_id AS "technicianId",i.display_name AS "technicianName",v.title,v.starts_at AS "startsAt",v.ends_at AS "endsAt",v.status,
 EXISTS(SELECT 1 FROM auditar_sst.original_visit_agenda_v1 x JOIN allowed ac ON ac.id=x.company_id WHERE v.status='scheduled' AND v.technician_id IS NOT NULL AND x.technician_id=v.technician_id AND x.status='scheduled' AND (x.company_id,x.id)<>(v.company_id,v.id) AND tstzrange(x.starts_at,x.ends_at,'[)')&&tstzrange(v.starts_at,v.ends_at,'[)')) conflict
 FROM allowed co JOIN auditar_sst.original_visit_agenda_v1 v ON v.company_id=co.id LEFT JOIN auditar_sst.identities i ON i.id=v.technician_id
 WHERE v.starts_at<(hi::timestamp AT TIME ZONE 'America/Fortaleza') AND v.ends_at>(lo::timestamp AT TIME ZONE 'America/Fortaleza')
 ), limited AS (SELECT * FROM scoped ORDER BY "startsAt",id LIMIT 2000),
 counts AS (SELECT status,count(*) n FROM scoped GROUP BY status)
 SELECT jsonb_build_object('ok',true,'from',lo,'to',hi,'generatedAt',now(),'total',(SELECT count(*) FROM scoped),'limited',(SELECT count(*)>2000 FROM scoped),'counts',coalesce((SELECT jsonb_object_agg(status,n) FROM counts),'{}'::jsonb),'conflicts',(SELECT count(*) FROM scoped WHERE conflict),
 'events',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q."startsAt",q.id) FROM limited q),'[]'::jsonb),
 'companies',coalesce((SELECT jsonb_agg(to_jsonb(co) ORDER BY co.name,co.id) FROM allowed co),'[]'::jsonb),
 'technicians',coalesce((SELECT jsonb_agg(jsonb_build_object('id',i.id,'name',i.display_name) ORDER BY i.display_name,i.id) FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role='tecnico' WHERE i.active AND EXISTS(SELECT 1 FROM allowed co WHERE auditar_sst.staff_access(i.id,co.id))),'[]'::jsonb)) INTO result;
 RETURN result;
END $$;


ALTER FUNCTION auditar_sst.original_global_agenda_v1(lo date, hi date) OWNER TO neondb_owner;

--

-- Name: original_live_plan_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_live_plan_v1(c uuid, fid uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); f auditar_sst.findings%ROWTYPE; staff boolean; client boolean; may_submit boolean; role_ text; perms jsonb; row_ auditar_sst.finding_action_assignments_v1%ROWTYPE; progress text; hist jsonb; pending jsonb; result jsonb; op uuid; h text; prior auditar_sst.sync_operations%ROWTYPE; note text; decision text;
BEGIN
 SELECT legacy_role,permissions INTO role_,perms FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
 staff:=coalesce(role_ IN ('admin','tecnico') AND auditar_sst.staff_access(a,c) AND (auditar_sst.company_role(c) IN ('technician','auditar_admin') OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='admin' AND all_companies)),false);
 client:=coalesce(role_='cliente' AND auditar_sst.company_role(c) IN ('client','company_admin') AND perms->'naoConformidades'='true'::jsonb AND perms->'acoesCorretivas'='true'::jsonb,false);
 may_submit:=client AND coalesce(perms->'enviarEvidencia'='true'::jsonb,false);
 IF NOT(staff OR client) OR mode IS NULL OR mode NOT IN ('read','progress','submit','review','save','extension') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF mode<>'read' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>1410000 OR coalesce(p->>'operationId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
 END IF;
 SELECT x.* INTO f FROM auditar_sst.findings x JOIN auditar_sst.inspections i ON i.company_id=x.company_id AND i.id=x.inspection_id WHERE x.company_id=c AND x.id=fid AND x.status<>'archived' AND i.status='published';
 IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='save' THEN
  IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  PERFORM auditar_sst.finding_action_v1(c,fid,'save',p);
 ELSIF mode='submit' THEN
  IF NOT may_submit THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  IF p?'after' THEN PERFORM auditar_sst.finding_correction_evidence_v1(c,fid,'submit',p);
  ELSE
   IF (p-ARRAY['operationId','description','confirmed','reviewedForPrivacy'])<>'{}' OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR p->'reviewedForPrivacy' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'description') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
   PERFORM auditar_sst.submit_correction(c,fid,p->>'description',(p->>'operationId')::uuid,encode(sha256(convert_to(jsonb_build_array('live_plan_submit',fid,p)::text,'UTF8')),'hex'));
  END IF;
 ELSIF mode='review' THEN
  IF NOT staff THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  IF (p-ARRAY['operationId','correctionId','decision','reason'])<>'{}' OR coalesce(p->>'correctionId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR NOT EXISTS(SELECT 1 FROM auditar_sst.corrections WHERE company_id=c AND finding_id=fid AND id=(p->>'correctionId')::uuid) THEN RAISE EXCEPTION 'invalid correction' USING ERRCODE='22023';END IF;
  PERFORM auditar_sst.review_correction(c,(p->>'correctionId')::uuid,p->>'decision',p->>'reason',(p->>'operationId')::uuid,encode(sha256(convert_to(jsonb_build_array('live_plan_review',fid,p)::text,'UTF8')),'hex'));
 ELSIF mode IN ('progress','extension') THEN
  IF NOT client THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
  IF (p-ARRAY['operationId','note'])<>'{}' OR jsonb_typeof(p->'note') IS DISTINCT FROM 'string' OR length(btrim(p->>'note')) NOT BETWEEN 1 AND 4000 THEN RAISE EXCEPTION 'invalid note' USING ERRCODE='22023';END IF;
  op:=(p->>'operationId')::uuid;h:=encode(sha256(convert_to(jsonb_build_array('live_plan',mode,fid,p)::text,'UTF8')),'hex');
  PERFORM pg_advisory_xact_lock(hashtextextended(c::text||':'||a::text||':'||op::text,0));
  SELECT * INTO prior FROM auditar_sst.sync_operations WHERE company_id=c AND actor_id=a AND operation_id=op;
  IF FOUND THEN IF prior.request_hash<>h THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505';END IF;
  ELSE
   SELECT * INTO f FROM auditar_sst.findings WHERE company_id=c AND id=fid FOR UPDATE;
   IF f.status<>'open' THEN RAISE EXCEPTION 'finding not open' USING ERRCODE='23514';END IF;
   INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,CASE mode WHEN 'progress' THEN 'live_plan_started' ELSE 'live_plan_extension_requested' END,'finding',fid,jsonb_build_object('note',btrim(p->>'note')));
   INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(c,a,op,h,'{"ok":true}');
  END IF;
 END IF;
 SELECT * INTO f FROM auditar_sst.findings WHERE company_id=c AND id=fid;
 SELECT * INTO row_ FROM auditar_sst.finding_action_assignments_v1 WHERE company_id=c AND finding_id=fid;
 progress:=CASE WHEN f.status='open' AND EXISTS(SELECT 1 FROM auditar_sst.audit_events e WHERE e.company_id=c AND e.entity_type='finding' AND e.entity_id=fid AND e.event_type='live_plan_started' AND e.created_at>coalesce((SELECT max(k.reviewed_at) FROM auditar_sst.corrections k WHERE k.company_id=c AND k.finding_id=fid AND k.status='rejected'),'-infinity'::timestamptz)) THEN 'doing' ELSE f.status END;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.at DESC),'[]') INTO hist FROM (SELECT e.created_at at,e.event_type kind,CASE WHEN e.event_type IN ('correction_approved','correction_rejected') THEN (SELECT k.review_reason FROM auditar_sst.corrections k WHERE k.company_id=c AND k.finding_id=fid AND k.id::text=e.metadata->>'correction_id') WHEN staff OR e.actor_id=a OR e.event_type='finding_action_updated' THEN coalesce(e.metadata->>'note',e.metadata->>'reason') END note,CASE WHEN staff THEN (SELECT i.display_name FROM auditar_sst.identities i WHERE i.id=e.actor_id) WHEN e.actor_id=a THEN 'Você' ELSE 'Equipe responsável' END actor FROM auditar_sst.audit_events e WHERE e.company_id=c AND e.entity_type='finding' AND e.entity_id=fid AND e.event_type IN ('live_plan_started','live_plan_extension_requested','finding_action_updated','correction_submitted','correction_approved','correction_rejected') ORDER BY e.created_at DESC LIMIT 40)x;
 IF staff THEN SELECT to_jsonb(x) INTO pending FROM (SELECT k.id,k.description,k.created_at,EXISTS(SELECT 1 FROM auditar_sst.finding_correction_photos_v1 z WHERE z.company_id=c AND z.correction_id=k.id AND z.kind='after') "hasPhoto" FROM auditar_sst.corrections k WHERE k.company_id=c AND k.finding_id=fid AND k.status='pending' ORDER BY k.created_at DESC LIMIT 1)x; END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'findingId',fid,'status',progress,'revision',f.revision,'responsible',row_.responsible,'action',row_.action_text,'recommendation',f.recommendation,'dueAt',f.due_at,'canEdit',staff AND f.status='open','canProgress',client AND f.status='open','canSubmit',may_submit AND f.status='open','canReview',staff AND f.status='awaiting_validation' AND pending IS NOT NULL,'pending',pending,'history',hist);
END $_$;


ALTER FUNCTION auditar_sst.original_live_plan_v1(c uuid, fid uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: original_monthly_services_v1(uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_monthly_services_v1(c uuid, period text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text; perms jsonb; lo timestamptz; hi timestamptz; month_start date; result jsonb; show_reports boolean; show_findings boolean; show_corrections boolean;
BEGIN
 SELECT legacy_role,permissions INTO r,perms FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active;
 IF c IS NULL OR r IS NULL OR r NOT IN ('admin','cliente') OR (r='admin' AND NOT auditar_sst.staff_access(a,c)) OR (r='cliente' AND NOT coalesce(auditar_sst.company_role(c) IN ('client','company_admin'),false)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF period IS NULL OR period !~ '^(20[0-9]{2})-(0[1-9]|1[0-2])$' THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023';END IF;
 month_start:=(period||'-01')::date;lo:=month_start::timestamp AT TIME ZONE 'America/Fortaleza';hi:=(month_start+interval '1 month') AT TIME ZONE 'America/Fortaleza';
 show_reports:=r='admin' OR coalesce(perms->'relatorios'='true'::jsonb,false);
 show_findings:=r='admin' OR coalesce(perms->'naoConformidades'='true'::jsonb,false);
 show_corrections:=show_findings AND (r='admin' OR coalesce(perms->'acoesCorretivas'='true'::jsonb,false));
 IF NOT(show_reports OR show_findings) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 WITH published AS (SELECT * FROM auditar_sst.inspections WHERE company_id=c AND status='published'),
 visits AS (SELECT * FROM published WHERE inspected_at>=lo AND inspected_at<hi),
 events AS (
 SELECT 'inspection' kind,v.inspected_at at,v.title,v.site,CASE WHEN EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published') THEN 'Inspeção de relatório externo' WHEN v.legacy_id IS NOT NULL THEN 'Inspeção vinculada ao app' ELSE 'Inspeção publicada' END detail FROM visits v WHERE show_reports
 UNION ALL SELECT 'external_pdf',e.published_at,i.title,i.site,'Relatório externo publicado' FROM published i JOIN auditar_sst.external_reports_v1 e ON e.company_id=c AND e.inspection_id=i.id AND e.status='published' WHERE show_reports AND e.published_at>=lo AND e.published_at<hi
 UNION ALL SELECT 'internal_pdf',l.shared_at,i.title,i.site,'PDF do aplicativo compartilhado' FROM published i JOIN auditar_sst.portal_media_links_v1 l ON l.company_id=c AND l.inspection_id=i.id AND l.kind='pdf' WHERE show_reports AND l.shared_at>=lo AND l.shared_at<hi
 UNION ALL SELECT 'finding',f.created_at,f.title,i.site,'Não conformidade registrada' FROM published i JOIN auditar_sst.findings f ON f.company_id=c AND f.inspection_id=i.id AND f.status<>'archived' WHERE show_findings AND f.created_at>=lo AND f.created_at<hi
 UNION ALL SELECT 'validated',k.reviewed_at,f.title,i.site,'Correção validada pela Auditar' FROM published i JOIN auditar_sst.findings f ON f.company_id=c AND f.inspection_id=i.id AND f.status<>'archived' JOIN auditar_sst.corrections k ON k.company_id=c AND k.finding_id=f.id AND k.status='approved' WHERE show_corrections AND k.reviewed_at>=lo AND k.reviewed_at<hi
 UNION ALL SELECT 'returned',k.reviewed_at,f.title,i.site,'Correção devolvida para adequação' FROM published i JOIN auditar_sst.findings f ON f.company_id=c AND f.inspection_id=i.id AND f.status<>'archived' JOIN auditar_sst.corrections k ON k.company_id=c AND k.finding_id=f.id AND k.status='rejected' WHERE show_corrections AND k.reviewed_at>=lo AND k.reviewed_at<hi
 ), counts AS (SELECT kind,count(*) n FROM events GROUP BY kind)
 SELECT jsonb_build_object('ok',true,'companyId',c,'period',period,'generatedAt',now(),
 'counts',jsonb_build_object('inspection',CASE WHEN show_reports THEN coalesce((SELECT n FROM counts WHERE kind='inspection'),0) END,'internal_pdf',CASE WHEN show_reports THEN coalesce((SELECT n FROM counts WHERE kind='internal_pdf'),0) END,'external_pdf',CASE WHEN show_reports THEN coalesce((SELECT n FROM counts WHERE kind='external_pdf'),0) END,'finding',CASE WHEN show_findings THEN coalesce((SELECT n FROM counts WHERE kind='finding'),0) END,'validated',CASE WHEN show_corrections THEN coalesce((SELECT n FROM counts WHERE kind='validated'),0) END,'returned',CASE WHEN show_corrections THEN coalesce((SELECT n FROM counts WHERE kind='returned'),0) END),
 'items',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC,x.kind,x.title) FROM (SELECT * FROM events ORDER BY at DESC,kind,title LIMIT 200)x),'[]'::jsonb),'limited',(SELECT count(*)>200 FROM events),
 'app',CASE WHEN r='admin' THEN jsonb_build_object('received',EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c),'lastSync',(SELECT max(updated_at) FROM auditar_sst.device_records WHERE company_id=c),'updatedRecords',(SELECT count(*) FROM auditar_sst.device_records WHERE company_id=c AND NOT deleted AND updated_at>=lo AND updated_at<hi)) ELSE NULL END)
 INTO result;
 RETURN result;
END $_$;


ALTER FUNCTION auditar_sst.original_monthly_services_v1(c uuid, period text) OWNER TO neondb_owner;

--

-- Name: original_panel_archive_change_v1(uuid, boolean, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_panel_archive_change_v1(c uuid, desired boolean, why text DEFAULT ''::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); previous boolean; note text:=btrim(coalesce(why,''));
BEGIN
 IF c IS NULL OR desired IS NULL OR length(note)>1000 THEN RAISE EXCEPTION 'invalid parameters' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='P0002'; END IF;
 SELECT archived INTO previous FROM auditar_sst.original_panel_archive_v1 WHERE company_id=c;
 IF coalesce(previous,false)=desired THEN RETURN jsonb_build_object('ok',true,'changed',false,'archived',desired); END IF;
 INSERT INTO auditar_sst.original_panel_archive_v1(company_id,archived,changed_by,reason) VALUES(c,desired,a,note)
 ON CONFLICT(company_id) DO UPDATE SET archived=excluded.archived,changed_by=excluded.changed_by,changed_at=now(),reason=excluded.reason;
 INSERT INTO auditar_sst.original_panel_archive_events_v1(company_id,actor_id,archived,reason) VALUES(c,a,desired,note);
 RETURN jsonb_build_object('ok',true,'changed',true,'archived',desired);
END $$;


ALTER FUNCTION auditar_sst.original_panel_archive_change_v1(c uuid, desired boolean, why text) OWNER TO neondb_owner;

--

-- Name: original_panel_archived_v1(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_panel_archived_v1() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); items jsonb; n bigint;
BEGIN
 SELECT count(*) INTO n FROM auditar_sst.original_panel_archive_v1 WHERE archived;
 IF n>500 THEN RAISE EXCEPTION 'too many records' USING ERRCODE='54000'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('companyId',c.id,'name',c.name,'cnpj',coalesce(c.cnpj,''),'city','','uf','','archivedAt',s.changed_at,'reason',s.reason) ORDER BY s.changed_at DESC,c.id),'[]'::jsonb) INTO items
 FROM auditar_sst.original_panel_archive_v1 s JOIN auditar_sst.companies c ON c.id=s.company_id WHERE s.archived;
 RETURN jsonb_build_object('ok',true,'items',items);
END $$;


ALTER FUNCTION auditar_sst.original_panel_archived_v1() OWNER TO neondb_owner;

--

-- Name: original_panel_session_v1(text, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_panel_session_v1(mode text, h text, ttl integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid; sub text;
BEGIN
 IF mode IS NULL OR mode NOT IN ('issue','resolve','revoke') OR h IS NULL OR h !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'invalid session operation' USING ERRCODE='22023'; END IF;
 IF mode='issue' THEN
  IF ttl IS NULL OR ttl NOT BETWEEN 1 AND 600 THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
  a:=auditar_sst.actor_id();
  IF coalesce((auditar_sst.original_client_login_profile_v1(NULL)->>'ok')::boolean,false) IS NOT TRUE THEN a:=auditar_sst.require_global_admin(); END IF;
  SELECT i.auth_subject INTO sub FROM auditar_sst.identities i JOIN neon_auth."user" u ON u.id::text=i.auth_subject WHERE i.id=a AND i.active AND u."emailVerified" AND NOT coalesce(u.banned,false) FOR UPDATE OF i;
  IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  DELETE FROM auditar_sst.original_panel_sessions_v1 WHERE identity_id=a AND expires_at<=now();
  IF (SELECT count(*) FROM auditar_sst.original_panel_sessions_v1 WHERE identity_id=a)>=5 THEN RAISE EXCEPTION 'session limit' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.original_panel_sessions_v1(token_hash,identity_id,auth_subject,expires_at) VALUES(h,a,sub,now()+make_interval(secs=>ttl));
  RETURN jsonb_build_object('ok',true);
 END IF;
 IF ttl IS NOT NULL THEN RAISE EXCEPTION 'invalid lifetime' USING ERRCODE='22023'; END IF;
 IF mode='revoke' THEN
  -- Possession of the high entropy session bearer authorizes revocation of that session only.
  DELETE FROM auditar_sst.original_panel_sessions_v1 WHERE token_hash=h;
  RETURN jsonb_build_object('ok',true);
 END IF;
 SELECT s.auth_subject INTO sub FROM auditar_sst.original_panel_sessions_v1 s
 JOIN auditar_sst.identities i ON i.id=s.identity_id AND i.active AND i.auth_subject=s.auth_subject
 JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND ((l.legacy_role='admin' AND l.all_companies) OR (l.legacy_role='cliente' AND EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id AND c.active WHERE m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin') AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived))))
 JOIN neon_auth."user" u ON u.id::text=i.auth_subject AND u."emailVerified" AND NOT coalesce(u.banned,false)
 WHERE s.token_hash=h AND s.expires_at>now();
 IF NOT FOUND THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'subject',sub);
END $_$;


ALTER FUNCTION auditar_sst.original_panel_session_v1(mode text, h text, ttl integer) OWNER TO neondb_owner;

--

-- Name: original_plan_draft_v1(uuid, uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_plan_draft_v1(c uuid, f uuid, mode text, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); d jsonb; k text:=p->>'kind'; rev bigint; x auditar_sst.original_plan_drafts_v1%ROWTYPE; vals jsonb; n int;
BEGIN
 IF mode IS NULL OR mode NOT IN ('read','write','delete') OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR k IS NULL OR k NOT IN ('progress','extension','submit','save','approved','rejected') OR (p-ARRAY['kind','fields','revision'])<>'{}' THEN RAISE EXCEPTION 'invalid draft' USING ERRCODE='22023'; END IF;
 IF mode<>'read' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE; END IF;
 d:=auditar_sst.original_live_plan_v1(c,f,'read',NULL);
 IF d->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 rev:=(d->>'revision')::bigint;
 IF mode='delete' THEN DELETE FROM auditar_sst.original_plan_drafts_v1 WHERE company_id=c AND finding_id=f AND identity_id=a AND kind=k;RETURN '{"ok":true}'::jsonb; END IF;
 IF NOT coalesce((d->>CASE k WHEN 'save' THEN 'canEdit' WHEN 'submit' THEN 'canSubmit' WHEN 'approved' THEN 'canReview' WHEN 'rejected' THEN 'canReview' ELSE 'canProgress' END)::boolean,false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 IF mode='write' THEN
  vals:=p->'fields';n:=CASE k WHEN 'save' THEN 4 ELSE 1 END;
  IF jsonb_typeof(vals) IS DISTINCT FROM 'array' OR jsonb_array_length(vals)<>n OR octet_length(vals::text)>20000 OR EXISTS(SELECT 1 FROM jsonb_array_elements(vals) v WHERE jsonb_typeof(v)<>'string' OR length(v#>>'{}')>4000) OR p->>'revision' IS DISTINCT FROM rev::text THEN RAISE EXCEPTION 'invalid or stale draft' USING ERRCODE='22023';END IF;
  INSERT INTO auditar_sst.original_plan_drafts_v1(company_id,finding_id,identity_id,kind,fields,revision) VALUES(c,f,a,k,vals,rev) ON CONFLICT(company_id,finding_id,identity_id,kind) DO UPDATE SET fields=excluded.fields,revision=excluded.revision,updated_at=clock_timestamp();
 END IF;
 SELECT * INTO x FROM auditar_sst.original_plan_drafts_v1 WHERE company_id=c AND finding_id=f AND identity_id=a AND kind=k;
 RETURN jsonb_build_object('ok',true,'draft',CASE WHEN x.revision=rev THEN jsonb_build_object('fields',x.fields,'updatedAt',x.updated_at) ELSE NULL END,'stale',coalesce(x.revision<>rev,false));
END $$;


ALTER FUNCTION auditar_sst.original_plan_draft_v1(c uuid, f uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: original_record_client_access_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_record_client_access_v1(c uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id();
BEGIN
 IF a IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l JOIN auditar_sst.identities i ON i.id=l.identity_id AND i.active JOIN auditar_sst.memberships m ON m.identity_id=i.id AND m.active AND m.role IN ('client','company_admin') JOIN auditar_sst.companies co ON co.id=m.company_id AND co.active WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role='cliente' AND co.id=c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 INSERT INTO auditar_sst.original_client_panel_access_v1 AS x(company_id,last_access_at,last_client_id)
 VALUES(c,clock_timestamp(),a) ON CONFLICT(company_id) DO UPDATE SET last_access_at=excluded.last_access_at,last_client_id=excluded.last_client_id WHERE x.last_access_at<excluded.last_access_at;
 RETURN jsonb_build_object('ok',true);
END $$;


ALTER FUNCTION auditar_sst.original_record_client_access_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: original_registration_lock_scope_v1(uuid, uuid[], boolean); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_registration_lock_scope_v1(p_actor uuid, p_companies uuid[], p_require_active boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE n integer;
BEGIN
 IF p_actor IS NULL OR p_require_active IS NULL OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN
  RAISE EXCEPTION 'invalid registration scope' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 -- Recheck authority after waiting, and hold the granting rows.
 PERFORM 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 WHERE i.id=p_actor AND i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies FOR SHARE OF i,l;
 IF NOT FOUND THEN RAISE EXCEPTION 'registration administrator unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id
 WHERE m.identity_id=p_actor AND m.company_id=ANY(p_companies) AND m.active AND m.role='auditar_admin' AND (c.active OR NOT p_require_active)
 ORDER BY m.company_id FOR SHARE OF m,c;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>cardinality(p_companies) THEN RAISE EXCEPTION 'company scope unavailable' USING ERRCODE='42501'; END IF;
END $$;


ALTER FUNCTION auditar_sst.original_registration_lock_scope_v1(p_actor uuid, p_companies uuid[], p_require_active boolean) OWNER TO neondb_owner;

--

-- Name: original_report_email_history_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_report_email_history_v1(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); result jsonb;
BEGIN
 IF a IS NULL OR c IS NULL OR NOT EXISTS(
 SELECT 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico'))
 OR NOT coalesce(auditar_sst.staff_access(a,c),false)
 OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND active)
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('requestId',r.request_id,'inspectionId',r.inspection_id,
 'to',r.recipient,'cc',r.cc,'fileName',r.filename,'status',r.status,
 'createdAt',r.created_at,'finishedAt',r.finished_at) ORDER BY r.created_at DESC,r.request_id DESC),'[]'::jsonb)
 INTO result FROM (SELECT request_id,inspection_id,recipient,cc,filename,status,created_at,finished_at
 FROM auditar_sst.original_report_email_log_v1 WHERE actor_id=a AND company_id=c
 ORDER BY created_at DESC,request_id DESC LIMIT 50) r;
 RETURN jsonb_build_object('ok',true,'companyId',c,'items',result);
END $$;


ALTER FUNCTION auditar_sst.original_report_email_history_v1(c uuid) OWNER TO neondb_owner;

--

-- Name: original_report_email_log_operate_v1(uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_report_email_log_operate_v1(c uuid, op text, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.original_report_email_log_operate_v1(c uuid, op text, p jsonb) OWNER TO neondb_owner;

--

-- Name: original_technician_detail_v1(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_detail_v1(p_id uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); r jsonb;
BEGIN
 SELECT jsonb_build_object('ok',true,'id',i.id,'name',i.display_name,'role','tecnico',
 'active',i.active AND l.legacy_active,'editable',true,
 'companyIds',coalesce((SELECT jsonb_agg(c.id ORDER BY c.id) FROM auditar_sst.companies c WHERE l.company_ids ? c.legacy_id),'[]'::jsonb))
 INTO r FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
 JOIN auditar_sst.original_technician_enrollment_v1 e ON e.identity_id=i.id
 WHERE i.id=p_id AND i.id<>a AND l.legacy_role='tecnico' AND NOT l.all_companies AND l.permissions='{}'::jsonb
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links ml WHERE ml.identity_id=i.id)
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=i.id AND m.role<>'technician')
 AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships t WHERE t.identity_id=i.id AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=t.company_id AND m.identity_id=a AND m.active AND m.role='auditar_admin'));
 RETURN coalesce(r,jsonb_build_object('ok',true,'id',p_id,'editable',false));
END $$;


ALTER FUNCTION auditar_sst.original_technician_detail_v1(p_id uuid) OWNER TO neondb_owner;

--

-- Name: original_technician_edit_v1(uuid, text, uuid[], boolean); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_edit_v1(p_id uuid, p_name text, p_companies uuid[], p_active boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); i auditar_sst.identities%ROWTYPE; l auditar_sst.legacy_user_access%ROWTYPE; legacy_ids jsonb; matched integer;
BEGIN
 IF p_id IS NULL OR p_id=a OR p_active IS NULL OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_name ~ '[[:cntrl:]]' OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'invalid registration' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO i FROM auditar_sst.identities WHERE id=p_id FOR UPDATE;
 SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=p_id FOR UPDATE;
 IF i.id IS NULL OR l.identity_id IS NULL OR l.legacy_role<>'tecnico' OR l.all_companies OR l.permissions<>'{}'::jsonb OR NOT EXISTS(SELECT 1 FROM auditar_sst.original_technician_enrollment_v1 WHERE identity_id=p_id) OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links WHERE identity_id=p_id) OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE identity_id=p_id AND role<>'technician') THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='42501'; END IF;
 -- Lock the full historical scope as well as the new selection. Removed
 -- memberships remain inactive, not deleted. Archived links may be revoked.
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,p_companies,p_active);
 PERFORM 1 FROM auditar_sst.memberships m
 WHERE m.identity_id=a AND m.active AND m.role='auditar_admin'
 AND EXISTS(SELECT 1 FROM auditar_sst.memberships t WHERE t.identity_id=p_id AND t.company_id=m.company_id)
 ORDER BY m.company_id FOR SHARE OF m;
 IF EXISTS(SELECT 1 FROM auditar_sst.memberships t WHERE t.identity_id=p_id AND NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=t.company_id AND m.identity_id=a AND m.active AND m.role='auditar_admin')) THEN
  RAISE EXCEPTION 'company scope unavailable' USING ERRCODE='42501';
 END IF;
 IF p_active AND NOT EXISTS(SELECT 1 FROM neon_auth."user" u WHERE u.id::text=i.auth_subject AND u."emailVerified" AND NOT coalesce(u.banned,false) AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0)) THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=ANY(p_companies) ORDER BY id FOR SHARE;
 SELECT count(*),coalesce(jsonb_agg(legacy_id ORDER BY legacy_id),'[]'::jsonb) INTO matched,legacy_ids FROM auditar_sst.companies WHERE id=ANY(p_companies) AND (active OR NOT p_active) AND legacy_id IS NOT NULL AND legacy_id<>'';
 IF matched<>cardinality(p_companies) THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 UPDATE auditar_sst.memberships SET active=false WHERE identity_id=p_id AND NOT(company_id=ANY(p_companies));
 INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) SELECT x,p_id,'technician',p_active FROM unnest(p_companies) x ON CONFLICT(company_id,identity_id) DO UPDATE SET active=EXCLUDED.active;
 UPDATE auditar_sst.legacy_user_access SET company_ids=legacy_ids,legacy_active=p_active WHERE identity_id=p_id;
 UPDATE auditar_sst.identities SET display_name=p_name,active=p_active WHERE id=p_id;
 RETURN jsonb_build_object('ok',true,'id',p_id,'name',p_name,'role','tecnico','active',p_active,'companyIds',to_jsonb(ARRAY(SELECT x FROM unnest(p_companies) x ORDER BY x)));
END $$;


ALTER FUNCTION auditar_sst.original_technician_edit_v1(p_id uuid, p_name text, p_companies uuid[], p_active boolean) OWNER TO neondb_owner;

--

-- Name: original_technician_invite_finish_v1(uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_invite_finish_v1(p_id uuid, p_action text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); r auditar_sst.original_technician_invites_v1%ROWTYPE; prepared jsonb;
BEGIN
 IF p_id IS NULL OR p_action IS NULL OR p_action NOT IN ('complete','cancel') THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT * INTO r FROM auditar_sst.original_technician_invites_v1 WHERE id=p_id AND requested_by=a FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM unnest(r.company_ids) x WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=x AND m.identity_id=a AND m.active AND m.role='auditar_admin')) THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='42501'; END IF;
 -- Hold the original administrative scope even when cancelling an expired
 -- invitation for an archived company. Completion of a new invitation still
 -- requires active companies in original_technician_prepare_v1.
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,r.company_ids,false);
 IF p_action='cancel' THEN
  IF r.status='completed' THEN RAISE EXCEPTION 'already completed' USING ERRCODE='23505'; END IF;
  UPDATE auditar_sst.original_technician_invites_v1 SET status='cancelled' WHERE id=p_id RETURNING * INTO r;
 ELSE
  IF r.status='cancelled' OR (r.status='pending' AND r.expires_at<=now()) THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
  IF r.status='pending' THEN
   -- Requires an existing, verified, non-banned provider account and credential.
   -- The existing enrollment function creates an inactive technical identity.
   prepared:=auditar_sst.original_technician_prepare_email_v1(r.email,r.display_name,r.company_ids);
   IF prepared->>'created'<>'true' THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23505'; END IF;
   UPDATE auditar_sst.original_technician_invites_v1 SET status='completed',identity_id=(prepared->>'id')::uuid WHERE id=p_id RETURNING * INTO r;
  END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id,'status',r.status,'identityId',r.identity_id);
END $$;


ALTER FUNCTION auditar_sst.original_technician_invite_finish_v1(p_id uuid, p_action text) OWNER TO neondb_owner;

--

-- Name: original_technician_invite_v1(text, text, uuid[]); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_invite_v1(p_email text, p_name text, p_companies uuid[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.require_global_admin(); r auditar_sst.original_technician_invites_v1%ROWTYPE; ids uuid[];
BEGIN
 IF p_email IS NULL OR p_email<>lower(btrim(p_email)) OR length(p_email)>254 OR p_email !~ '^[^[:space:]@[:cntrl:]]+@[^[:space:]@[:cntrl:]]+\.[^[:space:]@[:cntrl:]]+$' OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_name ~ '[[:cntrl:]]' OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL OR (SELECT count(DISTINCT x) FROM unnest(p_companies) x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'invalid invitation' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 SELECT ARRAY(SELECT x FROM unnest(p_companies) x ORDER BY x) INTO ids;
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,ids,true);
 IF EXISTS(SELECT 1 FROM unnest(ids) x WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m JOIN auditar_sst.companies c ON c.id=m.company_id WHERE m.company_id=x AND m.identity_id=a AND m.active AND m.role='auditar_admin' AND c.active AND c.legacy_id IS NOT NULL)) THEN RAISE EXCEPTION 'company scope unavailable' USING ERRCODE='42501'; END IF;
 -- Never invite a provider identity already registered with any SST role.
 IF EXISTS(SELECT 1 FROM neon_auth."user" u JOIN auditar_sst.identities i ON i.auth_subject=u.id::text WHERE lower(u.email)=p_email) THEN RAISE EXCEPTION 'registration unavailable' USING ERRCODE='23505'; END IF;
 SELECT * INTO r FROM auditar_sst.original_technician_invites_v1 WHERE email=p_email AND status='pending' FOR UPDATE;
 IF FOUND THEN
  IF r.requested_by<>a OR r.expires_at<=now() OR r.display_name<>p_name OR r.company_ids<>ids THEN RAISE EXCEPTION 'invitation unavailable' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO auditar_sst.original_technician_invites_v1(email,display_name,company_ids,requested_by) VALUES(p_email,p_name,ids,a) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',r.id,'status','pending','email',r.email,'name',r.display_name,'companyIds',to_jsonb(r.company_ids),'expiresAt',r.expires_at,'emailSent',false);
END $_$;


ALTER FUNCTION auditar_sst.original_technician_invite_v1(p_email text, p_name text, p_companies uuid[]) OWNER TO neondb_owner;

--

-- Name: original_technician_invites_v1(integer, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_invites_v1(p_limit integer, p_offset integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin();
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 100000 THEN RAISE EXCEPTION 'invalid page' USING ERRCODE='22023'; END IF;
 RETURN jsonb_build_object('ok',true,'limit',p_limit,'offset',p_offset,'items',coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM (
 SELECT id,email,display_name AS name,company_ids AS "companyIds",CASE WHEN status='pending' AND expires_at<=now() THEN 'expired' ELSE status END AS status,expires_at AS "expiresAt",identity_id AS "identityId"
 FROM auditar_sst.original_technician_invites_v1 r WHERE requested_by=a AND NOT EXISTS(SELECT 1 FROM unnest(r.company_ids) x WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.company_id=x AND m.identity_id=a AND m.active AND m.role='auditar_admin'))
 ORDER BY created_at DESC,id LIMIT p_limit OFFSET p_offset)x),'[]'::jsonb));
END $$;


ALTER FUNCTION auditar_sst.original_technician_invites_v1(p_limit integer, p_offset integer) OWNER TO neondb_owner;

--

-- Name: original_technician_prepare_email_v1(text, text, uuid[]); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_prepare_email_v1(p_email text, p_name text, p_companies uuid[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.require_global_admin(); s uuid; n integer;
BEGIN
 IF p_email IS NULL OR p_email<>lower(btrim(p_email)) OR length(p_email)>254 OR p_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN
  RAISE EXCEPTION 'invalid email' USING ERRCODE='22023';
 END IF;
 SELECT count(*) INTO n FROM neon_auth."user" u WHERE lower(u.email)=p_email;
 IF n<>1 THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 SELECT u.id INTO s FROM neon_auth."user" u WHERE lower(u.email)=p_email AND u."emailVerified" AND NOT coalesce(u.banned,false);
 IF s IS NULL THEN RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514'; END IF;
 RETURN auditar_sst.original_technician_prepare_v1(s,'neon-'||replace(s::text,'-',''),p_name,p_companies);
END $_$;


ALTER FUNCTION auditar_sst.original_technician_prepare_email_v1(p_email text, p_name text, p_companies uuid[]) OWNER TO neondb_owner;

--

-- Name: original_technician_prepare_v1(uuid, text, text, uuid[]); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_companies uuid[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); r jsonb; target uuid;
BEGIN
 IF p_name IS NULL OR p_name ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid registration' USING ERRCODE='22023'; END IF;
 PERFORM auditar_sst.original_registration_lock_scope_v1(a,p_companies,true);
 r:=auditar_sst.original_user_prepare_v1(p_subject,p_legacy_id,p_name,'tecnico',p_companies);
 target:=(r->>'id')::uuid;
 IF r->>'created'='true' THEN
  INSERT INTO auditar_sst.original_technician_enrollment_v1(identity_id,enrolled_by) VALUES(target,a);
 ELSIF NOT EXISTS(SELECT 1 FROM auditar_sst.original_technician_enrollment_v1 WHERE identity_id=target) THEN
  RAISE EXCEPTION 'prior registration not enrolled' USING ERRCODE='42501';
 END IF;
 RETURN r;
END $$;


ALTER FUNCTION auditar_sst.original_technician_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_companies uuid[]) OWNER TO neondb_owner;

--

-- Name: original_technician_routine_v1(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_technician_routine_v1() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); result jsonb; lo timestamptz:=date_trunc('day',now() AT TIME ZONE 'America/Fortaleza') AT TIME ZONE 'America/Fortaleza';
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'tecnico' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 WITH allowed AS (SELECT c.id,c.name FROM auditar_sst.companies c WHERE c.active AND auditar_sst.staff_access(a,c.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived)),
 items AS (
 SELECT 'visit' kind,v.id::text id,c.id "companyId",c.name "companyName",v.title,v.starts_at at,v.status FROM allowed c JOIN auditar_sst.original_visit_agenda_v1 v ON v.company_id=c.id WHERE v.technician_id=a AND v.status='scheduled' AND v.ends_at>lo AND v.starts_at<lo+interval '7 days'
 UNION ALL SELECT 'task',t.id::text,c.id,c.name,t.title,t.due_at,t.status FROM allowed c JOIN auditar_sst.operational_tasks t ON t.company_id=c.id WHERE t.technician_id=a AND t.status IN ('planned','in_progress','blocked')
 UNION ALL SELECT 'report',i.id::text,c.id,c.name,i.title,i.updated_at,i.status FROM allowed c JOIN auditar_sst.inspections i ON i.company_id=c.id WHERE i.author_id=a AND i.status IN ('draft','reviewed')
 UNION ALL SELECT 'validation',f.id::text,c.id,c.name,f.title,k.created_at,k.status FROM allowed c JOIN auditar_sst.corrections k ON k.company_id=c.id AND k.status='pending' JOIN auditar_sst.findings f ON f.company_id=c.id AND f.id=k.finding_id AND f.status<>'archived' JOIN auditar_sst.inspections i ON i.company_id=c.id AND i.id=f.inspection_id AND i.status='published'
 ), counts AS (SELECT kind,count(*) n FROM items GROUP BY kind), ranked AS (SELECT *,row_number() OVER(PARTITION BY kind ORDER BY at,id) rn FROM items)
 SELECT jsonb_build_object('ok',true,'generatedAt',now(),'companies',(SELECT count(*) FROM allowed),'counts',coalesce((SELECT jsonb_object_agg(kind,n) FROM counts),'{}'::jsonb),'todayVisits',(SELECT count(*) FROM items WHERE kind='visit' AND at>=lo AND at<lo+interval '1 day'),'publishedThisMonth',(SELECT count(*) FROM allowed c JOIN auditar_sst.inspections i ON i.company_id=c.id WHERE i.author_id=a AND i.status='published' AND i.inspected_at>=date_trunc('month',lo AT TIME ZONE 'America/Fortaleza') AT TIME ZONE 'America/Fortaleza' AND i.inspected_at<=now()),'lastSync',(SELECT max(d.updated_at) FROM allowed c JOIN auditar_sst.device_records d ON d.company_id=c.id WHERE d.updated_by=a),'items',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q.at,q.id) FROM (SELECT kind,id,"companyId","companyName",title,at,status FROM ranked WHERE rn<=100)q),'[]'::jsonb),'limited',EXISTS(SELECT 1 FROM ranked WHERE rn>100)) INTO result;
 RETURN result;
END $$;


ALTER FUNCTION auditar_sst.original_technician_routine_v1() OWNER TO neondb_owner;

--

-- Name: original_user_prepare_v1(uuid, text, text, text, uuid[]); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_user_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_role text, p_companies uuid[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.require_global_admin(); i auditar_sst.identities%ROWTYPE; l auditar_sst.legacy_user_access%ROWTYPE; legacy_ids jsonb; expected_role text; created boolean:=false; matched integer;
BEGIN
 IF p_subject IS NULL OR p_legacy_id IS NULL OR p_legacy_id !~ '^[A-Za-z0-9_-]{1,80}$' OR p_name IS NULL OR p_name<>btrim(p_name) OR length(p_name) NOT BETWEEN 3 AND 200 OR p_role IS NULL OR p_role NOT IN ('tecnico','cliente') OR p_companies IS NULL OR cardinality(p_companies) NOT BETWEEN 1 AND 100 OR array_ndims(p_companies)<>1 OR array_position(p_companies,NULL::uuid) IS NOT NULL THEN
  RAISE EXCEPTION 'invalid registration' USING ERRCODE='22023';
 END IF;
 IF (SELECT count(DISTINCT x) FROM unnest(p_companies) AS x)<>cardinality(p_companies) THEN RAISE EXCEPTION 'duplicate company' USING ERRCODE='22023'; END IF;
 -- A verified provider account is required; this function never creates or edits it.
 IF NOT EXISTS(SELECT 1 FROM neon_auth."user" u WHERE u.id=p_subject AND u."emailVerified" AND NOT coalesce(u.banned,false) AND EXISTS(SELECT 1 FROM neon_auth.account ac WHERE ac."userId"=u.id AND ac."providerId"='credential' AND ac.password IS NOT NULL AND length(ac.password)>0)) THEN
  RAISE EXCEPTION 'provider not ready' USING ERRCODE='23514';
 END IF;
 PERFORM pg_advisory_xact_lock(471902603);
 PERFORM 1 FROM auditar_sst.companies c WHERE c.id=ANY(p_companies) ORDER BY c.id FOR SHARE;
 SELECT count(*),coalesce(jsonb_agg(c.legacy_id ORDER BY c.legacy_id),'[]'::jsonb) INTO matched,legacy_ids
 FROM auditar_sst.companies c WHERE c.id=ANY(p_companies) AND c.active AND c.legacy_id IS NOT NULL AND c.legacy_id<>''
 AND (SELECT count(*) FROM auditar_sst.companies c2 WHERE c2.legacy_id=c.legacy_id)=1;
 IF matched<>cardinality(p_companies) THEN RAISE EXCEPTION 'company unavailable' USING ERRCODE='42501'; END IF;
 expected_role:=CASE p_role WHEN 'tecnico' THEN 'technician' ELSE 'client' END;
 SELECT * INTO i FROM auditar_sst.identities WHERE auth_subject=p_subject::text FOR UPDATE;
 IF FOUND THEN
  SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=i.id FOR UPDATE;
  IF i.id=a OR i.active OR i.display_name IS DISTINCT FROM p_name OR l.identity_id IS NULL OR l.legacy_user_id IS DISTINCT FROM p_legacy_id OR l.legacy_role IS DISTINCT FROM p_role OR l.all_companies IS DISTINCT FROM false OR l.legacy_active IS DISTINCT FROM true OR l.company_ids IS DISTINCT FROM legacy_ids OR l.permissions IS DISTINCT FROM '{}'::jsonb
   OR EXISTS(SELECT 1 FROM auditar_sst.cipa_member_links ml WHERE ml.identity_id=i.id)
   OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=i.id AND (NOT m.active OR m.role<>expected_role OR NOT(m.company_id=ANY(p_companies))))
   OR (SELECT count(*) FROM auditar_sst.memberships m WHERE m.identity_id=i.id AND m.active AND m.role=expected_role AND m.company_id=ANY(p_companies))<>cardinality(p_companies)
  THEN RAISE EXCEPTION 'registration conflict' USING ERRCODE='23505'; END IF;
 ELSE
  IF EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE legacy_user_id=p_legacy_id) THEN RAISE EXCEPTION 'registration conflict' USING ERRCODE='23505'; END IF;
  INSERT INTO auditar_sst.identities(auth_subject,display_name,active) VALUES(p_subject::text,p_name,false) RETURNING * INTO i;
  INSERT INTO auditar_sst.legacy_user_access(identity_id,legacy_user_id,legacy_role,legacy_active,all_companies,company_ids,permissions)
  VALUES(i.id,p_legacy_id,p_role,true,false,legacy_ids,'{}'::jsonb);
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active)
  SELECT x,i.id,expected_role,true FROM unnest(p_companies) AS x;
  created:=true;
 END IF;
 RETURN jsonb_build_object('ok',true,'id',i.id,'legacyId',p_legacy_id,'role',p_role,'companyIds',to_jsonb(ARRAY(SELECT x FROM unnest(p_companies) AS x ORDER BY x)),'active',false,'created',created,'activationRequired',true);
END $_$;


ALTER FUNCTION auditar_sst.original_user_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_role text, p_companies uuid[]) OWNER TO neondb_owner;

--

-- Name: original_validity_register_v1(uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_validity_register_v1(c uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.panel_session_v1()->>'role'; d auditar_sst.original_validity_register_v1%ROWTYPE; k uuid; rev bigint; t text; subj text; ref text; issued date; expires date; typ text; archived boolean; why text; today date:=(now() AT TIME ZONE 'America/Fortaleza')::date;
BEGIN
 IF a IS NULL OR r IS NULL OR r NOT IN ('admin','tecnico') OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF mode IS NULL OR mode NOT IN ('read','save') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
 IF r<>'admin' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>8000 OR (p-ARRAY['recordId','revision','kind','title','subject','reference','issuedOn','expiresOn','archived','reason','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR jsonb_typeof(p->'archived') IS DISTINCT FROM 'boolean' OR coalesce(p->>'recordId','') !~ '^[0-9a-f-]{36}$' OR coalesce(p->>'revision','') !~ '^[0-9]{1,15}$' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 k:=(p->>'recordId')::uuid;rev:=(p->>'revision')::bigint;typ:=p->>'kind';t:=btrim(coalesce(p->>'title',''));subj:=btrim(coalesce(p->>'subject',''));ref:=btrim(coalesce(p->>'reference',''));why:=btrim(coalesce(p->>'reason',''));archived:=(p->>'archived')::boolean;
 IF typ IS NULL OR typ NOT IN ('document','training') OR length(t) NOT BETWEEN 1 AND 160 OR length(subj)>160 OR length(ref)>240 OR length(why) NOT BETWEEN 1 AND 500 OR coalesce(p->>'issuedOn','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' OR (nullif(p->>'expiresOn','') IS NOT NULL AND p->>'expiresOn' !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$') OR (typ='training' AND length(subj)=0) THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
 issued:=(p->>'issuedOn')::date;expires:=nullif(p->>'expiresOn','')::date;IF issued>today OR expires<issued THEN RAISE EXCEPTION 'invalid dates' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 SELECT * INTO d FROM auditar_sst.original_validity_register_v1 WHERE company_id=c AND id=k;
 IF coalesce(d.revision,0)<>rev OR (d.id IS NOT NULL AND d.kind<>typ) THEN RAISE EXCEPTION 'revision conflict' USING ERRCODE='23505'; END IF;
 INSERT INTO auditar_sst.original_validity_register_v1 AS x(company_id,id,kind,title,subject_label,reference_label,issued_on,expires_on,archived,updated_by) VALUES(c,k,typ,t,subj,ref,issued,expires,archived,a)
 ON CONFLICT(company_id,id) DO UPDATE SET title=excluded.title,subject_label=excluded.subject_label,reference_label=excluded.reference_label,issued_on=excluded.issued_on,expires_on=excluded.expires_on,archived=excluded.archived,updated_by=a,updated_at=clock_timestamp(),revision=x.revision+1;
 INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING;
 INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'validity_register_save','validity_register',k,jsonb_build_object('reason',why,'revision',rev+1));
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),'today',today,'canEdit',r='admin','syncAvailable',EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND NOT deleted AND table_name IN ('training_controls','pgr_documents')),'total',(SELECT count(*) FROM auditar_sst.original_validity_register_v1 x WHERE x.company_id=c),'items',(SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.archived,q.expires_on NULLS LAST,q.title),'[]') FROM (SELECT x.id,x.kind,x.title,x.subject_label,x.reference_label,x.issued_on,x.expires_on,x.archived,x.revision,CASE WHEN x.archived THEN 'archived' WHEN x.expires_on IS NULL THEN 'no_date' WHEN x.expires_on<today THEN 'overdue' WHEN x.expires_on<=today+30 THEN 'soon' ELSE 'current' END status FROM auditar_sst.original_validity_register_v1 x WHERE x.company_id=c ORDER BY x.archived,x.expires_on NULLS LAST,x.title LIMIT 500)q));
END $_$;


ALTER FUNCTION auditar_sst.original_validity_register_v1(c uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: original_visible_catalog_v1(uuid, boolean); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_visible_catalog_v1(c uuid, full_data boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE payload jsonb; visible jsonb; a uuid:=auditar_sst.actor_id(); staff boolean;
BEGIN
 payload:=auditar_sst.legacy_portal_catalog(c,full_data);
 staff:=EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND l.legacy_role IN ('admin','tecnico'));
 IF c IS NOT NULL THEN
  IF EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 WHERE company_id=c AND archived) THEN RAISE EXCEPTION 'panel archived' USING ERRCODE='42501'; END IF;
  IF staff AND auditar_sst.staff_access(a,c) THEN
   payload:=jsonb_set(payload,'{company}',(payload->'company')||jsonb_build_object('lastClientAccessAt',(SELECT x.last_access_at FROM auditar_sst.original_client_panel_access_v1 x WHERE x.company_id=c)));
  END IF;
  RETURN payload;
 END IF;
 SELECT coalesce(jsonb_agg(CASE WHEN staff AND auditar_sst.staff_access(a,(x->>'id')::uuid) THEN x||jsonb_build_object('lastClientAccessAt',(SELECT z.last_access_at FROM auditar_sst.original_client_panel_access_v1 z WHERE z.company_id=(x->>'id')::uuid)) ELSE x END ORDER BY ord),'[]'::jsonb) INTO visible
 FROM jsonb_array_elements(payload->'companies') WITH ORDINALITY AS p(x,ord)
 WHERE NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 s WHERE s.archived AND s.company_id=(x->>'id')::uuid);
 RETURN jsonb_set(payload,'{companies}',visible);
END $$;


ALTER FUNCTION auditar_sst.original_visible_catalog_v1(c uuid, full_data boolean) OWNER TO neondb_owner;

--

-- Name: original_visit_agenda_v1(uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_visit_agenda_v1(c uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); d auditar_sst.original_visit_agenda_v1%ROWTYPE; k uuid; ct uuid; tech uuid; lo timestamptz; hi timestamptz; st text; ttl text; nt text; why text; rev bigint; prior jsonb;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF mode IS NULL OR mode NOT IN ('read','save') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 OR (p-ARRAY['agendaId','revision','contractId','technicianId','title','startsAt','endsAt','status','notes','reason','confirmed'])<>'{}'::jsonb OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR coalesce(p->>'agendaId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR coalesce(p->>'revision','') !~ '^[0-9]{1,15}$' THEN RAISE EXCEPTION 'invalid agenda' USING ERRCODE='22023'; END IF;
  k:=(p->>'agendaId')::uuid;rev:=(p->>'revision')::bigint;ttl:=btrim(coalesce(p->>'title',''));nt:=btrim(coalesce(p->>'notes',''));why:=btrim(coalesce(p->>'reason',''));st:=p->>'status';
  IF length(ttl) NOT BETWEEN 1 AND 160 OR length(nt)>1000 OR length(why) NOT BETWEEN 1 AND 1000 OR st IS NULL OR st NOT IN ('scheduled','cancelled','held') OR coalesce(p->>'startsAt','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?(-03:00|Z)$' OR coalesce(p->>'endsAt','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2})?(-03:00|Z)$' THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  lo:=(p->>'startsAt')::timestamptz;hi:=(p->>'endsAt')::timestamptz;
  IF hi<=lo OR hi-lo>interval '24 hours' THEN RAISE EXCEPTION 'invalid interval' USING ERRCODE='23514'; END IF;
  IF nullif(p->>'contractId','') IS NOT NULL THEN ct:=(p->>'contractId')::uuid; END IF;
  IF nullif(p->>'technicianId','') IS NOT NULL THEN tech:=(p->>'technicianId')::uuid; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
  SELECT * INTO d FROM auditar_sst.original_visit_agenda_v1 WHERE company_id=c AND id=k;
  IF coalesce(d.revision,0)<>rev THEN RAISE EXCEPTION 'revision conflict' USING ERRCODE='23505'; END IF;
  IF d.id IS NULL AND st<>'scheduled' THEN RAISE EXCEPTION 'new event must be scheduled' USING ERRCODE='23514'; END IF;
  IF st='held' AND hi>now() THEN RAISE EXCEPTION 'future activity' USING ERRCODE='23514'; END IF;
  IF ct IS NOT NULL AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c AND x.id=ct AND (lo AT TIME ZONE 'America/Fortaleza')::date>=x.starts AND (hi AT TIME ZONE 'America/Fortaleza')::date<=x.ends) THEN RAISE EXCEPTION 'invalid contract period' USING ERRCODE='23514'; END IF;
  IF tech IS NOT NULL THEN
   IF NOT auditar_sst.staff_access(tech,c) OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=tech AND l.legacy_active AND l.legacy_role='tecnico') THEN RAISE EXCEPTION 'invalid technician' USING ERRCODE='23514'; END IF;
   PERFORM 1 FROM auditar_sst.identities WHERE id=tech FOR UPDATE;
   IF st='scheduled' AND EXISTS(SELECT 1 FROM auditar_sst.original_visit_agenda_v1 x WHERE x.technician_id=tech AND x.status='scheduled' AND (x.company_id,x.id)<>(c,k) AND tstzrange(x.starts_at,x.ends_at,'[)')&&tstzrange(lo,hi,'[)')) THEN RAISE EXCEPTION 'technician schedule conflict' USING ERRCODE='23505'; END IF;
  END IF;
  prior:=to_jsonb(d);
  INSERT INTO auditar_sst.original_visit_agenda_v1(company_id,id,contract_id,technician_id,title,starts_at,ends_at,status,notes,created_by) VALUES(c,k,ct,tech,ttl,lo,hi,st,nt,a)
  ON CONFLICT(company_id,id) DO UPDATE SET contract_id=excluded.contract_id,technician_id=excluded.technician_id,title=excluded.title,starts_at=excluded.starts_at,ends_at=excluded.ends_at,status=excluded.status,notes=excluded.notes,revision=auditar_sst.original_visit_agenda_v1.revision+1,updated_at=clock_timestamp();
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'visit_agenda_save','visit_agenda',k,jsonb_build_object('reason',why,'before',prior,'after',(SELECT to_jsonb(x) FROM auditar_sst.original_visit_agenda_v1 x WHERE x.company_id=c AND x.id=k)));
 END IF;
 RETURN jsonb_build_object('ok',true,'companyId',c,'generatedAt',now(),
 'events',(SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.starts_at),'[]') FROM (SELECT x.*,i.display_name technician_name FROM auditar_sst.original_visit_agenda_v1 x LEFT JOIN auditar_sst.identities i ON i.id=x.technician_id WHERE x.company_id=c ORDER BY x.starts_at DESC LIMIT 300)q),
 'contracts',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'label',x.label,'starts',x.starts,'ends',x.ends) ORDER BY x.starts DESC),'[]') FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c),
 'technicians',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'name',i.display_name) ORDER BY i.display_name),'[]') FROM auditar_sst.identities i WHERE auditar_sst.staff_access(i.id,c) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=i.id AND l.legacy_active AND l.legacy_role='tecnico')));
END $_$;


ALTER FUNCTION auditar_sst.original_visit_agenda_v1(c uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: original_visit_contract_v1(uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.original_visit_contract_v1(c uuid, mode text, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); d auditar_sst.original_visit_contracts_v1%ROWTYPE; k uuid; i uuid; lo date; hi date; n int; result jsonb; prior jsonb; why text; rev bigint;
BEGIN
 IF a IS NULL OR coalesce(auditar_sst.panel_session_v1()->>'role','')<>'admin' OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501';END IF;
 PERFORM auditar_sst.original_visible_catalog_v1(c,false);
 IF mode IS NULL OR mode NOT IN ('read','save','link','unlink') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023';END IF;
 IF mode<>'read' THEN
  IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 OR p->'confirmed' IS DISTINCT FROM 'true'::jsonb OR coalesce(p->>'contractId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' OR coalesce(p->>'revision','') !~ '^[0-9]{1,15}$' OR length(btrim(coalesce(p->>'reason',''))) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'invalid mutation' USING ERRCODE='22023'; END IF;
  k:=(p->>'contractId')::uuid;rev:=(p->>'revision')::bigint;why:=btrim(p->>'reason');
  PERFORM 1 FROM auditar_sst.companies WHERE id=c AND active FOR UPDATE;
  SELECT * INTO d FROM auditar_sst.original_visit_contracts_v1 WHERE company_id=c AND id=k;
  IF coalesce(d.revision,0)<>rev THEN RAISE EXCEPTION 'revision conflict' USING ERRCODE='23505';END IF;
  IF mode='save' THEN
   IF (p-ARRAY['contractId','revision','label','starts','ends','target','reason','confirmed'])<>'{}' OR length(btrim(coalesce(p->>'label',''))) NOT BETWEEN 1 AND 160 OR coalesce(p->>'starts','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' OR coalesce(p->>'ends','') !~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$' OR coalesce(p->>'target','') !~ '^[0-9]{1,4}$' THEN RAISE EXCEPTION 'invalid contract' USING ERRCODE='22023';END IF;
   lo:=(p->>'starts')::date;hi:=(p->>'ends')::date;n:=(p->>'target')::int;
   IF hi<lo OR n NOT BETWEEN 1 AND 1000 OR EXISTS(SELECT 1 FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c AND x.id<>k AND daterange(x.starts,x.ends,'[]')&&daterange(lo,hi,'[]')) OR EXISTS(SELECT 1 FROM auditar_sst.original_contract_visits_v1 l JOIN auditar_sst.inspections v ON v.company_id=l.company_id AND v.id=l.inspection_id WHERE l.company_id=c AND l.contract_id=k AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date NOT BETWEEN lo AND hi) THEN RAISE EXCEPTION 'overlap or invalid period' USING ERRCODE='23514';END IF;
   prior:=to_jsonb(d);
   INSERT INTO auditar_sst.original_visit_contracts_v1(company_id,id,label,starts,ends,target) VALUES(c,k,btrim(p->>'label'),lo,hi,n) ON CONFLICT(company_id,id) DO UPDATE SET label=excluded.label,starts=excluded.starts,ends=excluded.ends,target=excluded.target,revision=auditar_sst.original_visit_contracts_v1.revision+1,updated_at=clock_timestamp();
  ELSE
   IF d.id IS NULL OR (p-ARRAY['contractId','revision','inspectionId','reason','confirmed'])<>'{}' OR coalesce(p->>'inspectionId','') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid visit' USING ERRCODE='22023'; END IF;
   i:=(p->>'inspectionId')::uuid;
   IF mode='link' THEN
    IF NOT EXISTS(SELECT 1 FROM auditar_sst.inspections v WHERE v.company_id=c AND v.id=i AND v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN d.starts AND d.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published')) THEN RAISE EXCEPTION 'ineligible inspection' USING ERRCODE='23514';END IF;
    INSERT INTO auditar_sst.original_contract_visits_v1(company_id,contract_id,inspection_id,confirmed_by) VALUES(c,k,i,a);
   ELSE
    DELETE FROM auditar_sst.original_contract_visits_v1 WHERE company_id=c AND contract_id=k AND inspection_id=i;
    IF NOT FOUND THEN RAISE EXCEPTION 'not linked' USING ERRCODE='P0002';END IF;
   END IF;
   UPDATE auditar_sst.original_visit_contracts_v1 SET revision=revision+1,updated_at=clock_timestamp() WHERE company_id=c AND id=k;
  END IF;
  INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(c,a,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING;
  INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(c,a,'visit_contract_'||mode,'visit_contract',k,jsonb_build_object('reason',why,'before',prior,'inspectionId',i,'after',(SELECT to_jsonb(x) FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c AND x.id=k)));
 END IF;
 WITH contracts AS (
 SELECT x.*, (SELECT count(*) FROM auditar_sst.original_contract_visits_v1 l JOIN auditar_sst.inspections v ON v.company_id=l.company_id AND v.id=l.inspection_id WHERE l.company_id=c AND l.contract_id=x.id AND v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN x.starts AND x.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published')) completed,
 (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.at DESC),'[]') FROM (SELECT v.id,v.title,v.site,v.inspected_at at,l.confirmed_at,v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN x.starts AND x.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published') eligible FROM auditar_sst.original_contract_visits_v1 l JOIN auditar_sst.inspections v ON v.company_id=l.company_id AND v.id=l.inspection_id WHERE l.company_id=c AND l.contract_id=x.id ORDER BY v.inspected_at DESC LIMIT 200)q) visits,
 (SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.at DESC),'[]') FROM (SELECT v.id,v.title,v.site,v.inspected_at at FROM auditar_sst.inspections v WHERE v.company_id=c AND v.status='published' AND (v.inspected_at AT TIME ZONE 'America/Fortaleza')::date BETWEEN x.starts AND x.ends AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_contract_visits_v1 l WHERE l.company_id=c AND l.inspection_id=v.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.external_reports_v1 e WHERE e.company_id=c AND e.inspection_id=v.id AND e.status='published') ORDER BY v.inspected_at DESC LIMIT 200)q) candidates
 FROM auditar_sst.original_visit_contracts_v1 x WHERE x.company_id=c ORDER BY x.starts DESC LIMIT 30
 )
 SELECT jsonb_build_object('ok',true,'companyId',c,'contracts',coalesce(jsonb_agg(to_jsonb(contracts) ORDER BY starts DESC),'[]'),'generatedAt',now()) INTO result FROM contracts;
 RETURN result;
END $_$;


ALTER FUNCTION auditar_sst.original_visit_contract_v1(c uuid, mode text, p jsonb) OWNER TO neondb_owner;

--

-- Name: panel_session_v1(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_session_v1() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
 SELECT coalesce((
  SELECT jsonb_build_object('ok',true,'role',l.legacy_role,'globalAdmin',l.legacy_role='admin' AND l.all_companies)
  FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
  WHERE i.id=auditar_sst.actor_id() AND i.active AND l.legacy_active
   AND l.legacy_role IN ('admin','tecnico','cliente')
 ),'{"ok":false}'::jsonb)
$$;


ALTER FUNCTION auditar_sst.panel_session_v1() OWNER TO neondb_owner;

--

-- Name: panel_update_email_admin_v1(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_update_email_admin_v1(c uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.panel_session_v1()->>'role'; enabled_now boolean; result jsonb;
BEGIN
 IF a IS NULL OR r IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF c IS NOT NULL THEN PERFORM auditar_sst.original_visible_catalog_v1(c,false); IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF; END IF;
 IF p IS NOT NULL THEN
 IF c IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR (p-'enabled')<>'{}'::jsonb OR jsonb_typeof(p->'enabled') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'invalid setting' USING ERRCODE='22023'; END IF;
 enabled_now:=(p->>'enabled')::boolean;
 INSERT INTO auditar_sst.panel_update_email_settings_v1(company_id,enabled,updated_by) VALUES(c,enabled_now,a) ON CONFLICT(company_id) DO UPDATE SET enabled=excluded.enabled,updated_by=a,updated_at=now();
 IF NOT enabled_now THEN UPDATE auditar_sst.panel_update_email_queue_v1 SET status='cancelled',updated_at=now() WHERE company_id=c AND status IN ('waiting_provider','failed'); END IF;
 INSERT INTO auditar_sst.panel_update_email_setting_events_v1(company_id,actor_id,enabled) VALUES(c,a,enabled_now);
 END IF;
 WITH allowed AS (SELECT co.id,co.name,coalesce(s.enabled,false) enabled FROM auditar_sst.companies co LEFT JOIN auditar_sst.panel_update_email_settings_v1 s ON s.company_id=co.id WHERE co.active AND (c IS NULL OR co.id=c) AND auditar_sst.staff_access(a,co.id) AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=co.id AND z.archived)),
 scoped AS (SELECT q.id,q.company_id AS "companyId",co.name AS "companyName",q.kinds,q.event_count AS "eventCount",q.status,q.created_at AS "createdAt",q.available_at AS "availableAt",q.sent_at AS "sentAt" FROM allowed co JOIN auditar_sst.panel_update_email_queue_v1 q ON q.company_id=co.id),
 counts AS (SELECT status,count(*) n FROM scoped GROUP BY status)
 SELECT jsonb_build_object('ok',true,'deliveryConfigured',coalesce((SELECT h.smtp_verified_at>now()-interval '24 hours' AND h.last_result IN ('smtp_verified','processed','ready') FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),false),'deliveryLastCheckedAt',(SELECT h.checked_at FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),'deliveryLastVerifiedAt',(SELECT h.smtp_verified_at FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),'deliveryLastResult',coalesce((SELECT h.last_result FROM auditar_sst.panel_update_email_worker_health_v1 h WHERE singleton),'not_checked'),'companyId',c,'companies',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.name),'[]'::jsonb) FROM allowed x),'counts',coalesce((SELECT jsonb_object_agg(status,n) FROM counts),'{}'::jsonb),'items',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."createdAt" DESC),'[]'::jsonb) FROM (SELECT * FROM scoped ORDER BY "createdAt" DESC,id LIMIT 100)x)) INTO result;
 RETURN result;
END $$;


ALTER FUNCTION auditar_sst.panel_update_email_admin_v1(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: panel_update_email_claim_v1(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_update_email_claim_v1() RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE q auditar_sst.panel_update_email_queue_v1%ROWTYPE; addr text;
BEGIN
 -- Never replay a message after an uncertain network or logging failure.
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status='failed',delivery_note='unconfirmed_no_retry',updated_at=now() WHERE status='sending' AND claimed_at<now()-interval '15 minutes';
 SELECT * INTO q FROM auditar_sst.panel_update_email_queue_v1 WHERE status='waiting_provider' AND available_at<=now() ORDER BY available_at,id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','empty'); END IF;
 -- Only send recent notices; do not flood clients with old backlog on activation.
 IF q.created_at<now()-interval '48 hours' THEN
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status='cancelled',delivery_note='expired_backlog',updated_at=now() WHERE id=q.id; RETURN jsonb_build_object('state','skipped'); END IF;
 SELECT n.email INTO addr FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role='cliente' JOIN auditar_sst.memberships m ON m.identity_id=i.id AND m.company_id=q.company_id AND m.active AND m.role IN ('client','company_admin') JOIN neon_auth."user" n ON n.id::text=i.auth_subject AND n."emailVerified" AND NOT coalesce(n.banned,false)
 JOIN auditar_sst.companies c ON c.id=q.company_id AND c.active JOIN auditar_sst.panel_update_email_settings_v1 s ON s.company_id=c.id AND s.enabled
 WHERE i.id=q.recipient_id AND i.active AND NOT EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c.id AND z.archived)
 AND n.email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' AND n.email !~* '\.local$'
 AND EXISTS(SELECT 1 FROM unnest(q.kinds) k WHERE (k IN ('report','document') AND l.permissions->'relatorios'='true'::jsonb) OR (k IN ('finding','action','correction') AND l.permissions->'naoConformidades'='true'::jsonb) OR (k='message' AND l.permissions->'tratativas'='true'::jsonb AND l.permissions->'naoConformidades'='true'::jsonb));
 IF addr IS NULL THEN UPDATE auditar_sst.panel_update_email_queue_v1 SET status='cancelled',delivery_note='recipient_no_longer_eligible',updated_at=now() WHERE id=q.id; RETURN jsonb_build_object('state','skipped'); END IF;
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status='sending',claimed_at=now(),updated_at=now() WHERE id=q.id;
 RETURN jsonb_build_object('state','claimed','id',q.id,'to',addr);
END $_$;


ALTER FUNCTION auditar_sst.panel_update_email_claim_v1() OWNER TO neondb_owner;

--

-- Name: panel_update_email_enqueue_v1(uuid, text, text, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_update_email_enqueue_v1(c uuid, k text, perm text, topic text DEFAULT 'GERAL'::text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE slot timestamptz:=date_bin('30 minutes',statement_timestamp(),'2000-01-01 00:00+00'::timestamptz);
BEGIN
 IF k NOT IN ('report','finding','action','correction','document','message') OR perm NOT IN ('relatorios','naoConformidades','tratativas') THEN RETURN; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.panel_update_email_settings_v1 s JOIN auditar_sst.companies co ON co.id=s.company_id AND co.active WHERE s.company_id=c AND s.enabled) OR EXISTS(SELECT 1 FROM auditar_sst.original_panel_archive_v1 z WHERE z.company_id=c AND z.archived) THEN RETURN; END IF;
 INSERT INTO auditar_sst.panel_update_email_queue_v1 AS q(company_id,recipient_id,bucket,available_at,kinds)
 SELECT DISTINCT c,i.id,slot,slot+interval '30 minutes',ARRAY[k] FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_active AND l.legacy_role='cliente' JOIN auditar_sst.memberships m ON m.identity_id=i.id AND m.company_id=c AND m.active AND m.role IN ('client','company_admin') JOIN neon_auth."user" n ON n.id::text=i.auth_subject AND n."emailVerified" AND NOT coalesce(n.banned,false)
 WHERE i.active AND i.id IS DISTINCT FROM auditar_sst.actor_id() AND l.permissions->perm='true'::jsonb AND (perm<>'tratativas' OR topic='GERAL' OR l.permissions->'naoConformidades'='true'::jsonb) AND n.email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' AND n.email !~* '\.local$'
 ON CONFLICT(company_id,recipient_id,bucket) DO UPDATE SET kinds=ARRAY(SELECT DISTINCT x FROM unnest(q.kinds||excluded.kinds) x ORDER BY x),event_count=q.event_count+1,updated_at=clock_timestamp() WHERE q.status='waiting_provider';
END $_$;


ALTER FUNCTION auditar_sst.panel_update_email_enqueue_v1(c uuid, k text, perm text, topic text) OWNER TO neondb_owner;

--

-- Name: panel_update_email_finish_v1(uuid, boolean, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_update_email_finish_v1(k uuid, accepted boolean, provider_id text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
BEGIN
 IF k IS NULL OR accepted IS NULL OR (accepted AND (provider_id IS NULL OR provider_id !~ '^[a-zA-Z0-9_-]{1,128}$')) OR (NOT accepted AND provider_id IS NOT NULL) THEN RAISE EXCEPTION 'invalid result' USING ERRCODE='22023'; END IF;
 UPDATE auditar_sst.panel_update_email_queue_v1 SET status=CASE WHEN accepted THEN 'sent' ELSE 'failed' END,provider_message_id=provider_id,delivery_note=CASE WHEN accepted THEN 'provider_accepted' ELSE 'unconfirmed_no_retry' END,sent_at=CASE WHEN accepted THEN now() ELSE NULL END,updated_at=now() WHERE id=k AND status='sending';
 RETURN FOUND;
END $_$;


ALTER FUNCTION auditar_sst.panel_update_email_finish_v1(k uuid, accepted boolean, provider_id text) OWNER TO neondb_owner;

--

-- Name: panel_update_email_oidc_v1(text, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_update_email_oidc_v1(r text, op text, p jsonb DEFAULT '{}'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE v auditar_sst.panel_update_email_oidc_runs_v1%ROWTYPE; result jsonb; stage text; jid uuid; accepted boolean;
BEGIN
 IF r IS NULL OR r !~ '^[0-9]{1,20}:[0-9]{1,6}$' OR op NOT IN ('health','claim','finish') OR jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid worker request' USING ERRCODE='22023'; END IF;
 INSERT INTO auditar_sst.panel_update_email_oidc_runs_v1(run_key) VALUES(r) ON CONFLICT DO NOTHING;
 SELECT * INTO v FROM auditar_sst.panel_update_email_oidc_runs_v1 WHERE run_key=r FOR UPDATE;
 IF v.closed OR v.started_at<now()-interval '10 minutes' THEN RAISE EXCEPTION 'run closed' USING ERRCODE='42501'; END IF;
 IF op='health' THEN
  stage:=p->>'stage';
  IF stage IS NULL OR stage NOT IN ('ready','smtp_verified','processed','failed') OR (p-'stage')<>'{}'::jsonb THEN RAISE EXCEPTION 'invalid stage' USING ERRCODE='22023'; END IF;
  IF stage='smtp_verified' THEN UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET verified_at=now() WHERE run_key=r;
  ELSIF stage='processed' THEN IF v.pending_id IS NOT NULL THEN RAISE EXCEPTION 'unfinished claim' USING ERRCODE='42501'; END IF; UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET closed=true WHERE run_key=r;
  ELSIF stage='failed' THEN UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET closed=true WHERE run_key=r; END IF;
  RETURN auditar_sst.panel_update_email_worker_check_v1(stage);
 ELSIF op='claim' THEN
  IF p<>'{}'::jsonb OR v.verified_at IS NULL OR v.verified_at<now()-interval '5 minutes' OR v.pending_id IS NOT NULL OR v.attempts>=10 THEN RAISE EXCEPTION 'claim not permitted' USING ERRCODE='42501'; END IF;
  result:=auditar_sst.panel_update_email_claim_v1();
  UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET attempts=attempts+1,pending_id=CASE WHEN result->>'state'='claimed' THEN (result->>'id')::uuid ELSE NULL END WHERE run_key=r;
  RETURN result;
 ELSE
  IF (p-ARRAY['id','accepted'])<>'{}'::jsonb OR jsonb_typeof(p->'accepted') IS DISTINCT FROM 'boolean' OR coalesce(p->>'id','') !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid completion' USING ERRCODE='22023'; END IF;
  jid:=(p->>'id')::uuid; accepted:=(p->>'accepted')::boolean;
  IF v.pending_id IS DISTINCT FROM jid THEN RAISE EXCEPTION 'claim not owned' USING ERRCODE='42501'; END IF;
  IF NOT auditar_sst.panel_update_email_finish_v1(jid,accepted,CASE WHEN accepted THEN 'auditar-panel-'||jid::text ELSE NULL END) THEN RAISE EXCEPTION 'claim unavailable' USING ERRCODE='42501'; END IF;
  UPDATE auditar_sst.panel_update_email_oidc_runs_v1 SET pending_id=NULL WHERE run_key=r;
  RETURN jsonb_build_object('ok',true);
 END IF;
END $_$;


ALTER FUNCTION auditar_sst.panel_update_email_oidc_v1(r text, op text, p jsonb) OWNER TO neondb_owner;

--

-- Name: panel_update_email_trigger_v1(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_update_email_trigger_v1() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE f uuid; p uuid;
BEGIN
 IF TG_TABLE_NAME='inspections' THEN
  IF NEW.status='published' AND (TG_OP='INSERT' OR ROW(NEW.status,NEW.title,NEW.site,NEW.inspected_at) IS DISTINCT FROM ROW(OLD.status,OLD.title,OLD.site,OLD.inspected_at)) THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'report','relatorios'); END IF;
 ELSIF TG_TABLE_NAME='findings' THEN
  IF NEW.status<>'archived' AND (TG_OP='INSERT' OR ROW(NEW.title,NEW.description,NEW.recommendation,NEW.priority,NEW.status,NEW.due_at) IS DISTINCT FROM ROW(OLD.title,OLD.description,OLD.recommendation,OLD.priority,OLD.status,OLD.due_at)) AND EXISTS(SELECT 1 FROM auditar_sst.inspections i WHERE i.company_id=NEW.company_id AND i.id=NEW.inspection_id AND i.status='published') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'finding','naoConformidades'); END IF;
 ELSIF TG_TABLE_NAME='finding_action_assignments_v1' THEN
  IF (TG_OP='INSERT' OR ROW(NEW.responsible,NEW.action_text) IS DISTINCT FROM ROW(OLD.responsible,OLD.action_text)) AND EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=NEW.company_id AND f.id=NEW.finding_id AND f.status<>'archived') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'action','naoConformidades'); END IF;
 ELSIF TG_TABLE_NAME='corrections' THEN
  IF NEW.status IN ('approved','rejected') AND (TG_OP='INSERT' OR NEW.status IS DISTINCT FROM OLD.status) AND EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=NEW.company_id AND f.id=NEW.finding_id AND f.status<>'archived') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'correction','naoConformidades'); END IF;
 ELSIF TG_TABLE_NAME='portal_media_links_v1' THEN
  IF NEW.kind IN ('pdf','report_pdf') AND EXISTS(SELECT 1 FROM auditar_sst.inspections i WHERE i.company_id=NEW.company_id AND i.id=NEW.inspection_id AND i.status='published') THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'document','relatorios'); END IF;
 ELSIF TG_TABLE_NAME='treatment_events' THEN
  IF NEW.actor_role IN ('admin','tecnico') AND NEW.event->>'type' IN ('mensagem','resposta_tecnica','solicitar_verificacao','revisao_tecnica','eficacia_confirmada') AND (NEW.topic_id='GERAL' OR EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id AND i.status='published' WHERE f.company_id=NEW.company_id AND f.id::text=NEW.topic_id AND f.status<>'archived')) THEN PERFORM auditar_sst.panel_update_email_enqueue_v1(NEW.company_id,'message','tratativas',NEW.topic_id); END IF;
 END IF;
 RETURN NEW;
END $$;


ALTER FUNCTION auditar_sst.panel_update_email_trigger_v1() OWNER TO neondb_owner;

--

-- Name: panel_update_email_worker_check_v1(text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.panel_update_email_worker_check_v1(stage text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE due bigint; verified timestamptz;
BEGIN
 IF stage NOT IN ('ready','smtp_verified','processed','failed') OR stage IS NULL THEN RAISE EXCEPTION 'invalid worker stage' USING ERRCODE='22023'; END IF;
 INSERT INTO auditar_sst.panel_update_email_worker_health_v1(singleton,checked_at,smtp_verified_at,last_result) VALUES(true,now(),CASE WHEN stage='smtp_verified' THEN now() ELSE NULL END,stage)
 ON CONFLICT(singleton) DO UPDATE SET checked_at=excluded.checked_at,smtp_verified_at=CASE WHEN stage='smtp_verified' THEN now() WHEN stage='failed' THEN NULL ELSE auditar_sst.panel_update_email_worker_health_v1.smtp_verified_at END,last_result=excluded.last_result;
 SELECT count(*) INTO due FROM auditar_sst.panel_update_email_queue_v1 WHERE (status='waiting_provider' AND available_at<=now()) OR (status='sending' AND claimed_at<now()-interval '15 minutes');
 SELECT smtp_verified_at INTO verified FROM auditar_sst.panel_update_email_worker_health_v1 WHERE singleton;
 RETURN jsonb_build_object('ok',true,'due',due,'smtpVerifiedRecently',coalesce(verified>now()-interval '24 hours',false));
END $$;


ALTER FUNCTION auditar_sst.panel_update_email_worker_check_v1(stage text) OWNER TO neondb_owner;

--

-- Name: periodic_report_preview(uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.periodic_report_preview(c uuid, p_kind text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); today date:=(now() AT TIME ZONE 'America/Fortaleza')::date; start_day date; end_day date; totals jsonb; s auditar_sst.periodic_report_settings%ROWTYPE; nm text;
BEGIN
SELECT name INTO nm FROM auditar_sst.companies WHERE id=c AND active;
IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
IF p_kind IS NULL OR p_kind NOT IN ('weekly','monthly') THEN RAISE EXCEPTION 'invalid report' USING ERRCODE='22023'; END IF;
SELECT * INTO s FROM auditar_sst.periodic_report_settings WHERE company_id=c;
IF p_kind='weekly' THEN start_day:=date_trunc('week',today::timestamp)::date-7;end_day:=start_day+7;
ELSE end_day:=date_trunc('month',today::timestamp)::date;start_day:=(end_day-interval '1 month')::date; END IF;
SELECT jsonb_build_object('publishedInspections',(SELECT count(*) FROM auditar_sst.inspections i WHERE i.company_id=c AND i.status='published' AND (i.inspected_at AT TIME ZONE 'America/Fortaleza')::date>=start_day AND (i.inspected_at AT TIME ZONE 'America/Fortaleza')::date<end_day),'findingsCreated',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status<>'archived' AND (f.created_at AT TIME ZONE 'America/Fortaleza')::date>=start_day AND (f.created_at AT TIME ZONE 'America/Fortaleza')::date<end_day),'approvedCorrections',(SELECT count(*) FROM auditar_sst.corrections x JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE x.company_id=c AND x.status='approved' AND i.status='published' AND (x.reviewed_at AT TIME ZONE 'America/Fortaleza')::date>=start_day AND (x.reviewed_at AT TIME ZONE 'America/Fortaleza')::date<end_day),'currentOpen',(SELECT count(*) FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND i.status='published' AND f.status IN ('open','awaiting_validation'))) INTO totals;
RETURN jsonb_build_object('ok',true,'companyId',c,'companyName',nm,'kind',p_kind,'from',start_day,'through',end_day-1,'generatedAt',now(),'timeZone','America/Fortaleza','totals',totals,'currentOpenIsSnapshot',true,'deliveryConfigured',false,'pdfGenerated',false,'periodKey',p_kind||':'||start_day::text,'scheduledToday',CASE WHEN p_kind='weekly' THEN coalesce(s.weekly_enabled,false) AND extract(isodow FROM today)=s.weekly_day ELSE coalesce(s.monthly_enabled,false) AND extract(day FROM today)=s.monthly_day END); END $$;


ALTER FUNCTION auditar_sst.periodic_report_preview(c uuid, p_kind text) OWNER TO neondb_owner;

--

-- Name: periodic_settings(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.periodic_settings(c uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.require_global_admin(); s auditar_sst.periodic_report_settings%ROWTYPE; k text;
BEGIN
IF NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND active) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
IF p IS NOT NULL THEN
IF jsonb_typeof(p) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
FOREACH k IN ARRAY ARRAY['trainingAlertsEnabled','weeklyReportEnabled','monthlyReportEnabled'] LOOP IF jsonb_typeof(p->k) IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF; END LOOP;
IF coalesce(p->>'weeklyReportDay','') !~ '^[1-7]$' OR coalesce(p->>'monthlyReportDay','') !~ '^([1-9]|[12][0-9]|3[01])$' THEN RAISE EXCEPTION 'invalid day' USING ERRCODE='22023'; END IF;
INSERT INTO auditar_sst.periodic_report_settings(company_id,training_alerts,medical_alerts,weekly_enabled,weekly_day,monthly_enabled,monthly_day) VALUES(c,(p->>'trainingAlertsEnabled')::boolean,false,(p->>'weeklyReportEnabled')::boolean,(p->>'weeklyReportDay')::int,(p->>'monthlyReportEnabled')::boolean,(p->>'monthlyReportDay')::int) ON CONFLICT(company_id) DO UPDATE SET training_alerts=excluded.training_alerts,medical_alerts=false,weekly_enabled=excluded.weekly_enabled,weekly_day=excluded.weekly_day,monthly_enabled=excluded.monthly_enabled,monthly_day=excluded.monthly_day,updated_at=now();
END IF;
SELECT * INTO s FROM auditar_sst.periodic_report_settings WHERE company_id=c;
RETURN jsonb_build_object('ok',true,'trainingAlertsEnabled',coalesce(s.training_alerts,false),'medicalAlertsEnabled',false,'weeklyReportEnabled',coalesce(s.weekly_enabled,false),'weeklyReportDay',coalesce(s.weekly_day,5),'monthlyReportEnabled',coalesce(s.monthly_enabled,false),'monthlyReportDay',coalesce(s.monthly_day,5),'timeZone','America/Fortaleza','deliveryConfigured',false); END $_$;


ALTER FUNCTION auditar_sst.periodic_settings(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: portal_media_v1(uuid, uuid, text, text, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.portal_media_v1(c uuid, i uuid, mode text, k text DEFAULT NULL::text, u uuid DEFAULT NULL::uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(c); src text; result jsonb; changed int;
BEGIN
 IF a IS NULL OR r IS NULL OR NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=a AND l.legacy_active AND
   ((r IN ('technician','auditar_admin') AND l.legacy_role IN ('admin','tecnico')) OR
    (r IN ('client','company_admin') AND l.legacy_role='cliente' AND l.permissions->'relatorios'='true'::jsonb)))
 THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IS NULL OR mode NOT IN ('list','get','share','unshare') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
 IF mode IN ('share','unshare') THEN
  IF r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 END IF;
 SELECT legacy_id INTO src FROM auditar_sst.inspections WHERE company_id=c AND id=i AND status='published';
 IF NOT FOUND OR src IS NULL OR NOT auditar_sst.can_view_inspection(c,i) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 IF mode='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('kind',l.kind,'assetId',l.asset_id,'mime',p.mime,'size',octet_length(p.data),'sha256',p.checksum) ORDER BY l.shared_at,l.asset_id),'[]')
  INTO result FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id)
  WHERE l.company_id=c AND l.inspection_id=i AND l.record_id=src;
  RETURN jsonb_build_object('ok',true,'items',result);
 END IF;
 IF k IS NULL OR k NOT IN ('photo','pdf') OR u IS NULL THEN RAISE EXCEPTION 'invalid asset' USING ERRCODE='22023'; END IF;
 IF mode='share' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=src AND p.kind=k AND p.asset_id=u AND
   ((k='photo' AND p.mime IN ('image/jpeg','image/png','image/webp')) OR (k='pdf' AND p.mime='application/pdf')) AND p.checksum=encode(sha256(p.data),'hex'))
  THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  IF (SELECT count(*) FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i)>=100 AND NOT EXISTS(SELECT 1 FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND kind=k AND asset_id=u)
  THEN RAISE EXCEPTION 'limit exceeded' USING ERRCODE='23514'; END IF;
  INSERT INTO auditar_sst.portal_media_links_v1(company_id,inspection_id,record_id,kind,asset_id,shared_by) VALUES(c,i,src,k,u,a) ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS changed=ROW_COUNT;
 ELSIF mode='unshare' THEN
  DELETE FROM auditar_sst.portal_media_links_v1 WHERE company_id=c AND inspection_id=i AND kind=k AND asset_id=u;
  GET DIAGNOSTICS changed=ROW_COUNT;
 ELSE
  SELECT jsonb_build_object('ok',true,'kind',p.kind,'assetId',p.asset_id,'mime',p.mime,'size',octet_length(p.data),'sha256',p.checksum,'base64',encode(p.data,'base64'))
   INTO result FROM auditar_sst.portal_media_links_v1 l JOIN auditar_sst.private_media_pilot_v1 p USING(company_id,record_id,kind,asset_id)
   WHERE l.company_id=c AND l.inspection_id=i AND l.record_id=src AND l.kind=k AND l.asset_id=u;
  IF result IS NULL THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
  RETURN result;
 END IF;
 IF changed=1 THEN INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata)
  VALUES(c,a,'portal_media_'||mode,'inspection',i,jsonb_build_object('kind',k,'assetId',u)); END IF;
 RETURN jsonb_build_object('ok',true,'shared',mode='share','changed',changed=1);
END $$;


ALTER FUNCTION auditar_sst.portal_media_v1(c uuid, i uuid, mode text, k text, u uuid) OWNER TO neondb_owner;

--

-- Name: portal_overview(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.portal_overview(p_company uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE r text:=auditar_sst.company_role(p_company); profile jsonb:=auditar_sst.account_status(); result jsonb;
BEGIN
IF r IS NULL OR (r IN ('client','company_admin') AND profile->'permissions'->'indicadores' IS DISTINCT FROM 'true'::jsonb) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT jsonb_build_object('inspections',(SELECT count(*) FROM auditar_sst.inspections WHERE company_id=p_company AND status<>'archived'),'open',(SELECT count(*) FROM auditar_sst.findings WHERE company_id=p_company AND status='open'),'awaitingValidation',(SELECT count(*) FROM auditar_sst.findings WHERE company_id=p_company AND status='awaiting_validation'),'resolved',(SELECT count(*) FROM auditar_sst.findings WHERE company_id=p_company AND status='resolved'),'overdue',(SELECT count(*) FROM auditar_sst.findings WHERE company_id=p_company AND status='open' AND due_at<now()),'documents',(SELECT count(*) FROM auditar_sst.documents WHERE company_id=p_company AND status='verified'),'source','published_operational_tables') INTO result;
RETURN result; END $$;


ALTER FUNCTION auditar_sst.portal_overview(p_company uuid) OWNER TO neondb_owner;

--

-- Name: private_media_allowed_v1(uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.private_media_allowed_v1(c uuid, r text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
 SELECT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false)
 AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l
  WHERE l.identity_id=auditar_sst.actor_id() AND l.legacy_active AND l.legacy_role IN ('admin','tecnico'))
 AND EXISTS(SELECT 1 FROM auditar_sst.device_records d
  WHERE d.company_id=c AND d.table_name='inspections' AND d.record_id=r AND NOT d.deleted)
$$;


ALTER FUNCTION auditar_sst.private_media_allowed_v1(c uuid, r text) OWNER TO neondb_owner;

--

-- Name: private_media_get_v1(uuid, text, text, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.private_media_get_v1(c uuid, r text, k text, a uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('meta',jsonb_build_object('companyId',p.company_id,'recordId',p.record_id,
  'kind',p.kind,'assetId',p.asset_id,'mime',p.mime,'size',octet_length(p.data),'sha256',p.checksum),
  'base64',encode(p.data,'base64')) INTO result
 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=r AND p.kind=k AND p.asset_id=a;
 RETURN result;
END $$;


ALTER FUNCTION auditar_sst.private_media_get_v1(c uuid, r text, k text, a uuid) OWNER TO neondb_owner;

--

-- Name: private_media_put_v1(uuid, text, text, uuid, text, text, bytea); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.private_media_put_v1(c uuid, r text, k text, a uuid, m text, h text, b bytea) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE used_bytes bigint;
BEGIN
 IF NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF a IS NULL OR r IS NULL OR r !~ '^[A-Za-z0-9_-]{1,120}$' OR k IS NULL OR k NOT IN ('photo','signature','pdf')
  OR m IS NULL OR h IS NULL OR b IS NULL OR octet_length(b) NOT BETWEEN 1 AND 3145728
  OR h<>encode(sha256(b),'hex') THEN RAISE EXCEPTION 'invalid media' USING ERRCODE='22023'; END IF;
 -- Serialize quota and immutable insertion by company, recheck after lock.
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT auditar_sst.private_media_allowed_v1(c,r) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c AND p.record_id=r AND p.kind=k AND p.asset_id=a) THEN RETURN 'exists'; END IF;
 SELECT coalesce(sum(octet_length(p.data)),0) INTO used_bytes FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c;
 IF used_bytes+octet_length(b)>31457280 THEN RAISE EXCEPTION 'pilot quota exceeded' USING ERRCODE='54000'; END IF;
 INSERT INTO auditar_sst.private_media_pilot_v1(company_id,record_id,kind,asset_id,mime,checksum,data,created_by)
 VALUES(c,r,k,a,m,h,b,auditar_sst.actor_id());
 RETURN 'created';
END $_$;


ALTER FUNCTION auditar_sst.private_media_put_v1(c uuid, r text, k text, a uuid, m text, h text, b bytea) OWNER TO neondb_owner;

--

-- Name: publish_synced_inspection(uuid, text, bigint, jsonb, jsonb, uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.publish_synced_inspection(p_company uuid, p_record text, p_version bigint, p_data jsonb, p_findings jsonb, p_operation uuid, p_hash text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(p_company); prior auditar_sst.sync_operations%ROWTYPE; src auditar_sst.device_records%ROWTYPE; f jsonb; fid text; ids text[]:='{}'; iid uuid; result jsonb; qty integer:=0;
BEGIN
IF a IS NULL OR r IS NULL OR r NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_record IS NULL OR length(btrim(p_record)) NOT BETWEEN 1 AND 200 OR p_version IS NULL OR p_version<1 OR p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' OR jsonb_typeof(p_data) IS DISTINCT FROM 'object' OR jsonb_typeof(p_findings) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
IF jsonb_array_length(p_findings)>100 OR octet_length(p_data::text)+octet_length(p_findings::text)>500000 OR jsonb_typeof(p_data->'title') IS DISTINCT FROM 'string' OR length(btrim(p_data->>'title')) NOT BETWEEN 1 AND 500 OR coalesce(p_data->>'inspectedAt','') !~ '^\d{4}-\d{2}-\d{2}T' OR length(coalesce(p_data->>'site',''))>500 THEN RAISE EXCEPTION 'invalid inspection' USING ERRCODE='22023'; END IF;
PERFORM 1 FROM auditar_sst.companies WHERE id=p_company FOR UPDATE;
IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(p_company) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,p_company) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
SELECT * INTO prior FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=a AND operation_id=p_operation;
IF FOUND THEN IF prior.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN prior.response; END IF;
SELECT * INTO src FROM auditar_sst.device_records WHERE company_id=p_company AND table_name='inspections' AND record_id=p_record AND NOT deleted;
IF NOT FOUND OR src.server_version<>p_version THEN RAISE EXCEPTION 'source version conflict' USING ERRCODE='23514'; END IF;
IF EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=p_company AND legacy_id=p_record) THEN RAISE EXCEPTION 'inspection already published' USING ERRCODE='23505'; END IF;
INSERT INTO auditar_sst.inspections(company_id,legacy_id,title,site,inspected_at,author_id,status) VALUES(p_company,p_record,btrim(p_data->>'title'),nullif(btrim(p_data->>'site'),''),(p_data->>'inspectedAt')::timestamptz,a,'published') RETURNING id INTO iid;
FOR f IN SELECT value FROM jsonb_array_elements(p_findings) LOOP
fid:=f->>'recordId';
IF jsonb_typeof(f) IS DISTINCT FROM 'object' OR fid IS NULL OR length(btrim(fid)) NOT BETWEEN 1 AND 200 OR fid=ANY(ids) OR coalesce(f->>'serverVersion','') !~ '^[0-9]{1,16}$' OR jsonb_typeof(f->'title') IS DISTINCT FROM 'string' OR length(btrim(f->>'title')) NOT BETWEEN 1 AND 500 OR jsonb_typeof(f->'description') IS DISTINCT FROM 'string' OR length(btrim(f->>'description')) NOT BETWEEN 1 AND 12000 OR length(coalesce(f->>'recommendation',''))>12000 OR coalesce(f->>'priority','') NOT IN ('low','medium','high','critical') THEN RAISE EXCEPTION 'invalid finding' USING ERRCODE='22023'; END IF;
SELECT * INTO src FROM auditar_sst.device_records WHERE company_id=p_company AND table_name='non_conformities' AND record_id=fid AND NOT deleted;
IF NOT FOUND OR src.server_version<>(f->>'serverVersion')::bigint THEN RAISE EXCEPTION 'source version conflict' USING ERRCODE='23514'; END IF;
IF coalesce(src.payload->>'inspection_id',src.payload->>'inspectionId','')<>p_record THEN RAISE EXCEPTION 'source parent mismatch' USING ERRCODE='23514'; END IF;
INSERT INTO auditar_sst.findings(company_id,inspection_id,legacy_id,title,description,recommendation,priority,due_at) VALUES(p_company,iid,fid,btrim(f->>'title'),btrim(f->>'description'),nullif(btrim(f->>'recommendation'),''),f->>'priority',nullif(f->>'dueAt','')::timestamptz);
ids:=array_append(ids,fid);qty:=qty+1;
END LOOP;
-- Publication must represent every current, nondeleted finding of this inspection.
-- The same company lock serializes this check with device_sync_push.
IF EXISTS(SELECT 1 FROM auditar_sst.device_records d
 WHERE d.company_id=p_company AND d.table_name='non_conformities' AND NOT d.deleted
 AND coalesce(d.payload->>'inspection_id',d.payload->>'inspectionId','')=p_record
 AND NOT (d.record_id=ANY(ids))) THEN
 RAISE EXCEPTION 'incomplete finding selection' USING ERRCODE='23514';
END IF;
result:=jsonb_build_object('ok',true,'inspectionId',iid,'findings',qty,'status','published');
INSERT INTO auditar_sst.audit_events(company_id,actor_id,event_type,entity_type,entity_id,metadata) VALUES(p_company,a,'inspection_published','inspection',iid,jsonb_build_object('sourceRecord',p_record,'sourceVersion',p_version,'findings',qty));
INSERT INTO auditar_sst.sync_operations(company_id,actor_id,operation_id,request_hash,response) VALUES(p_company,a,p_operation,p_hash,result);
RETURN result;
END $_$;


ALTER FUNCTION auditar_sst.publish_synced_inspection(p_company uuid, p_record text, p_version bigint, p_data jsonb, p_findings jsonb, p_operation uuid, p_hash text) OWNER TO neondb_owner;

--

-- Name: r2_shadow_receipt_v1(uuid, text, text, uuid, uuid, text, text, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.r2_shadow_receipt_v1(c uuid, family text, r text, aid uuid, fid uuid, k text, mode text, h text, n integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); m jsonb; key_ text; hash_ text; size_ integer; rec auditar_sst.r2_shadow_receipts_v1%ROWTYPE; sig auditar_sst.private_media_pilot_v1%ROWTYPE; ronda auditar_sst.ronda_private_media_v1%ROWTYPE; report auditar_sst.external_reports_v1%ROWTYPE; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR c IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) OR mode IS NULL OR mode NOT IN ('metadata','reserve','record_verified','recover') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('reserve','record_verified') THEN
  PERFORM pg_advisory_xact_lock(20761209,91);
  IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 -- Existing metadata functions independently authorize source and enforce eligibility.
 -- Never call their reserve or record_verified modes for R2.
 CASE family
 WHEN 'report' THEN
  IF aid IS NULL OR r IS NOT NULL OR fid IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  IF mode='recover' THEN
   SELECT * INTO report FROM auditar_sst.external_reports_v1 WHERE company_id=c AND id=aid AND status IN ('draft','published') AND created_at>=timestamptz '2026-12-08 16:16:39+00';
   IF NOT FOUND THEN RAISE EXCEPTION 'eligible report not found' USING ERRCODE='P0002'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'reportId',aid,'sha256',report.sha256,'size',octet_length(report.data),'objectKey','companies/'||c::text||'/external-reports/'||aid::text||'/'||report.sha256||'.pdf');
  ELSE
   m:=auditar_sst.external_report_object_v1(c,aid,'metadata',NULL,NULL);
  END IF;
 WHEN 'photo' THEN
  IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NOT NULL THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.external_photo_object_v1(c,fid,aid,'metadata',NULL,NULL);
 WHEN 'internal' THEN
  IF aid IS NULL OR r IS NULL OR fid IS NOT NULL OR k IS NULL OR k NOT IN ('photo','pdf','signature') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  IF k='signature' THEN
   IF r !~ '^[A-Za-z0-9_-]{1,120}$' OR NOT coalesce(auditar_sst.private_media_allowed_v1(c,r),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
   SELECT * INTO sig FROM auditar_sst.private_media_pilot_v1 WHERE company_id=c AND record_id=r AND kind=k AND asset_id=aid AND created_at>=timestamptz '2026-12-09 19:44:42+00';
   IF NOT FOUND THEN RAISE EXCEPTION 'eligible signature not found' USING ERRCODE='P0002'; END IF;
   m:=jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind',k,'assetId',aid,'sha256',sig.checksum,'mime',sig.mime,'size',octet_length(sig.data),'objectKey','companies/'||c::text||'/inspections/'||r||'/'||k||'/'||aid::text||'/'||sig.checksum);
  ELSE
   m:=auditar_sst.internal_media_object_v1(c,r,k,aid,'metadata',NULL,NULL);
  END IF;
 WHEN 'ronda' THEN
  IF aid IS NULL OR r IS NULL OR fid IS NOT NULL OR k IS DISTINCT FROM 'photo' OR r !~ '^ronda-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  SELECT * INTO ronda FROM auditar_sst.ronda_private_media_v1 WHERE company_id=c AND record_id=r AND asset_id=aid AND created_at>=timestamptz '2026-12-09 19:44:42+00';
  IF NOT FOUND OR NOT coalesce(auditar_sst.ronda_photo_allowed_v1(c,r,aid,ronda.mime,ronda.checksum,octet_length(ronda.data)),false) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
  m:=jsonb_build_object('ok',true,'companyId',c,'recordId',r,'kind','photo','assetId',aid,'sha256',ronda.checksum,'mime',ronda.mime,'size',octet_length(ronda.data),'objectKey','companies/'||c::text||'/ronda/'||r||'/photo/'||aid::text||'/'||ronda.checksum);
 WHEN 'correction' THEN
  IF aid IS NULL OR fid IS NULL OR r IS NOT NULL OR k IS NULL OR k NOT IN ('before','after') THEN RAISE EXCEPTION 'invalid scope' USING ERRCODE='22023'; END IF;
  m:=auditar_sst.correction_media_object_v1(c,fid,aid,k,'metadata',NULL,NULL);
 ELSE RAISE EXCEPTION 'invalid family' USING ERRCODE='22023';
 END CASE;
 key_:=m->>'objectKey'; hash_:=m->>'sha256'; size_:=(m->>'size')::integer;
 IF m->>'ok' IS DISTINCT FROM 'true' OR m->>'companyId' IS DISTINCT FROM c::text OR key_ IS NULL OR key_ NOT LIKE 'companies/'||c::text||'/%' OR hash_ IS NULL OR hash_ !~ '^[0-9a-f]{64}$' OR size_ IS NULL OR size_ NOT BETWEEN 1 AND 3145728 THEN RAISE EXCEPTION 'invalid source metadata' USING ERRCODE='23514'; END IF;
 IF mode IN ('reserve','record_verified') AND (h IS DISTINCT FROM hash_ OR n IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'source changed' USING ERRCODE='23514'; END IF;
 IF mode='reserve' THEN
  IF NOT EXISTS(SELECT 1 FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_) THEN
   SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.r2_shadow_receipts_v1;
   IF total+n>536870912 OR company_total+n>31457280 THEN RAISE EXCEPTION 'R2 quota reached' USING ERRCODE='54000'; END IF;
  END IF;
  INSERT INTO auditar_sst.r2_shadow_receipts_v1(company_id,object_key,sha256,size_bytes,reserved_by) VALUES(c,key_,hash_,size_,a) ON CONFLICT(company_id,object_key) DO NOTHING;
 END IF;
 SELECT * INTO rec FROM auditar_sst.r2_shadow_receipts_v1 WHERE company_id=c AND object_key=key_ FOR UPDATE;
 IF rec.object_key IS NOT NULL AND (rec.sha256 IS DISTINCT FROM hash_ OR rec.size_bytes IS DISTINCT FROM size_) THEN RAISE EXCEPTION 'R2 receipt mismatch' USING ERRCODE='23514'; END IF;
 IF mode='recover' AND (rec.object_key IS NULL OR rec.verified_at IS NULL) THEN RAISE EXCEPTION 'verified receipt required' USING ERRCODE='23514'; END IF;
 IF mode='record_verified' THEN
  IF rec.object_key IS NULL THEN RAISE EXCEPTION 'R2 reservation missing' USING ERRCODE='23514'; END IF;
  IF rec.verified_at IS NULL THEN
   UPDATE auditar_sst.r2_shadow_receipts_v1 SET verified_by=a,verified_at=now() WHERE company_id=c AND object_key=key_ RETURNING * INTO rec;
  END IF;
 END IF;
 RETURN m||jsonb_build_object('provider','cloudflare-r2','reserved',rec.object_key IS NOT NULL,'verified',rec.verified_at IS NOT NULL);
END $_$;


ALTER FUNCTION auditar_sst.r2_shadow_receipt_v1(c uuid, family text, r text, aid uuid, fid uuid, k text, mode text, h text, n integer) OWNER TO neondb_owner;

--

-- Name: report_priority_v1(text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.report_priority_v1(raw text) RETURNS text
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE lower(translate(btrim(coalesce(raw,'')),'áàâãéêíóôõúçÁÀÂÃÉÊÍÓÔÕÚÇ','aaaaeeioooucAAAAEEIOOOUC'))
 WHEN 'imediato' THEN 'critical' WHEN 'imediata' THEN 'critical' WHEN 'critica' THEN 'critical' WHEN 'critico' THEN 'critical' WHEN 'grave' THEN 'critical' WHEN 'critical' THEN 'critical'
 WHEN 'alta' THEN 'high' WHEN 'alto' THEN 'high' WHEN 'high' THEN 'high'
 WHEN 'media' THEN 'medium' WHEN 'medio' THEN 'medium' WHEN 'medium' THEN 'medium'
 WHEN 'baixa' THEN 'low' WHEN 'baixo' THEN 'low' WHEN 'low' THEN 'low'
 ELSE NULL END
$$;


ALTER FUNCTION auditar_sst.report_priority_v1(raw text) OWNER TO neondb_owner;

--

-- Name: require_epi_staff(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.require_epi_staff(c uuid) RETURNS uuid
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ DECLARE a uuid:=auditar_sst.actor_id(); BEGIN IF a IS NULL OR coalesce(auditar_sst.company_role(c),'') NOT IN ('technician','auditar_admin') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF; RETURN a; END $$;


ALTER FUNCTION auditar_sst.require_epi_staff(c uuid) OWNER TO neondb_owner;

--

-- Name: require_global_admin(); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.require_global_admin() RETURNS uuid
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ DECLARE a uuid:=auditar_sst.actor_id(); BEGIN IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND legacy_active AND legacy_role='admin' AND all_companies) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF; RETURN a; END $$;


ALTER FUNCTION auditar_sst.require_global_admin() OWNER TO neondb_owner;

--

-- Name: reserve_document(uuid, text, uuid, text, bigint, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.reserve_document(p_company uuid, p_parent_type text, p_parent uuid, p_mime text, p_size bigint, p_sha text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.company_role(p_company); d uuid:=gen_random_uuid(); k text; permitted boolean:=false;
BEGIN
IF a IS NULL OR r IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_parent IS NULL OR p_parent_type IS NULL OR p_parent_type NOT IN ('inspection','finding','correction') OR p_mime IS NULL OR p_mime NOT IN ('image/jpeg','image/png','image/webp','application/pdf') OR p_size IS NULL OR p_size NOT BETWEEN 1 AND 2097152 OR p_sha IS NULL OR p_sha !~ '^[a-f0-9]{64}$' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
IF r IN ('technician','auditar_admin') THEN
 permitted:=CASE p_parent_type WHEN 'inspection' THEN EXISTS(SELECT 1 FROM auditar_sst.inspections WHERE company_id=p_company AND id=p_parent AND status<>'archived') WHEN 'finding' THEN EXISTS(SELECT 1 FROM auditar_sst.findings WHERE company_id=p_company AND id=p_parent AND status<>'archived') WHEN 'correction' THEN EXISTS(SELECT 1 FROM auditar_sst.corrections WHERE company_id=p_company AND id=p_parent) ELSE false END;
ELSIF r IN ('client','company_admin') AND p_parent_type='correction' THEN
 permitted:=EXISTS(SELECT 1 FROM auditar_sst.corrections WHERE company_id=p_company AND id=p_parent AND submitted_by=a AND status='pending' AND auditar_sst.can_view_finding(p_company,finding_id)) AND EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=a AND permissions->'enviarEvidencia'='true'::jsonb);
END IF;
IF NOT permitted THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
k:='sst/'||p_company::text||'/'||d::text;
INSERT INTO auditar_sst.documents(company_id,id,inspection_id,finding_id,correction_id,uploaded_by,object_key,mime_type,size_bytes,sha256,status) VALUES(p_company,d,CASE WHEN p_parent_type='inspection' THEN p_parent END,CASE WHEN p_parent_type='finding' THEN p_parent END,CASE WHEN p_parent_type='correction' THEN p_parent END,a,k,p_mime,p_size,p_sha,'pending');
RETURN jsonb_build_object('id',d,'objectKey',k);
END $_$;


ALTER FUNCTION auditar_sst.reserve_document(p_company uuid, p_parent_type text, p_parent uuid, p_mime text, p_size bigint, p_sha text) OWNER TO neondb_owner;

--

-- Name: reserve_external_report_object_v1(uuid, uuid, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.reserve_external_report_object_v1(c uuid, rid uuid, h text, n integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.actor_id(); old auditar_sst.external_report_object_reservations_v1%ROWTYPE; source jsonb; total bigint; company_total bigint;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) OR c IS NULL OR rid IS NULL THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 -- Global serialized reservation, including pending/orphan candidates.
 PERFORM pg_advisory_xact_lock(20761208,52);
 source:=auditar_sst.external_report_object_v1(c,rid,'metadata',NULL,NULL);
 IF h IS NULL OR h IS DISTINCT FROM source->>'sha256' OR n IS NULL OR n IS DISTINCT FROM (source->>'size')::integer THEN RAISE EXCEPTION 'reservation mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO old FROM auditar_sst.external_report_object_reservations_v1 WHERE company_id=c AND report_id=rid;
 IF old.report_id IS NOT NULL THEN
  IF old.sha256 IS DISTINCT FROM h OR old.size_bytes IS DISTINCT FROM n THEN RAISE EXCEPTION 'reservation conflict' USING ERRCODE='23514'; END IF;
 ELSE
  SELECT coalesce(sum(size_bytes),0),coalesce(sum(size_bytes) FILTER(WHERE company_id=c),0) INTO total,company_total FROM auditar_sst.external_report_object_reservations_v1;
  IF total+n>1073741824 OR company_total+n>104857600 THEN RAISE EXCEPTION 'storage quota reached' USING ERRCODE='54000'; END IF;
  INSERT INTO auditar_sst.external_report_object_reservations_v1(company_id,report_id,sha256,size_bytes,reserved_by) VALUES(c,rid,h,n,a);
 END IF;
 RETURN jsonb_build_object('ok',true,'reserved',true,'companyId',c,'reportId',rid,'sha256',h,'size',n);
END $$;


ALTER FUNCTION auditar_sst.reserve_external_report_object_v1(c uuid, rid uuid, h text, n integer) OWNER TO neondb_owner;

--

-- Name: review_correction(uuid, uuid, text, text, uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.review_correction(p_company uuid, p_correction uuid, p_decision text, p_reason text, p_operation uuid, p_hash text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE v_actor uuid:=auditar_sst.actor_id(); v_role text:=auditar_sst.company_role(p_company); v_existing auditar_sst.sync_operations%ROWTYPE; v_finding uuid; v_status text; v_result jsonb; v_next text;
BEGIN
IF v_actor IS NULL OR (NOT coalesce(v_role IN ('technician','auditar_admin'),false) AND NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=v_actor AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF NOT auditar_sst.staff_access(v_actor,p_company) OR NOT EXISTS(SELECT 1 FROM auditar_sst.corrections x JOIN auditar_sst.findings f ON f.company_id=x.company_id AND f.id=x.finding_id JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE x.company_id=p_company AND x.id=p_correction AND f.status<>'archived' AND i.status='published') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF p_decision IS NULL OR p_decision NOT IN ('approved','rejected') OR length(coalesce(p_reason,''))>4000 OR (p_decision='rejected' AND length(btrim(coalesce(p_reason,'')))=0) OR p_operation IS NULL OR p_hash IS NULL OR p_hash !~ '^[a-f0-9]{64}$' THEN RAISE EXCEPTION 'invalid input' USING ERRCODE='22023'; END IF;
PERFORM pg_advisory_xact_lock(hashtextextended(p_company::text||':'||v_actor::text||':'||p_operation::text,0));
SELECT * INTO v_existing FROM auditar_sst.sync_operations WHERE company_id=p_company AND actor_id=v_actor AND operation_id=p_operation;
IF FOUND THEN IF v_existing.request_hash<>p_hash THEN RAISE EXCEPTION 'operation conflict' USING ERRCODE='23505'; END IF; RETURN v_existing.response; END IF;
IF EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=v_actor AND l.legacy_active AND l.legacy_role='admin' AND l.all_companies) THEN INSERT INTO auditar_sst.memberships(company_id,identity_id,role,active) VALUES(p_company,v_actor,'auditar_admin',false) ON CONFLICT(company_id,identity_id) DO NOTHING; END IF;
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
END $_$;


ALTER FUNCTION auditar_sst.review_correction(p_company uuid, p_correction uuid, p_decision text, p_reason text, p_operation uuid, p_hash text) OWNER TO neondb_owner;

--

-- Name: ronda_photo_allowed_v1(uuid, text, uuid, text, text, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.ronda_photo_allowed_v1(c uuid, r text, a uuid, m text, h text, n integer) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE p jsonb; refs jsonb;
BEGIN
 IF c IS NULL OR a IS NULL OR r IS NULL OR r !~ '^ronda-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
 OR m IS NULL OR m NOT IN ('image/jpeg','image/png') OR h IS NULL OR h !~ '^[a-f0-9]{64}$'
 OR n IS NULL OR n NOT BETWEEN 4 AND 3145728 THEN RETURN false; END IF;
 IF NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access l WHERE l.identity_id=auditar_sst.actor_id()
 AND l.legacy_active AND l.legacy_role IN ('admin','tecnico')) THEN RETURN false; END IF;
 SELECT d.payload INTO p FROM auditar_sst.device_records d WHERE d.company_id=c AND d.table_name='sst_records'
 AND d.record_id=substring(r from 7) AND NOT d.deleted;
 IF p IS NULL OR p->>'type' IS DISTINCT FROM 'OBSERVACAO_SEGURANCA' OR jsonb_typeof(p->'payload') IS DISTINCT FROM 'string' THEN RETURN false; END IF;
 p:=(p->>'payload')::jsonb;
 IF p->>'roundType' IS DISTINCT FROM 'RONDA_EXPRESSA' THEN RETURN false; END IF;
 refs:=p->'photoAssets';
 IF jsonb_typeof(refs) IS DISTINCT FROM 'array' OR jsonb_array_length(refs)>2 THEN RETURN false; END IF;
 RETURN EXISTS(SELECT 1 FROM jsonb_array_elements(refs) x WHERE x->>'assetId'=a::text
 AND x->>'mime'=m AND x->>'sha256'=h AND x->>'size'=n::text AND x->>'slot' IN ('1','2'));
EXCEPTION WHEN invalid_text_representation OR invalid_parameter_value THEN RETURN false;
END $_$;


ALTER FUNCTION auditar_sst.ronda_photo_allowed_v1(c uuid, r text, a uuid, m text, h text, n integer) OWNER TO neondb_owner;

--

-- Name: ronda_photo_get_v1(uuid, text, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.ronda_photo_get_v1(c uuid, r text, a uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE p auditar_sst.ronda_private_media_v1%ROWTYPE;
BEGIN
 SELECT * INTO p FROM auditar_sst.ronda_private_media_v1 x WHERE x.company_id=c AND x.record_id=r AND x.asset_id=a;
 IF NOT FOUND OR NOT auditar_sst.ronda_photo_allowed_v1(c,r,a,p.mime,p.checksum,octet_length(p.data)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('meta',jsonb_build_object('companyId',c,'recordId',r,'kind','photo','assetId',a,'mime',p.mime,'sha256',p.checksum,'size',octet_length(p.data)),'base64',encode(p.data,'base64'));
END $$;


ALTER FUNCTION auditar_sst.ronda_photo_get_v1(c uuid, r text, a uuid) OWNER TO neondb_owner;

--

-- Name: ronda_photo_put_v1(uuid, text, uuid, text, text, bytea); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.ronda_photo_put_v1(c uuid, r text, a uuid, m text, h text, b bytea) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE old auditar_sst.ronda_private_media_v1%ROWTYPE; used bigint;
BEGIN
 IF b IS NULL OR octet_length(b) NOT BETWEEN 4 AND 3145728 OR h IS NULL OR h<>encode(sha256(b),'hex') OR m IS NULL
 OR NOT ((m='image/jpeg' AND substring(b from 1 for 3)=decode('ffd8ff','hex') AND substring(b from octet_length(b)-1 for 2)=decode('ffd9','hex'))
 OR (m='image/png' AND substring(b from 1 for 8)=decode('89504e470d0a1a0a','hex'))) THEN RAISE EXCEPTION 'invalid photo' USING ERRCODE='22023'; END IF;
 IF NOT auditar_sst.ronda_photo_allowed_v1(c,r,a,m,h,octet_length(b)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
 IF NOT auditar_sst.ronda_photo_allowed_v1(c,r,a,m,h,octet_length(b)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 SELECT * INTO old FROM auditar_sst.ronda_private_media_v1 p WHERE p.company_id=c AND p.record_id=r AND p.asset_id=a;
 IF FOUND THEN
  IF old.mime=m AND old.checksum=h AND old.data=b THEN RETURN 'exists'; END IF;
  RAISE EXCEPTION 'immutable asset conflict' USING ERRCODE='23505';
 END IF;
 SELECT coalesce(sum(octet_length(p.data)),0) INTO used FROM auditar_sst.ronda_private_media_v1 p WHERE p.company_id=c;
 used:=used+(SELECT coalesce(sum(octet_length(p.data)),0) FROM auditar_sst.private_media_pilot_v1 p WHERE p.company_id=c);
 IF used+octet_length(b)>31457280 THEN RAISE EXCEPTION 'QA quota exceeded' USING ERRCODE='54000'; END IF;
 INSERT INTO auditar_sst.ronda_private_media_v1(company_id,record_id,asset_id,mime,checksum,data,created_by)
 VALUES(c,r,a,m,h,b,auditar_sst.actor_id());
 RETURN 'created';
END $$;


ALTER FUNCTION auditar_sst.ronda_photo_put_v1(c uuid, r text, a uuid, m text, h text, b bytea) OWNER TO neondb_owner;

--

-- Name: save_business_group(jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.save_business_group(p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); g uuid; n text:=btrim(coalesce(p->>'name','')); note_value text:=coalesce(p->>'notes','');
BEGIN IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR length(n) NOT BETWEEN 3 AND 150 OR length(note_value)>500 OR (p ? 'showCipa' AND jsonb_typeof(p->'showCipa') NOT IN ('boolean','null')) THEN RAISE EXCEPTION 'invalid group' USING ERRCODE='22023'; END IF;
IF coalesce(p->>'id','')='' THEN INSERT INTO auditar_sst.business_groups(name,notes,show_cipa) VALUES(n,note_value,coalesce((p->>'showCipa')::boolean,false)) RETURNING id INTO g;
ELSE UPDATE auditar_sst.business_groups SET name=n,notes=note_value,show_cipa=coalesce((p->>'showCipa')::boolean,show_cipa),updated_at=now() WHERE id=(p->>'id')::uuid AND active RETURNING id INTO g; IF NOT FOUND THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF; END IF;
RETURN jsonb_build_object('ok',true,'id',g); END $$;


ALTER FUNCTION auditar_sst.save_business_group(p jsonb) OWNER TO neondb_owner;

--

-- Name: save_business_unit(jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.save_business_unit(p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.require_global_admin(); g uuid; u uuid; co uuid; nm text:=btrim(coalesce(p->>'name','')); tax text:=regexp_replace(coalesce(p->>'cnpj',''),'[^0-9]','','g'); det jsonb; old auditar_sst.business_units%ROWTYPE; g_show boolean;
BEGIN
IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR length(nm) NOT BETWEEN 2 AND 150 OR tax !~ '^[0-9]{14}$' OR coalesce(p->>'groupId','')='' OR (p ? 'showCipa' AND jsonb_typeof(p->'showCipa') NOT IN ('boolean','null')) THEN RAISE EXCEPTION 'invalid unit' USING ERRCODE='22023'; END IF;
g:=(p->>'groupId')::uuid;
SELECT show_cipa INTO g_show FROM auditar_sst.business_groups WHERE id=g AND active FOR SHARE; IF NOT FOUND THEN RAISE EXCEPTION 'group not found' USING ERRCODE='P0002'; END IF;
IF coalesce(p->>'companyId','')<>'' THEN co:=(p->>'companyId')::uuid; IF NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=co AND active AND cnpj=tax) THEN RAISE EXCEPTION 'company mismatch' USING ERRCODE='23514'; END IF; END IF;
det:=jsonb_build_object('legalName',left(coalesce(p->>'legalName',''),180),'address',left(coalesce(p->>'address',''),240),'district',left(coalesce(p->>'district',''),90),'city',left(coalesce(nullif(p->>'city',''),'Teresina'),100),'state',upper(left(coalesce(nullif(p->>'state',''),'PI'),2)),'manager',left(coalesce(p->>'manager',''),140),'segment',left(coalesce(nullif(p->>'segment',''),'outro'),40));
IF coalesce(p->>'id','')='' THEN INSERT INTO auditar_sst.business_units(group_id,company_id,name,cnpj,details,show_cipa) VALUES(g,co,nm,tax,det,coalesce((p->>'showCipa')::boolean,g_show)) RETURNING id INTO u;
ELSE SELECT * INTO old FROM auditar_sst.business_units WHERE id=(p->>'id')::uuid AND active FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'unit not found' USING ERRCODE='P0002'; END IF; IF old.group_id<>g THEN RAISE EXCEPTION 'cannot move unit' USING ERRCODE='23514'; END IF; UPDATE auditar_sst.business_units SET company_id=co,name=nm,cnpj=tax,details=det,show_cipa=coalesce((p->>'showCipa')::boolean,old.show_cipa),updated_at=now() WHERE id=old.id RETURNING id INTO u; END IF;
RETURN jsonb_build_object('ok',true,'id',u); END $_$;


ALTER FUNCTION auditar_sst.save_business_unit(p jsonb) OWNER TO neondb_owner;

--

-- Name: staff_access(uuid, uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.staff_access(a uuid, c uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$ SELECT EXISTS(SELECT 1 FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id JOIN auditar_sst.companies co ON co.id=c AND co.active WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico') AND (l.all_companies OR EXISTS(SELECT 1 FROM auditar_sst.memberships m WHERE m.identity_id=a AND m.company_id=c AND m.active))) $$;


ALTER FUNCTION auditar_sst.staff_access(a uuid, c uuid) OWNER TO neondb_owner;

--

-- Name: submit_correction(uuid, uuid, text, uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.submit_correction(p_company uuid, p_finding uuid, p_description text, p_operation uuid, p_hash text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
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
END $_$;


ALTER FUNCTION auditar_sst.submit_correction(p_company uuid, p_finding uuid, p_description text, p_operation uuid, p_hash text) OWNER TO neondb_owner;

--

-- Name: technician_supervision(integer, integer); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.technician_supervision(p_days integer, p_limit integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE a uuid:=auditar_sst.require_global_admin(); techs jsonb; events jsonb; recent_count bigint;
BEGIN
IF p_days IS NULL OR p_days NOT BETWEEN 1 AND 90 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 200 THEN RAISE EXCEPTION 'invalid filters' USING ERRCODE='22023'; END IF;
WITH t AS (SELECT i.id,i.display_name,i.active,n.email FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id LEFT JOIN neon_auth."user" n ON n.id::text=i.auth_subject WHERE l.legacy_role='tecnico'), stats AS (SELECT t.*, max(d.updated_at) AS last_at,coalesce(to_jsonb(array_agg(DISTINCT d.source_platform) FILTER(WHERE d.source_platform IS NOT NULL)),'[]') AS platforms,count(*) FILTER(WHERE d.table_name='inspections' AND NOT d.deleted AND d.updated_at>=now()-make_interval(days=>p_days)) AS inspections,count(*) FILTER(WHERE d.table_name='non_conformities' AND NOT d.deleted AND d.updated_at>=now()-make_interval(days=>p_days)) AS ncs,count(*) FILTER(WHERE d.table_name='action_plans' AND NOT d.deleted AND d.updated_at>=now()-make_interval(days=>p_days)) AS actions,count(*) FILTER(WHERE d.table_name IN ('evidence_photos','completion_photos') AND NOT d.deleted AND d.updated_at>=now()-make_interval(days=>p_days)) AS photos,count(*) FILTER(WHERE d.table_name NOT IN ('inspections','non_conformities','action_plans','evidence_photos','completion_photos') AND NOT d.deleted AND d.updated_at>=now()-make_interval(days=>p_days)) AS other FROM t LEFT JOIN auditar_sst.device_records d ON d.updated_by=t.id GROUP BY t.id,t.display_name,t.active,t.email)
SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'name',display_name,'email',coalesce(email,''),'active',active,'lastSeenAt',coalesce(last_at::text,''),'lastLoginAt','','lastActivityAt',coalesce(last_at::text,''),'minutesSinceActivity',CASE WHEN last_at IS NOT NULL THEN greatest(0,floor(extract(epoch FROM now()-last_at)/60)) END,'status',CASE WHEN NOT active THEN 'Conta inativa' WHEN last_at>=now()-interval '15 minutes' THEN 'Ativo recentemente' WHEN last_at IS NULL THEN 'Sem registro' ELSE 'Ausente' END,'platforms',platforms,'productivity',jsonb_build_object('inspections',inspections,'nonConformities',ncs,'actionPlans',actions,'photos',photos,'other',other)) ORDER BY last_at DESC NULLS LAST,id),'[]'),count(*) FILTER(WHERE active AND last_at>=now()-interval '15 minutes') INTO techs,recent_count FROM stats;
SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.at DESC,x."userId"),'[]') INTO events FROM (SELECT d.updated_at at,d.updated_by "userId",i.display_name "userName",CASE WHEN d.deleted THEN 'record_delete' ELSE 'record_sync' END action,d.table_name "entityType",d.company_id "companyId",d.source_platform platform FROM auditar_sst.device_records d JOIN auditar_sst.identities i ON i.id=d.updated_by JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id AND l.legacy_role='tecnico' WHERE d.updated_at>=now()-make_interval(days=>p_days) ORDER BY d.updated_at DESC,d.updated_by LIMIT p_limit)x;
RETURN jsonb_build_object('ok',true,'generatedAt',now(),'technicians',techs,'events',events,'summary',jsonb_build_object('technicians',jsonb_array_length(techs),'recent',recent_count),'info','Última gravação sincronizada, não presença online. Contagem de registros atuais pela última edição; não representa serviços concluídos nem histórico completo.'); END $$;


ALTER FUNCTION auditar_sst.technician_supervision(p_days integer, p_limit integer) OWNER TO neondb_owner;

--

-- Name: treatment_email_preferences(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.treatment_email_preferences(c uuid, p jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); r text:=auditar_sst.treatment_role(c,'GERAL'); pref auditar_sst.treatment_notification_preferences%ROWTYPE; addr text; verified boolean; k text;
BEGIN
SELECT n.email,n."emailVerified" INTO addr,verified FROM neon_auth."user" n JOIN auditar_sst.identities i ON i.auth_subject=n.id::text WHERE i.id=a;
IF p IS NOT NULL THEN
IF jsonb_typeof(p)<>'object' THEN RAISE EXCEPTION 'invalid preferences' USING ERRCODE='22023'; END IF;
FOREACH k IN ARRAY ARRAY['enabled','correcoes','apoio','respostas','validacoes'] LOOP IF jsonb_typeof(p->k) IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'invalid preferences' USING ERRCODE='22023'; END IF; END LOOP;
IF (p->>'enabled')::boolean AND (verified IS DISTINCT FROM true OR addr IS NULL OR addr !~ '^[^@[:space:]]+@[^@[:space:]]+\.[A-Za-z]{2,}$' OR addr ~* '\.local$') THEN RETURN jsonb_build_object('ok',false,'code','EMAIL_NOT_REGISTERED','message','Confirme um e-mail válido antes de ativar os avisos.'); END IF;
INSERT INTO auditar_sst.treatment_notification_preferences(company_id,identity_id,enabled,correcoes,apoio,respostas,validacoes) VALUES(c,a,(p->>'enabled')::boolean,r<>'cliente' AND (p->>'correcoes')::boolean,r<>'cliente' AND (p->>'apoio')::boolean,r='cliente' AND (p->>'respostas')::boolean,r='cliente' AND (p->>'validacoes')::boolean) ON CONFLICT(company_id,identity_id) DO UPDATE SET enabled=excluded.enabled,correcoes=excluded.correcoes,apoio=excluded.apoio,respostas=excluded.respostas,validacoes=excluded.validacoes,updated_at=now();
END IF;
SELECT * INTO pref FROM auditar_sst.treatment_notification_preferences WHERE company_id=c AND identity_id=a;
RETURN jsonb_build_object('ok',true,'email',coalesce(addr,''),'enabled',coalesce(pref.enabled,false),'correcoes',coalesce(pref.correcoes,false),'apoio',coalesce(pref.apoio,false),'respostas',coalesce(pref.respostas,false),'validacoes',coalesce(pref.validacoes,false),'deliveryConfigured',false); END $_$;


ALTER FUNCTION auditar_sst.treatment_email_preferences(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: treatment_list(uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.treatment_list(c uuid, t text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE r text:=auditar_sst.treatment_role(c,t); n bigint; result jsonb;
BEGIN
SELECT count(*) INTO n FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t;
SELECT coalesce(jsonb_agg(x.event||jsonb_build_object('id','treat_'||x.request_id,'at',x.created_at,'author',x.author,'role',x.actor_role) ORDER BY x.created_at,x.request_id),'[]') INTO result FROM (SELECT * FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t ORDER BY created_at DESC,request_id DESC LIMIT 150)x;
RETURN jsonb_build_object('ok',true,'companyId',c,'topicId',t,'events',result,'total',n,'hasEarlier',n>150,'sourcePreserved',true); END $$;


ALTER FUNCTION auditar_sst.treatment_list(c uuid, t text) OWNER TO neondb_owner;

--

-- Name: treatment_post(uuid, text, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.treatment_post(c uuid, t text, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE r text:=auditar_sst.treatment_role(c,t); a uuid:=auditar_sst.actor_id(); typ text:=coalesce(p->>'type','mensagem'); msg text:=btrim(coalesce(p->>'message','')); resp text:=btrim(coalesce(p->>'responsible','')); due text:=coalesce(p->>'dueDate',''); dec text:=coalesce(p->>'decision',''); act text:=coalesce(p->>'actionId',''); ver text:=coalesce(p->>'verificationMethod',''); req text:=coalesce(p->>'requestId',''); e jsonb; old auditar_sst.treatment_events%ROWTYPE; stamp timestamptz;
BEGIN
IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR req !~ '^[A-Za-z0-9_-]{8,100}$' OR length(msg) NOT BETWEEN 1 AND 1600 OR length(resp)>120 OR length(dec)>80 OR length(act)>120 OR length(ver)>80 OR (due<>'' AND due !~ '^\d{4}-\d{2}-\d{2}$') THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
IF due<>'' THEN PERFORM due::date; END IF;
IF r='cliente' THEN
 IF typ NOT IN ('mensagem','esclarecimento','proposta_prazo','pedido_apoio','informar_correcao') OR resp<>'' OR dec<>'' OR act<>'' OR ver<>'' OR (typ<>'proposta_prazo' AND due<>'') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
ELSIF typ NOT IN ('mensagem','resposta_tecnica','solicitar_verificacao','revisao_tecnica','encaminhamento','reuniao','eficacia_confirmada','vinculo_acao') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF (typ='pedido_apoio' AND t<>'GERAL') OR (typ='informar_correcao' AND t='GERAL') OR (typ='vinculo_acao' AND act='') OR (act<>'' AND (typ<>'vinculo_acao' OR act !~ '^[A-Za-z0-9_-]+$')) OR (ver<>'' AND typ<>'eficacia_confirmada') OR (typ='eficacia_confirmada' AND (ver NOT IN ('vistoria_in_loco','teste_funcional','evidencia_analisada','documental') OR length(msg)<40)) THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
IF act<>'' AND NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='action_plans' AND record_id=act AND NOT deleted) THEN RAISE EXCEPTION 'invalid action' USING ERRCODE='22023'; END IF;
e:=jsonb_build_object('type',typ,'message',msg,'responsible',resp,'dueDate',due,'decision',dec,'actionId',act,'verificationMethod',ver);
PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
SELECT * INTO old FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t AND request_id=req;
IF FOUND THEN IF old.actor_id=a AND old.event=e THEN RETURN jsonb_build_object('ok',true,'id','treat_'||req,'duplicate',true); END IF; RAISE EXCEPTION 'request collision' USING ERRCODE='23505'; END IF;
IF (SELECT count(*) FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t)>=1500 THEN RAISE EXCEPTION 'topic limit' USING ERRCODE='23514'; END IF;
INSERT INTO auditar_sst.treatment_events(company_id,topic_id,request_id,actor_id,actor_role,author,event,created_at) SELECT c,t,req,a,r,left(display_name,120),e, greatest(clock_timestamp(),coalesce((SELECT max(created_at)+interval '1 microsecond' FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t),'-infinity'::timestamptz)) FROM auditar_sst.identities WHERE id=a RETURNING created_at INTO stamp;
RETURN jsonb_build_object('ok',true,'id','treat_'||req,'at',stamp); END $_$;


ALTER FUNCTION auditar_sst.treatment_post(c uuid, t text, p jsonb) OWNER TO neondb_owner;

--

-- Name: treatment_role(uuid, text); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.treatment_role(c uuid, t text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE l auditar_sst.legacy_user_access%ROWTYPE;
BEGIN
SELECT * INTO l FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND legacy_active;
IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM auditar_sst.companies WHERE id=c AND active) OR NOT (l.all_companies AND l.legacy_role IN ('admin','tecnico') OR EXISTS(SELECT 1 FROM auditar_sst.memberships WHERE company_id=c AND identity_id=l.identity_id AND active)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF l.legacy_role='cliente' AND (l.permissions->'tratativas' IS DISTINCT FROM 'true'::jsonb OR (t<>'GERAL' AND l.permissions->'naoConformidades' IS DISTINCT FROM 'true'::jsonb)) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF t IS NULL OR (t<>'GERAL' AND NOT EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND f.id::text=t AND f.status<>'archived' AND i.status='published')) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
RETURN l.legacy_role; END $$;


ALTER FUNCTION auditar_sst.treatment_role(c uuid, t text) OWNER TO neondb_owner;

--

-- Name: treatment_topics(uuid); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.treatment_topics(c uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $$
DECLARE r text:=auditar_sst.treatment_role(c,'GERAL'); result jsonb:='[]';
BEGIN
IF r<>'cliente' OR EXISTS(SELECT 1 FROM auditar_sst.legacy_user_access WHERE identity_id=auditar_sst.actor_id() AND permissions->'naoConformidades'='true'::jsonb) THEN
SELECT coalesce(jsonb_agg(x),'[]') INTO result FROM (SELECT f.id,f.title,'' AS sector FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id WHERE f.company_id=c AND f.status<>'archived' AND i.status='published' ORDER BY f.updated_at DESC,f.id LIMIT 250)x;
END IF;
RETURN jsonb_build_object('ok',true,'topics',jsonb_build_array(jsonb_build_object('id','GERAL','title','Comunicação geral'))||result); END $$;


ALTER FUNCTION auditar_sst.treatment_topics(c uuid) OWNER TO neondb_owner;

--

-- Name: worksite_followup_operate(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.worksite_followup_operate(c uuid, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); mode text:=coalesce(p->>'mode','read'); w auditar_sst.worksite_followup%ROWTYPE; base bigint; rec jsonb:=p->'record'; result jsonb;
BEGIN
IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
IF mode NOT IN ('read','save') THEN RAISE EXCEPTION 'invalid mode' USING ERRCODE='22023'; END IF;
IF mode='save' THEN PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE; END IF;
SELECT * INTO w FROM auditar_sst.worksite_followup WHERE company_id=c;
result:=jsonb_build_object('ok',true,'companyId',c,'version',coalesce(w.revision,0),'record',w.record,'updatedAt',coalesce(w.updated_at::text,''),'updatedBy',coalesce(w.updated_by::text,''));
IF mode='read' THEN RETURN result; END IF;
IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' OR jsonb_typeof(rec) IS DISTINCT FROM 'object' OR octet_length(rec::text)>84000 OR coalesce(rec->>'phase','') NOT IN ('Planejamento','Fundação','Estrutura','Alvenaria','Instalações','Acabamento','Entrega','Outros') OR coalesce(rec->>'status','') NOT IN ('Não iniciada','Em andamento','Pausada','Concluída') OR coalesce(rec->>'progress','') !~ '^[0-9]{1,3}$' OR (rec->>'progress')::int>100 OR jsonb_typeof(rec->'log') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
IF jsonb_array_length(rec->'log')>80 THEN RAISE EXCEPTION 'invalid log' USING ERRCODE='22023'; END IF;
base:=(p->>'baseVersion')::bigint;
IF base<>coalesce(w.revision,0) THEN RETURN result||jsonb_build_object('ok',false,'code','WORKSITE_CONFLICT','message','A obra mudou em outro aparelho. Dados locais preservados.'); END IF;
INSERT INTO auditar_sst.worksite_followup(company_id,revision,record,updated_by) VALUES(c,base+1,rec,a) ON CONFLICT(company_id) DO UPDATE SET revision=excluded.revision,record=excluded.record,updated_by=excluded.updated_by,updated_at=now() RETURNING * INTO w;
RETURN jsonb_build_object('ok',true,'companyId',c,'version',w.revision,'record',w.record,'updatedAt',w.updated_at,'updatedBy',w.updated_by); END $_$;


ALTER FUNCTION auditar_sst.worksite_followup_operate(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: worksite_multi_v1(uuid, jsonb); Type: FUNCTION; Schema: auditar_sst; Owner: neondb_owner
--

CREATE FUNCTION auditar_sst.worksite_multi_v1(c uuid, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog', 'auditar_sst'
    AS $_$
DECLARE a uuid:=auditar_sst.actor_id(); mode text:=p->>'mode'; w text:=p->>'worksiteId'; rec jsonb:=p->'record'; old auditar_sst.worksite_followup_multi_v1%ROWTYPE; base bigint; result jsonb; lim int; cursor_id text;
BEGIN
 IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode='list' THEN
  IF coalesce(p->>'limit','50') !~ '^[0-9]{1,3}$' OR coalesce(p->>'after','') !~ '^[A-Za-z0-9_-]{0,120}$' THEN RAISE EXCEPTION 'invalid pagination' USING ERRCODE='22023'; END IF;
  lim:=coalesce((p->>'limit')::int,50);cursor_id:=coalesce(p->>'after','');
  IF lim NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'invalid limit' USING ERRCODE='22023'; END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x."worksiteId" COLLATE "C"),'[]') INTO result FROM
   (SELECT d.record_id AS "worksiteId",d.payload->>'name' AS name,coalesce(f.revision,0) AS version,
     f.record->>'phase' AS phase,f.record->>'status' AS status,f.record->'progress' AS progress
    FROM auditar_sst.device_records d LEFT JOIN auditar_sst.worksite_followup_multi_v1 f ON f.company_id=d.company_id AND f.worksite_id=d.record_id
    WHERE d.company_id=c AND d.table_name='worksites' AND NOT d.deleted AND d.record_id ~ '^[A-Za-z0-9_-]{1,120}$'
      AND d.record_id COLLATE "C">cursor_id COLLATE "C" ORDER BY d.record_id COLLATE "C" LIMIT lim+1)x;
  RETURN jsonb_build_object('ok',true,'companyId',c,'items',CASE WHEN jsonb_array_length(result)>lim THEN result-lim ELSE result END,
   'nextCursor',CASE WHEN jsonb_array_length(result)>lim THEN result->(lim-1)->>'worksiteId' ELSE NULL END,
   'legacyPreserved',true);
 END IF;
 IF mode IS NULL OR mode NOT IN ('read','save') OR w IS NULL OR w !~ '^[A-Za-z0-9_-]{1,120}$' THEN RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023'; END IF;
 IF mode='save' THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM auditar_sst.device_records WHERE company_id=c AND table_name='worksites' AND record_id=w AND NOT deleted) THEN RAISE EXCEPTION 'not found' USING ERRCODE='P0002'; END IF;
 SELECT * INTO old FROM auditar_sst.worksite_followup_multi_v1 WHERE company_id=c AND worksite_id=w;
 result:=jsonb_build_object('ok',true,'companyId',c,'worksiteId',w,'version',coalesce(old.revision,0),'record',old.record,'updatedAt',old.updated_at);
 IF mode='read' THEN RETURN result; END IF;
 IF coalesce(p->>'baseVersion','') !~ '^[0-9]{1,16}$' OR jsonb_typeof(rec) IS DISTINCT FROM 'object' OR octet_length(rec::text)>84000
 OR coalesce(rec->>'phase','') NOT IN ('Planejamento','Fundação','Estrutura','Alvenaria','Instalações','Acabamento','Entrega','Outros')
 OR coalesce(rec->>'status','') NOT IN ('Não iniciada','Em andamento','Pausada','Concluída')
 OR coalesce(rec->>'progress','') !~ '^[0-9]{1,3}$' OR (rec->>'progress')::int>100
 OR jsonb_typeof(rec->'log') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(rec->'log')>80 THEN RAISE EXCEPTION 'invalid log' USING ERRCODE='22023'; END IF;
 base:=(p->>'baseVersion')::bigint;
 IF base<>coalesce(old.revision,0) THEN RETURN result||jsonb_build_object('ok',false,'code','WORKSITE_CONFLICT'); END IF;
 INSERT INTO auditar_sst.worksite_followup_multi_v1(company_id,worksite_id,revision,record,updated_by) VALUES(c,w,base+1,rec,a)
 ON CONFLICT(company_id,worksite_id) DO UPDATE SET revision=excluded.revision,record=excluded.record,updated_by=excluded.updated_by,updated_at=now() RETURNING * INTO old;
 RETURN jsonb_build_object('ok',true,'companyId',c,'worksiteId',w,'version',old.revision,'record',old.record,'updatedAt',old.updated_at);
END $_$;


ALTER FUNCTION auditar_sst.worksite_multi_v1(c uuid, p jsonb) OWNER TO neondb_owner;

--

-- Name: admin_auth_rebind_audit_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.admin_auth_rebind_audit_v1 (
    identity_id uuid NOT NULL,
    previous_subject text NOT NULL,
    new_subject text NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT admin_auth_rebind_audit_v1_check CHECK ((previous_subject <> new_subject))
);


ALTER TABLE auditar_sst.admin_auth_rebind_audit_v1 OWNER TO neondb_owner;

--

-- Name: audit_events; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.audit_events (
    id bigint NOT NULL,
    company_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    event_type text NOT NULL,
    entity_type text NOT NULL,
    entity_id uuid NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.audit_events OWNER TO neondb_owner;

--

-- Name: audit_events_id_seq; Type: SEQUENCE; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.audit_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME auditar_sst.audit_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--

-- Name: business_groups; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.business_groups (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    notes text DEFAULT ''::text NOT NULL,
    show_cipa boolean DEFAULT false NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT business_groups_name_check CHECK (((length(btrim(name)) >= 3) AND (length(btrim(name)) <= 150))),
    CONSTRAINT business_groups_notes_check CHECK ((length(notes) <= 500))
);


ALTER TABLE auditar_sst.business_groups OWNER TO neondb_owner;

--

-- Name: business_units; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.business_units (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    group_id uuid NOT NULL,
    company_id uuid,
    name text NOT NULL,
    cnpj text NOT NULL,
    details jsonb DEFAULT '{}'::jsonb NOT NULL,
    show_cipa boolean DEFAULT false NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT business_units_cnpj_check CHECK ((cnpj ~ '^[0-9]{14}$'::text)),
    CONSTRAINT business_units_name_check CHECK (((length(btrim(name)) >= 2) AND (length(btrim(name)) <= 150)))
);


ALTER TABLE auditar_sst.business_units OWNER TO neondb_owner;

--

-- Name: cipa_attendance_audit_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_attendance_audit_v1 (
    id bigint NOT NULL,
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    event_type text NOT NULL,
    metadata jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_attendance_audit_v1_event_type_check CHECK ((event_type = ANY (ARRAY['cipa_attendance_checked'::text, 'cipa_meeting_confirmed_by_member'::text, 'cipa_attendance_validator_assigned'::text])))
);


ALTER TABLE auditar_sst.cipa_attendance_audit_v1 OWNER TO neondb_owner;

--

-- Name: cipa_attendance_audit_v1_id_seq; Type: SEQUENCE; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_attendance_audit_v1 ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME auditar_sst.cipa_attendance_audit_v1_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--

-- Name: cipa_attendance_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_attendance_v1 (
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    member_id uuid NOT NULL,
    member_name text NOT NULL,
    member_role text NOT NULL,
    status text NOT NULL,
    participation text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    revision bigint NOT NULL,
    checked_by uuid NOT NULL,
    checked_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_attendance_v1_check CHECK ((((status = 'present'::text) AND (participation <> 'none'::text)) OR ((status <> 'present'::text) AND (participation = 'none'::text)))),
    CONSTRAINT cipa_attendance_v1_check1 CHECK (((status <> 'justified'::text) OR (length(btrim(note)) > 0))),
    CONSTRAINT cipa_attendance_v1_note_check CHECK ((length(note) <= 1000)),
    CONSTRAINT cipa_attendance_v1_participation_check CHECK ((participation = ANY (ARRAY['in_person'::text, 'online'::text, 'none'::text]))),
    CONSTRAINT cipa_attendance_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT cipa_attendance_v1_status_check CHECK ((status = ANY (ARRAY['present'::text, 'absent'::text, 'justified'::text])))
);


ALTER TABLE auditar_sst.cipa_attendance_v1 OWNER TO neondb_owner;

--

-- Name: cipa_attendance_validators_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_attendance_validators_v1 (
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    member_id uuid NOT NULL,
    revision bigint NOT NULL,
    assigned_by uuid NOT NULL,
    assigned_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_attendance_validators_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint)))
);


ALTER TABLE auditar_sst.cipa_attendance_validators_v1 OWNER TO neondb_owner;

--

-- Name: cipa_ballot_candidates; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_ballot_candidates (
    election_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    role text,
    sector text,
    CONSTRAINT cipa_ballot_candidates_name_check CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 200)))
);


ALTER TABLE auditar_sst.cipa_ballot_candidates OWNER TO neondb_owner;

--

-- Name: cipa_ballot_elections; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_ballot_elections (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    title text NOT NULL,
    status text DEFAULT 'draft'::text NOT NULL,
    opens_at timestamp with time zone NOT NULL,
    closes_at timestamp with time zone NOT NULL,
    CONSTRAINT cipa_ballot_elections_check CHECK ((closes_at > opens_at)),
    CONSTRAINT cipa_ballot_elections_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'open'::text, 'closed'::text]))),
    CONSTRAINT cipa_ballot_elections_title_check CHECK (((length(btrim(title)) >= 1) AND (length(btrim(title)) <= 200)))
);


ALTER TABLE auditar_sst.cipa_ballot_elections OWNER TO neondb_owner;

--

-- Name: cipa_ballot_voters; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_ballot_voters (
    election_id uuid NOT NULL,
    credential_hash text NOT NULL,
    identity_hash text NOT NULL,
    used boolean DEFAULT false NOT NULL,
    CONSTRAINT cipa_ballot_voters_credential_hash_check CHECK ((credential_hash ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT cipa_ballot_voters_identity_hash_check CHECK ((identity_hash ~ '^[a-f0-9]{64}$'::text))
);


ALTER TABLE auditar_sst.cipa_ballot_voters OWNER TO neondb_owner;

--

-- Name: cipa_ballot_votes; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_ballot_votes (
    election_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    candidate_id uuid NOT NULL
);


ALTER TABLE auditar_sst.cipa_ballot_votes OWNER TO neondb_owner;

--

-- Name: cipa_correction_photos_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_correction_photos_v1 (
    company_id uuid NOT NULL,
    report_id uuid NOT NULL,
    phase text NOT NULL,
    mime text NOT NULL,
    data bytea NOT NULL,
    sha256 text NOT NULL,
    uploaded_by uuid NOT NULL,
    uploaded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_correction_photos_v1_check CHECK (((sha256 ~ '^[a-f0-9]{64}$'::text) AND (sha256 = encode(sha256(data), 'hex'::text)))),
    CONSTRAINT cipa_correction_photos_v1_data_check CHECK (((octet_length(data) >= 16) AND (octet_length(data) <= 1048576))),
    CONSTRAINT cipa_correction_photos_v1_mime_check CHECK ((mime = ANY (ARRAY['image/jpeg'::text, 'image/png'::text]))),
    CONSTRAINT cipa_correction_photos_v1_phase_check CHECK ((phase = ANY (ARRAY['before'::text, 'after'::text])))
);


ALTER TABLE auditar_sst.cipa_correction_photos_v1 OWNER TO neondb_owner;

--

-- Name: cipa_correction_reports_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_correction_reports_v1 (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    observation_id uuid NOT NULL,
    review_id uuid NOT NULL,
    member_id uuid NOT NULL,
    before_note text NOT NULL,
    after_note text NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_correction_reports_v1_after_note_check CHECK (((length(btrim(after_note)) >= 8) AND (length(btrim(after_note)) <= 1600))),
    CONSTRAINT cipa_correction_reports_v1_before_note_check CHECK (((length(btrim(before_note)) >= 8) AND (length(btrim(before_note)) <= 1600)))
);


ALTER TABLE auditar_sst.cipa_correction_reports_v1 OWNER TO neondb_owner;

--

-- Name: cipa_inspection_schedule_events_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_inspection_schedule_events_v1 (
    company_id uuid NOT NULL,
    schedule_id uuid NOT NULL,
    revision bigint NOT NULL,
    actor_id uuid NOT NULL,
    snapshot jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.cipa_inspection_schedule_events_v1 OWNER TO neondb_owner;

--

-- Name: cipa_inspection_schedules_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_inspection_schedules_v1 (
    company_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    id uuid NOT NULL,
    member_id uuid NOT NULL,
    sector text NOT NULL,
    due_on date NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    status text NOT NULL,
    observation_id uuid,
    revision bigint NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_inspection_schedules_v1_check CHECK (((status = 'submitted'::text) = (observation_id IS NOT NULL))),
    CONSTRAINT cipa_inspection_schedules_v1_note_check CHECK ((length(note) <= 180)),
    CONSTRAINT cipa_inspection_schedules_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT cipa_inspection_schedules_v1_sector_check CHECK ((sector = ANY (ARRAY['Panificação'::text, 'Cerâmica'::text, 'Construção civil'::text, 'Laticínios'::text, 'Logística e depósitos'::text, 'Limpeza urbana'::text, 'Comércio e escritórios'::text, 'Organização e circulação'::text, 'Máquinas e equipamentos'::text, 'Incêndio e emergência'::text, 'Ambiente e proteção'::text]))),
    CONSTRAINT cipa_inspection_schedules_v1_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'submitted'::text, 'cancelled'::text])))
);


ALTER TABLE auditar_sst.cipa_inspection_schedules_v1 OWNER TO neondb_owner;

--

-- Name: cipa_mandates_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_mandates_v1 (
    company_id uuid NOT NULL,
    id uuid NOT NULL,
    establishment_key text NOT NULL,
    title text NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    status text NOT NULL,
    election_id uuid,
    notes text DEFAULT ''::text NOT NULL,
    revision bigint NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_mandates_v1_check CHECK ((ends_on >= starts_on)),
    CONSTRAINT cipa_mandates_v1_establishment_key_check CHECK (((length(establishment_key) >= 1) AND (length(establishment_key) <= 120))),
    CONSTRAINT cipa_mandates_v1_notes_check CHECK ((length(notes) <= 4000)),
    CONSTRAINT cipa_mandates_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT cipa_mandates_v1_status_check CHECK ((status = ANY (ARRAY['planned'::text, 'active'::text, 'ended'::text]))),
    CONSTRAINT cipa_mandates_v1_title_check CHECK (((length(title) >= 1) AND (length(title) <= 300)))
);


ALTER TABLE auditar_sst.cipa_mandates_v1 OWNER TO neondb_owner;

--

-- Name: cipa_meetings_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_meetings_v1 (
    company_id uuid NOT NULL,
    id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    title text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    kind text NOT NULL,
    format text NOT NULL,
    location text DEFAULT ''::text NOT NULL,
    meet_url text DEFAULT ''::text NOT NULL,
    agenda text DEFAULT ''::text NOT NULL,
    status text NOT NULL,
    revision bigint NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_meetings_v1_check CHECK ((ends_at > starts_at)),
    CONSTRAINT cipa_meetings_v1_format_check CHECK ((format = ANY (ARRAY['in_person'::text, 'online'::text, 'hybrid'::text]))),
    CONSTRAINT cipa_meetings_v1_kind_check CHECK ((kind = ANY (ARRAY['ordinary'::text, 'extraordinary'::text]))),
    CONSTRAINT cipa_meetings_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT cipa_meetings_v1_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'held'::text, 'cancelled'::text]))),
    CONSTRAINT cipa_meetings_v1_title_check CHECK (((length(title) >= 1) AND (length(title) <= 300)))
);


ALTER TABLE auditar_sst.cipa_meetings_v1 OWNER TO neondb_owner;

--

-- Name: cipa_member_observations; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_member_observations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    member_id uuid NOT NULL,
    request_id uuid NOT NULL,
    location text NOT NULL,
    detail text NOT NULL,
    status text DEFAULT 'Recebido'::text NOT NULL,
    feedback text,
    review_id uuid,
    feedback_read boolean DEFAULT false NOT NULL,
    reviewed_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_member_observations_detail_check CHECK (((length(detail) >= 8) AND (length(detail) <= 1200))),
    CONSTRAINT cipa_member_observations_location_check CHECK (((length(location) >= 2) AND (length(location) <= 120))),
    CONSTRAINT cipa_member_observations_status_check CHECK ((status = ANY (ARRAY['Recebido'::text, 'Em análise'::text, 'Orientado'::text, 'Validado'::text])))
);


ALTER TABLE auditar_sst.cipa_member_observations OWNER TO neondb_owner;

--

-- Name: cipa_member_profile_events_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_member_profile_events_v1 (
    company_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    member_id uuid NOT NULL,
    revision bigint NOT NULL,
    actor_id uuid NOT NULL,
    snapshot jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.cipa_member_profile_events_v1 OWNER TO neondb_owner;

--

-- Name: cipa_member_profiles_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_member_profiles_v1 (
    company_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    member_id uuid NOT NULL,
    worker_id text NOT NULL,
    representation text NOT NULL,
    job_title text DEFAULT ''::text NOT NULL,
    revision bigint NOT NULL,
    confirmed_by uuid NOT NULL,
    confirmed_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_member_profiles_v1_job_title_check CHECK ((length(job_title) <= 160)),
    CONSTRAINT cipa_member_profiles_v1_representation_check CHECK ((representation = ANY (ARRAY['Empregador'::text, 'Empregados'::text, 'Designado'::text]))),
    CONSTRAINT cipa_member_profiles_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT cipa_member_profiles_v1_worker_id_check CHECK (((length(worker_id) >= 1) AND (length(worker_id) <= 200)))
);


ALTER TABLE auditar_sst.cipa_member_profiles_v1 OWNER TO neondb_owner;

--

-- Name: cipa_minutes_receipts_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_minutes_receipts_v1 (
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    minutes_revision bigint NOT NULL,
    member_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    document_fingerprint text NOT NULL,
    acknowledged_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_minutes_receipts_v1_document_fingerprint_check CHECK ((document_fingerprint ~ '^[a-f0-9]{64}$'::text))
);


ALTER TABLE auditar_sst.cipa_minutes_receipts_v1 OWNER TO neondb_owner;

--

-- Name: cipa_minutes_share_events_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_minutes_share_events_v1 (
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    revision bigint NOT NULL,
    minutes_revision bigint NOT NULL,
    shared boolean NOT NULL,
    actor_id uuid NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.cipa_minutes_share_events_v1 OWNER TO neondb_owner;

--

-- Name: cipa_minutes_shares_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_minutes_shares_v1 (
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    minutes_revision bigint NOT NULL,
    revision bigint NOT NULL,
    shared boolean NOT NULL,
    changed_by uuid NOT NULL,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_minutes_shares_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint)))
);


ALTER TABLE auditar_sst.cipa_minutes_shares_v1 OWNER TO neondb_owner;

--

-- Name: cipa_minutes_signatures_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_minutes_signatures_v1 (
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    minutes_revision bigint NOT NULL,
    member_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    signer_name text NOT NULL,
    document_fingerprint text NOT NULL,
    declaration_version text NOT NULL,
    signed_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_minutes_signatures_v1_declaration_version_check CHECK ((declaration_version = 'cipa-minutes-agreement-v1'::text)),
    CONSTRAINT cipa_minutes_signatures_v1_document_fingerprint_check CHECK ((document_fingerprint ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT cipa_minutes_signatures_v1_signer_name_check CHECK (((length(btrim(signer_name)) >= 1) AND (length(btrim(signer_name)) <= 300)))
);


ALTER TABLE auditar_sst.cipa_minutes_signatures_v1 OWNER TO neondb_owner;

--

-- Name: cipa_minutes_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_minutes_v1 (
    company_id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    revision bigint NOT NULL,
    content text NOT NULL,
    status text NOT NULL,
    attendance_snapshot jsonb,
    attendance_fingerprint text,
    author_id uuid NOT NULL,
    author_name text NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_minutes_v1_check CHECK ((((status = 'draft'::text) AND (attendance_snapshot IS NULL) AND (attendance_fingerprint IS NULL)) OR ((status = 'validated'::text) AND (attendance_snapshot IS NOT NULL) AND (attendance_fingerprint ~ '^[a-f0-9]{64}$'::text)))),
    CONSTRAINT cipa_minutes_v1_content_check CHECK (((length(btrim(content)) >= 1) AND (length(btrim(content)) <= 20000))),
    CONSTRAINT cipa_minutes_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT cipa_minutes_v1_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'validated'::text])))
);


ALTER TABLE auditar_sst.cipa_minutes_v1 OWNER TO neondb_owner;

--

-- Name: cipa_profile_photos_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_profile_photos_v1 (
    company_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    member_id uuid NOT NULL,
    revision bigint NOT NULL,
    data bytea,
    sha256 text,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_profile_photos_v1_check CHECK ((((data IS NULL) AND (sha256 IS NULL)) OR ((data IS NOT NULL) AND ((octet_length(data) >= 16) AND (octet_length(data) <= 262144)) AND (sha256 IS NOT NULL) AND (sha256 = encode(sha256(data), 'hex'::text))))),
    CONSTRAINT cipa_profile_photos_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint)))
);


ALTER TABLE auditar_sst.cipa_profile_photos_v1 OWNER TO neondb_owner;

--

-- Name: cipa_recommendation_history_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_recommendation_history_v1 (
    company_id uuid NOT NULL,
    observation_id uuid NOT NULL,
    review_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    status text NOT NULL,
    feedback text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_recommendation_history_v1_status_check CHECK ((status = ANY (ARRAY['Em análise'::text, 'Orientado'::text, 'Validado'::text])))
);


ALTER TABLE auditar_sst.cipa_recommendation_history_v1 OWNER TO neondb_owner;

--

-- Name: cipa_work_action_events_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_work_action_events_v1 (
    company_id uuid NOT NULL,
    action_id uuid NOT NULL,
    revision bigint NOT NULL,
    actor_id uuid NOT NULL,
    event_type text NOT NULL,
    snapshot jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.cipa_work_action_events_v1 OWNER TO neondb_owner;

--

-- Name: cipa_work_actions_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.cipa_work_actions_v1 (
    company_id uuid NOT NULL,
    mandate_id uuid NOT NULL,
    id uuid NOT NULL,
    meeting_id uuid NOT NULL,
    minutes_revision bigint NOT NULL,
    title text NOT NULL,
    description text NOT NULL,
    responsible text NOT NULL,
    due_on date NOT NULL,
    priority text NOT NULL,
    status text NOT NULL,
    evidence_note text DEFAULT ''::text NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    revision bigint NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cipa_work_actions_v1_description_check CHECK (((length(btrim(description)) >= 1) AND (length(btrim(description)) <= 6000))),
    CONSTRAINT cipa_work_actions_v1_evidence_note_check CHECK ((length(evidence_note) <= 4000)),
    CONSTRAINT cipa_work_actions_v1_priority_check CHECK ((priority = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text, 'urgent'::text]))),
    CONSTRAINT cipa_work_actions_v1_responsible_check CHECK (((length(btrim(responsible)) >= 1) AND (length(btrim(responsible)) <= 200))),
    CONSTRAINT cipa_work_actions_v1_review_note_check CHECK ((length(review_note) <= 4000)),
    CONSTRAINT cipa_work_actions_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT cipa_work_actions_v1_status_check CHECK ((status = ANY (ARRAY['open'::text, 'in_progress'::text, 'review_requested'::text, 'verified'::text, 'cancelled'::text]))),
    CONSTRAINT cipa_work_actions_v1_title_check CHECK (((length(btrim(title)) >= 1) AND (length(btrim(title)) <= 300)))
);


ALTER TABLE auditar_sst.cipa_work_actions_v1 OWNER TO neondb_owner;

--

-- Name: companies; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.companies (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    cnpj text,
    legacy_id text,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    city text,
    uf text,
    CONSTRAINT companies_cnpj_check CHECK (((cnpj IS NULL) OR (cnpj ~ '^[0-9]{14}$'::text))),
    CONSTRAINT companies_name_check CHECK ((length(btrim(name)) > 0)),
    CONSTRAINT company_city_v1_check CHECK (((city IS NULL) OR ((city = btrim(city)) AND ((length(city) >= 1) AND (length(city) <= 120)) AND (city !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT company_uf_v1_check CHECK (((uf IS NULL) OR (uf = ANY (ARRAY['AC'::text, 'AL'::text, 'AP'::text, 'AM'::text, 'BA'::text, 'CE'::text, 'DF'::text, 'ES'::text, 'GO'::text, 'MA'::text, 'MT'::text, 'MS'::text, 'MG'::text, 'PA'::text, 'PB'::text, 'PR'::text, 'PE'::text, 'PI'::text, 'RJ'::text, 'RN'::text, 'RS'::text, 'RO'::text, 'RR'::text, 'SC'::text, 'SP'::text, 'SE'::text, 'TO'::text]))))
);


ALTER TABLE auditar_sst.companies OWNER TO neondb_owner;

--

-- Name: correction_media_objects_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.correction_media_objects_v1 (
    company_id uuid NOT NULL,
    correction_id uuid NOT NULL,
    kind text NOT NULL,
    sha256 text NOT NULL,
    size_bytes integer NOT NULL,
    reserved_by uuid NOT NULL,
    reserved_at timestamp with time zone DEFAULT now() NOT NULL,
    verified_by uuid,
    verified_at timestamp with time zone,
    CONSTRAINT correction_media_objects_v1_check CHECK (((verified_by IS NULL) = (verified_at IS NULL))),
    CONSTRAINT correction_media_objects_v1_kind_check CHECK ((kind = ANY (ARRAY['before'::text, 'after'::text]))),
    CONSTRAINT correction_media_objects_v1_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT correction_media_objects_v1_size_bytes_check CHECK (((size_bytes >= 16) AND (size_bytes <= 524288)))
);


ALTER TABLE auditar_sst.correction_media_objects_v1 OWNER TO neondb_owner;

--

-- Name: corrections; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.corrections (
    company_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    finding_id uuid NOT NULL,
    submitted_by uuid NOT NULL,
    description text NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    reviewed_by uuid,
    review_reason text,
    reviewed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT corrections_check CHECK ((((status = 'pending'::text) AND (reviewed_by IS NULL) AND (reviewed_at IS NULL)) OR ((status <> 'pending'::text) AND (reviewed_by IS NOT NULL) AND (reviewed_at IS NOT NULL)))),
    CONSTRAINT corrections_check1 CHECK (((status <> 'rejected'::text) OR (length(btrim(COALESCE(review_reason, ''::text))) > 0))),
    CONSTRAINT corrections_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])))
);


ALTER TABLE auditar_sst.corrections OWNER TO neondb_owner;

--

-- Name: device_records; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.device_records (
    company_id uuid NOT NULL,
    table_name text NOT NULL,
    record_id text NOT NULL,
    server_version bigint NOT NULL,
    deleted boolean NOT NULL,
    payload jsonb,
    source_device text NOT NULL,
    source_platform text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_by uuid NOT NULL,
    CONSTRAINT device_records_check CHECK (((deleted AND (payload IS NULL)) OR ((NOT deleted) AND (jsonb_typeof(payload) = 'object'::text) AND (octet_length((payload)::text) <= 45000)))),
    CONSTRAINT device_records_record_id_check CHECK (((length(record_id) >= 1) AND (length(record_id) <= 200))),
    CONSTRAINT device_records_server_version_check CHECK (((server_version >= 1) AND (server_version <= '9007199254740991'::bigint))),
    CONSTRAINT device_records_source_platform_check CHECK ((source_platform = ANY (ARRAY['android'::text, 'windows'::text, 'web'::text]))),
    CONSTRAINT device_records_table_name_check CHECK ((table_name = ANY (ARRAY['companies'::text, 'company_units'::text, 'worksites'::text, 'sectors'::text, 'workers'::text, 'training_controls'::text, 'training_requirements'::text, 'pgr_documents'::text, 'company_roles'::text, 'checklist_templates'::text, 'checklist_items'::text, 'cipa_elections'::text, 'cipa_candidates'::text, 'cipa_voters'::text, 'inspections'::text, 'answers'::text, 'non_conformities'::text, 'action_plans'::text, 'sst_records'::text, 'evidence_photos'::text, 'completion_photos'::text, 'media_assets'::text])))
);


ALTER TABLE auditar_sst.device_records OWNER TO neondb_owner;

--

-- Name: documents; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.documents (
    company_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    inspection_id uuid,
    finding_id uuid,
    correction_id uuid,
    uploaded_by uuid NOT NULL,
    object_key text NOT NULL,
    mime_type text NOT NULL,
    size_bytes bigint NOT NULL,
    sha256 text,
    status text DEFAULT 'pending'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT documents_check CHECK ((num_nonnulls(inspection_id, finding_id, correction_id) <= 1)),
    CONSTRAINT documents_sha256_check CHECK (((sha256 IS NULL) OR (sha256 ~ '^[a-f0-9]{64}$'::text))),
    CONSTRAINT documents_size_bytes_check CHECK ((size_bytes > 0)),
    CONSTRAINT documents_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'verified'::text, 'quarantined'::text])))
);


ALTER TABLE auditar_sst.documents OWNER TO neondb_owner;

--

-- Name: epi_catalog; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.epi_catalog (
    company_id uuid NOT NULL,
    id text NOT NULL,
    name text NOT NULL,
    ca text,
    minimum numeric(12,3) DEFAULT 5 NOT NULL,
    CONSTRAINT epi_catalog_id_check CHECK (((length(id) >= 1) AND (length(id) <= 200))),
    CONSTRAINT epi_catalog_minimum_check CHECK ((minimum >= (0)::numeric)),
    CONSTRAINT epi_catalog_name_check CHECK (((length(btrim(name)) >= 1) AND (length(btrim(name)) <= 300)))
);


ALTER TABLE auditar_sst.epi_catalog OWNER TO neondb_owner;

--

-- Name: epi_deliveries; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.epi_deliveries (
    company_id uuid NOT NULL,
    id text NOT NULL,
    worker_id text NOT NULL,
    items jsonb NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT epi_deliveries_id_check CHECK (((length(id) >= 1) AND (length(id) <= 200)))
);


ALTER TABLE auditar_sst.epi_deliveries OWNER TO neondb_owner;

--

-- Name: epi_movements; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.epi_movements (
    company_id uuid NOT NULL,
    epi_id text NOT NULL,
    id text NOT NULL,
    delivery_id text,
    delta numeric(12,3) NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT epi_movements_check CHECK (((delivery_id IS NULL) OR (delta < (0)::numeric))),
    CONSTRAINT epi_movements_delta_check CHECK ((delta <> (0)::numeric))
);


ALTER TABLE auditar_sst.epi_movements OWNER TO neondb_owner;

--

-- Name: external_finding_photos_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.external_finding_photos_v1 (
    company_id uuid NOT NULL,
    finding_id uuid NOT NULL,
    report_id uuid NOT NULL,
    asset_id uuid NOT NULL,
    source_page integer NOT NULL,
    data bytea NOT NULL,
    sha256 text NOT NULL,
    shared boolean DEFAULT false NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT external_finding_photos_v1_check CHECK ((sha256 = encode(sha256(data), 'hex'::text))),
    CONSTRAINT external_finding_photos_v1_data_check CHECK (((octet_length(data) >= 16) AND (octet_length(data) <= 524288))),
    CONSTRAINT external_finding_photos_v1_source_page_check CHECK (((source_page >= 1) AND (source_page <= 9999)))
);


ALTER TABLE auditar_sst.external_finding_photos_v1 OWNER TO neondb_owner;

--

-- Name: external_photo_objects_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.external_photo_objects_v1 (
    company_id uuid NOT NULL,
    finding_id uuid NOT NULL,
    asset_id uuid NOT NULL,
    sha256 text NOT NULL,
    size_bytes integer NOT NULL,
    object_key text GENERATED ALWAYS AS ((((((((('companies/'::text || (company_id)::text) || '/findings/'::text) || (finding_id)::text) || '/external-photos/'::text) || (asset_id)::text) || '/'::text) || sha256) || '.jpg'::text)) STORED,
    reserved_by uuid NOT NULL,
    reserved_at timestamp with time zone DEFAULT now() NOT NULL,
    verified_by uuid,
    verified_at timestamp with time zone,
    CONSTRAINT external_photo_objects_v1_check CHECK (((verified_by IS NULL) = (verified_at IS NULL))),
    CONSTRAINT external_photo_objects_v1_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT external_photo_objects_v1_size_bytes_check CHECK (((size_bytes >= 16) AND (size_bytes <= 524288)))
);


ALTER TABLE auditar_sst.external_photo_objects_v1 OWNER TO neondb_owner;

--

-- Name: external_report_object_reservations_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.external_report_object_reservations_v1 (
    company_id uuid NOT NULL,
    report_id uuid NOT NULL,
    sha256 text NOT NULL,
    size_bytes integer NOT NULL,
    reserved_by uuid NOT NULL,
    reserved_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT external_report_object_reservations_v1_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT external_report_object_reservations_v1_size_bytes_check CHECK (((size_bytes >= 16) AND (size_bytes <= 2097152)))
);


ALTER TABLE auditar_sst.external_report_object_reservations_v1 OWNER TO neondb_owner;

--

-- Name: external_report_objects_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.external_report_objects_v1 (
    company_id uuid NOT NULL,
    report_id uuid NOT NULL,
    sha256 text NOT NULL,
    size_bytes integer NOT NULL,
    object_key text GENERATED ALWAYS AS ((((((('companies/'::text || (company_id)::text) || '/external-reports/'::text) || (report_id)::text) || '/'::text) || sha256) || '.pdf'::text)) STORED,
    verified_by uuid NOT NULL,
    verified_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT external_report_objects_v1_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT external_report_objects_v1_size_bytes_check CHECK (((size_bytes >= 16) AND (size_bytes <= 2097152)))
);


ALTER TABLE auditar_sst.external_report_objects_v1 OWNER TO neondb_owner;

--

-- Name: external_reports_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.external_reports_v1 (
    company_id uuid NOT NULL,
    id uuid NOT NULL,
    filename text NOT NULL,
    sha256 text NOT NULL,
    data bytea NOT NULL,
    status text DEFAULT 'draft'::text NOT NULL,
    inspection_id uuid,
    review jsonb,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    published_by uuid,
    published_at timestamp with time zone,
    CONSTRAINT external_reports_v1_check CHECK ((((octet_length(data) >= 16) AND (octet_length(data) <= 2097152)) AND (sha256 = encode(sha256(data), 'hex'::text)))),
    CONSTRAINT external_reports_v1_check1 CHECK ((((status = 'draft'::text) AND (inspection_id IS NULL) AND (review IS NULL) AND (published_by IS NULL) AND (published_at IS NULL)) OR ((status = 'published'::text) AND (inspection_id IS NOT NULL) AND (review IS NOT NULL) AND (published_by IS NOT NULL) AND (published_at IS NOT NULL)))),
    CONSTRAINT external_reports_v1_filename_check CHECK (((length(filename) >= 1) AND (length(filename) <= 200))),
    CONSTRAINT external_reports_v1_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT external_reports_v1_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text])))
);


ALTER TABLE auditar_sst.external_reports_v1 OWNER TO neondb_owner;

--

-- Name: finding_action_assignments_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.finding_action_assignments_v1 (
    company_id uuid NOT NULL,
    finding_id uuid NOT NULL,
    responsible text NOT NULL,
    action_text text NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT finding_action_assignments_v1_action_text_check CHECK (((length(btrim(action_text)) >= 1) AND (length(btrim(action_text)) <= 2000))),
    CONSTRAINT finding_action_assignments_v1_responsible_check CHECK (((length(btrim(responsible)) >= 1) AND (length(btrim(responsible)) <= 120)))
);


ALTER TABLE auditar_sst.finding_action_assignments_v1 OWNER TO neondb_owner;

--

-- Name: finding_correction_photos_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.finding_correction_photos_v1 (
    company_id uuid NOT NULL,
    correction_id uuid NOT NULL,
    kind text NOT NULL,
    data bytea NOT NULL,
    sha256 text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT finding_correction_photos_v1_check CHECK ((sha256 = encode(sha256(data), 'hex'::text))),
    CONSTRAINT finding_correction_photos_v1_data_check CHECK (((octet_length(data) >= 16) AND (octet_length(data) <= 524288))),
    CONSTRAINT finding_correction_photos_v1_kind_check CHECK ((kind = ANY (ARRAY['before'::text, 'after'::text])))
);


ALTER TABLE auditar_sst.finding_correction_photos_v1 OWNER TO neondb_owner;

--

-- Name: findings; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.findings (
    company_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    inspection_id uuid NOT NULL,
    legacy_id text,
    title text NOT NULL,
    description text NOT NULL,
    recommendation text,
    priority text NOT NULL,
    status text DEFAULT 'open'::text NOT NULL,
    due_at timestamp with time zone,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT findings_priority_check CHECK ((priority = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text, 'critical'::text]))),
    CONSTRAINT findings_revision_check CHECK ((revision > 0)),
    CONSTRAINT findings_status_check CHECK ((status = ANY (ARRAY['open'::text, 'awaiting_validation'::text, 'resolved'::text, 'archived'::text])))
);


ALTER TABLE auditar_sst.findings OWNER TO neondb_owner;

--

-- Name: identities; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.identities (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    auth_subject text NOT NULL,
    display_name text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.identities OWNER TO neondb_owner;

--

-- Name: inspections; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.inspections (
    company_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    legacy_id text,
    title text NOT NULL,
    site text,
    inspected_at timestamp with time zone NOT NULL,
    author_id uuid NOT NULL,
    status text DEFAULT 'draft'::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT inspections_revision_check CHECK ((revision > 0)),
    CONSTRAINT inspections_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'reviewed'::text, 'published'::text, 'archived'::text])))
);


ALTER TABLE auditar_sst.inspections OWNER TO neondb_owner;

--

-- Name: internal_media_objects_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.internal_media_objects_v1 (
    company_id uuid NOT NULL,
    record_id text NOT NULL,
    kind text NOT NULL,
    asset_id uuid NOT NULL,
    sha256 text NOT NULL,
    mime text NOT NULL,
    size_bytes integer NOT NULL,
    reserved_by uuid NOT NULL,
    reserved_at timestamp with time zone DEFAULT now() NOT NULL,
    verified_by uuid,
    verified_at timestamp with time zone,
    CONSTRAINT internal_media_objects_v1_check CHECK ((((kind = 'photo'::text) AND (mime = ANY (ARRAY['image/jpeg'::text, 'image/png'::text, 'image/webp'::text]))) OR ((kind = 'pdf'::text) AND (mime = 'application/pdf'::text)))),
    CONSTRAINT internal_media_objects_v1_check1 CHECK (((verified_by IS NULL) = (verified_at IS NULL))),
    CONSTRAINT internal_media_objects_v1_kind_check CHECK ((kind = ANY (ARRAY['photo'::text, 'pdf'::text]))),
    CONSTRAINT internal_media_objects_v1_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT internal_media_objects_v1_size_bytes_check CHECK (((size_bytes >= 1) AND (size_bytes <= 3145728)))
);


ALTER TABLE auditar_sst.internal_media_objects_v1 OWNER TO neondb_owner;

--

-- Name: knowledge_models; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.knowledge_models (
    id text NOT NULL,
    record jsonb NOT NULL,
    revision bigint NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_by uuid NOT NULL,
    CONSTRAINT knowledge_models_record_check CHECK ((jsonb_typeof(record) = 'object'::text)),
    CONSTRAINT knowledge_models_revision_check CHECK ((revision > 0))
);


ALTER TABLE auditar_sst.knowledge_models OWNER TO neondb_owner;

--

-- Name: legacy_user_access; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.legacy_user_access (
    identity_id uuid NOT NULL,
    legacy_user_id text NOT NULL,
    legacy_role text NOT NULL,
    legacy_active boolean NOT NULL,
    all_companies boolean NOT NULL,
    company_ids jsonb NOT NULL,
    permissions jsonb NOT NULL,
    migrated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT legacy_user_access_company_ids_check CHECK ((jsonb_typeof(company_ids) = 'array'::text)),
    CONSTRAINT legacy_user_access_legacy_role_check CHECK ((legacy_role = ANY (ARRAY['admin'::text, 'tecnico'::text, 'cliente'::text]))),
    CONSTRAINT legacy_user_access_permissions_check CHECK ((jsonb_typeof(permissions) = 'object'::text))
);


ALTER TABLE auditar_sst.legacy_user_access OWNER TO neondb_owner;

--

-- Name: management_snapshot_drafts_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.management_snapshot_drafts_v1 (
    company_id uuid NOT NULL,
    owner_id uuid NOT NULL,
    revision bigint NOT NULL,
    snapshot text NOT NULL,
    sha256 text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT management_snapshot_drafts_v1_check CHECK ((sha256 = encode(sha256(convert_to(snapshot, 'UTF8'::name)), 'hex'::text))),
    CONSTRAINT management_snapshot_drafts_v1_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint))),
    CONSTRAINT management_snapshot_drafts_v1_snapshot_check CHECK (((octet_length(snapshot) >= 2) AND (octet_length(snapshot) <= 2097152)))
);


ALTER TABLE auditar_sst.management_snapshot_drafts_v1 OWNER TO neondb_owner;

--

-- Name: memberships; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.memberships (
    company_id uuid NOT NULL,
    identity_id uuid NOT NULL,
    role text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    CONSTRAINT memberships_role_check CHECK ((role = ANY (ARRAY['client'::text, 'technician'::text, 'company_admin'::text, 'auditar_admin'::text])))
);


ALTER TABLE auditar_sst.memberships OWNER TO neondb_owner;

--

-- Name: messages; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.messages (
    company_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    finding_id uuid,
    sender_id uuid NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT messages_body_check CHECK ((length(btrim(body)) > 0))
);


ALTER TABLE auditar_sst.messages OWNER TO neondb_owner;

--

-- Name: native_login_limits_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.native_login_limits_v1 (
    bucket text NOT NULL,
    window_start timestamp with time zone NOT NULL,
    attempts integer NOT NULL,
    CONSTRAINT native_login_limits_v1_attempts_check CHECK (((attempts >= 1) AND (attempts <= 100001))),
    CONSTRAINT native_login_limits_v1_bucket_check CHECK ((bucket ~ '^(ip|account|global):[a-f0-9]{64}$'::text))
);


ALTER TABLE auditar_sst.native_login_limits_v1 OWNER TO neondb_owner;

--

-- Name: operational_drafts_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.operational_drafts_v1 (
    company_id uuid NOT NULL,
    owner_id uuid NOT NULL,
    kind text NOT NULL,
    draft_id text NOT NULL,
    revision bigint NOT NULL,
    snapshot text NOT NULL,
    fingerprint text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT operational_drafts_v1_check CHECK ((fingerprint = encode(sha256(convert_to(snapshot, 'UTF8'::name)), 'hex'::text))),
    CONSTRAINT operational_drafts_v1_draft_id_check CHECK ((draft_id ~ '^[A-Za-z0-9_-]{5,80}$'::text)),
    CONSTRAINT operational_drafts_v1_kind_check CHECK ((kind = ANY (ARRAY['apr'::text, 'ar'::text, 'pt'::text, 'pet'::text, 'incident'::text]))),
    CONSTRAINT operational_drafts_v1_revision_check CHECK ((revision > 0)),
    CONSTRAINT operational_drafts_v1_snapshot_check CHECK (((octet_length(snapshot) >= 2) AND (octet_length(snapshot) <= 200000)))
);


ALTER TABLE auditar_sst.operational_drafts_v1 OWNER TO neondb_owner;

--

-- Name: operational_task_events; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.operational_task_events (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    task_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    action text NOT NULL,
    from_status text,
    to_status text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.operational_task_events OWNER TO neondb_owner;

--

-- Name: original_ai_budget_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_ai_budget_v1 (
    bucket text NOT NULL,
    day_utc date NOT NULL,
    attempts integer NOT NULL,
    CONSTRAINT original_ai_budget_v1_attempts_check CHECK (((attempts >= 0) AND (attempts <= 10000))),
    CONSTRAINT original_ai_budget_v1_bucket_check CHECK (((bucket = 'global'::text) OR (bucket ~ '^user:[0-9a-f-]{36}$'::text)))
);


ALTER TABLE auditar_sst.original_ai_budget_v1 OWNER TO neondb_owner;

--

-- Name: original_alert_receipts_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_alert_receipts_v1 (
    identity_id uuid NOT NULL,
    company_id uuid NOT NULL,
    notification_id uuid NOT NULL,
    read_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.original_alert_receipts_v1 OWNER TO neondb_owner;

--

-- Name: original_client_panel_access_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_client_panel_access_v1 (
    company_id uuid NOT NULL,
    last_access_at timestamp with time zone NOT NULL,
    last_client_id uuid NOT NULL
);


ALTER TABLE auditar_sst.original_client_panel_access_v1 OWNER TO neondb_owner;

--

-- Name: original_company_enrollment_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_company_enrollment_v1 (
    company_id uuid NOT NULL,
    enrolled_by uuid NOT NULL,
    enrolled_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.original_company_enrollment_v1 OWNER TO neondb_owner;

--

-- Name: original_contract_visits_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_contract_visits_v1 (
    company_id uuid NOT NULL,
    contract_id uuid NOT NULL,
    inspection_id uuid NOT NULL,
    confirmed_by uuid NOT NULL,
    confirmed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);


ALTER TABLE auditar_sst.original_contract_visits_v1 OWNER TO neondb_owner;

--

-- Name: original_conversation_seen_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_conversation_seen_v1 (
    company_id uuid NOT NULL,
    identity_id uuid NOT NULL,
    topic_id text NOT NULL,
    seen_at timestamp with time zone NOT NULL
);


ALTER TABLE auditar_sst.original_conversation_seen_v1 OWNER TO neondb_owner;

--

-- Name: original_panel_archive_events_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_panel_archive_events_v1 (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    archived boolean NOT NULL,
    reason text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT original_panel_archive_events_v1_reason_check CHECK ((length(reason) <= 1000))
);


ALTER TABLE auditar_sst.original_panel_archive_events_v1 OWNER TO neondb_owner;

--

-- Name: original_panel_archive_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_panel_archive_v1 (
    company_id uuid NOT NULL,
    archived boolean NOT NULL,
    changed_by uuid NOT NULL,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    CONSTRAINT original_panel_archive_v1_reason_check CHECK ((length(reason) <= 1000))
);


ALTER TABLE auditar_sst.original_panel_archive_v1 OWNER TO neondb_owner;

--

-- Name: original_panel_sessions_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_panel_sessions_v1 (
    token_hash text NOT NULL,
    identity_id uuid NOT NULL,
    auth_subject text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    CONSTRAINT original_panel_sessions_v1_auth_subject_check CHECK (((length(auth_subject) >= 1) AND (length(auth_subject) <= 512))),
    CONSTRAINT original_panel_sessions_v1_check CHECK (((expires_at > created_at) AND (expires_at <= (created_at + '00:10:00'::interval)))),
    CONSTRAINT original_panel_sessions_v1_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text))
);


ALTER TABLE auditar_sst.original_panel_sessions_v1 OWNER TO neondb_owner;

--

-- Name: original_plan_drafts_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_plan_drafts_v1 (
    company_id uuid NOT NULL,
    finding_id uuid NOT NULL,
    identity_id uuid NOT NULL,
    kind text NOT NULL,
    fields jsonb NOT NULL,
    revision bigint NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT original_plan_drafts_v1_kind_check CHECK ((kind = ANY (ARRAY['progress'::text, 'extension'::text, 'submit'::text, 'save'::text, 'approved'::text, 'rejected'::text])))
);


ALTER TABLE auditar_sst.original_plan_drafts_v1 OWNER TO neondb_owner;

--

-- Name: original_report_email_log_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_report_email_log_v1 (
    actor_id uuid NOT NULL,
    company_id uuid NOT NULL,
    request_id text NOT NULL,
    inspection_id text NOT NULL,
    recipient text NOT NULL,
    cc text NOT NULL,
    filename text NOT NULL,
    fingerprint text NOT NULL,
    status text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    finished_at timestamp with time zone,
    CONSTRAINT original_report_email_log_v1_cc_check CHECK ((length(cc) <= 254)),
    CONSTRAINT original_report_email_log_v1_filename_check CHECK (((length(filename) >= 5) AND (length(filename) <= 164))),
    CONSTRAINT original_report_email_log_v1_fingerprint_check CHECK ((fingerprint ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT original_report_email_log_v1_inspection_id_check CHECK ((length(inspection_id) <= 120)),
    CONSTRAINT original_report_email_log_v1_recipient_check CHECK (((length(recipient) >= 3) AND (length(recipient) <= 254))),
    CONSTRAINT original_report_email_log_v1_request_id_check CHECK ((request_id ~ '^[a-zA-Z0-9._-]{12,100}$'::text)),
    CONSTRAINT original_report_email_log_v1_status_check CHECK ((status = ANY (ARRAY['SENDING'::text, 'SENT'::text, 'UNKNOWN'::text])))
);


ALTER TABLE auditar_sst.original_report_email_log_v1 OWNER TO neondb_owner;

--

-- Name: original_technician_enrollment_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_technician_enrollment_v1 (
    identity_id uuid NOT NULL,
    enrolled_by uuid NOT NULL,
    enrolled_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.original_technician_enrollment_v1 OWNER TO neondb_owner;

--

-- Name: original_technician_invites_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_technician_invites_v1 (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    email text NOT NULL,
    display_name text NOT NULL,
    company_ids uuid[] NOT NULL,
    requested_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone DEFAULT (now() + '7 days'::interval) NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    identity_id uuid,
    CONSTRAINT original_technician_invites_v1_check CHECK (((status = 'completed'::text) = (identity_id IS NOT NULL))),
    CONSTRAINT original_technician_invites_v1_company_ids_check CHECK (((cardinality(company_ids) >= 1) AND (cardinality(company_ids) <= 100))),
    CONSTRAINT original_technician_invites_v1_display_name_check CHECK (((length(display_name) >= 3) AND (length(display_name) <= 200))),
    CONSTRAINT original_technician_invites_v1_email_check CHECK (((email = lower(btrim(email))) AND (length(email) <= 254))),
    CONSTRAINT original_technician_invites_v1_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'completed'::text, 'cancelled'::text])))
);


ALTER TABLE auditar_sst.original_technician_invites_v1 OWNER TO neondb_owner;

--

-- Name: original_validity_register_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_validity_register_v1 (
    company_id uuid NOT NULL,
    id uuid NOT NULL,
    kind text NOT NULL,
    title text NOT NULL,
    subject_label text DEFAULT ''::text NOT NULL,
    reference_label text DEFAULT ''::text NOT NULL,
    issued_on date NOT NULL,
    expires_on date,
    archived boolean DEFAULT false NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT original_validity_register_v1_check CHECK ((expires_on >= issued_on)),
    CONSTRAINT original_validity_register_v1_kind_check CHECK ((kind = ANY (ARRAY['document'::text, 'training'::text]))),
    CONSTRAINT original_validity_register_v1_reference_label_check CHECK ((length(reference_label) <= 240)),
    CONSTRAINT original_validity_register_v1_revision_check CHECK ((revision > 0)),
    CONSTRAINT original_validity_register_v1_subject_label_check CHECK ((length(subject_label) <= 160)),
    CONSTRAINT original_validity_register_v1_title_check CHECK (((length(title) >= 1) AND (length(title) <= 160)))
);


ALTER TABLE auditar_sst.original_validity_register_v1 OWNER TO neondb_owner;

--

-- Name: original_visit_agenda_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_visit_agenda_v1 (
    company_id uuid NOT NULL,
    id uuid NOT NULL,
    contract_id uuid,
    technician_id uuid,
    title text NOT NULL,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    status text DEFAULT 'scheduled'::text NOT NULL,
    notes text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT original_visit_agenda_v1_check CHECK ((ends_at > starts_at)),
    CONSTRAINT original_visit_agenda_v1_notes_check CHECK ((length(notes) <= 1000)),
    CONSTRAINT original_visit_agenda_v1_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'cancelled'::text, 'held'::text]))),
    CONSTRAINT original_visit_agenda_v1_title_check CHECK (((length(title) >= 1) AND (length(title) <= 160)))
);


ALTER TABLE auditar_sst.original_visit_agenda_v1 OWNER TO neondb_owner;

--

-- Name: original_visit_contracts_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.original_visit_contracts_v1 (
    company_id uuid NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    label text NOT NULL,
    starts date NOT NULL,
    ends date NOT NULL,
    target integer NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT original_visit_contracts_v1_check CHECK ((ends >= starts)),
    CONSTRAINT original_visit_contracts_v1_label_check CHECK (((length(label) >= 1) AND (length(label) <= 160))),
    CONSTRAINT original_visit_contracts_v1_target_check CHECK (((target >= 1) AND (target <= 1000)))
);


ALTER TABLE auditar_sst.original_visit_contracts_v1 OWNER TO neondb_owner;

--

-- Name: panel_update_email_oidc_runs_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.panel_update_email_oidc_runs_v1 (
    run_key text NOT NULL,
    started_at timestamp with time zone DEFAULT now() NOT NULL,
    verified_at timestamp with time zone,
    attempts integer DEFAULT 0 NOT NULL,
    pending_id uuid,
    closed boolean DEFAULT false NOT NULL,
    CONSTRAINT panel_update_email_oidc_runs_v1_attempts_check CHECK (((attempts >= 0) AND (attempts <= 10)))
);


ALTER TABLE auditar_sst.panel_update_email_oidc_runs_v1 OWNER TO neondb_owner;

--

-- Name: panel_update_email_queue_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.panel_update_email_queue_v1 (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    recipient_id uuid NOT NULL,
    bucket timestamp with time zone NOT NULL,
    available_at timestamp with time zone NOT NULL,
    kinds text[] NOT NULL,
    event_count integer DEFAULT 1 NOT NULL,
    status text DEFAULT 'waiting_provider'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    sent_at timestamp with time zone,
    claimed_at timestamp with time zone,
    provider_message_id text,
    delivery_note text,
    CONSTRAINT panel_update_email_queue_v1_event_count_check CHECK ((event_count > 0)),
    CONSTRAINT panel_update_email_queue_v1_status_check CHECK ((status = ANY (ARRAY['waiting_provider'::text, 'sending'::text, 'sent'::text, 'failed'::text, 'cancelled'::text])))
);


ALTER TABLE auditar_sst.panel_update_email_queue_v1 OWNER TO neondb_owner;

--

-- Name: panel_update_email_setting_events_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.panel_update_email_setting_events_v1 (
    id bigint NOT NULL,
    company_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    enabled boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.panel_update_email_setting_events_v1 OWNER TO neondb_owner;

--

-- Name: panel_update_email_setting_events_v1_id_seq; Type: SEQUENCE; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.panel_update_email_setting_events_v1 ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME auditar_sst.panel_update_email_setting_events_v1_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--

-- Name: panel_update_email_settings_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.panel_update_email_settings_v1 (
    company_id uuid NOT NULL,
    enabled boolean DEFAULT false NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.panel_update_email_settings_v1 OWNER TO neondb_owner;

--

-- Name: panel_update_email_worker_health_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.panel_update_email_worker_health_v1 (
    singleton boolean DEFAULT true NOT NULL,
    checked_at timestamp with time zone NOT NULL,
    smtp_verified_at timestamp with time zone,
    last_result text NOT NULL,
    CONSTRAINT panel_update_email_worker_health_v1_last_result_check CHECK ((last_result = ANY (ARRAY['ready'::text, 'smtp_verified'::text, 'processed'::text, 'failed'::text]))),
    CONSTRAINT panel_update_email_worker_health_v1_singleton_check CHECK (singleton)
);


ALTER TABLE auditar_sst.panel_update_email_worker_health_v1 OWNER TO neondb_owner;

--

-- Name: periodic_report_settings; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.periodic_report_settings (
    company_id uuid NOT NULL,
    training_alerts boolean DEFAULT false NOT NULL,
    medical_alerts boolean DEFAULT false NOT NULL,
    weekly_enabled boolean DEFAULT false NOT NULL,
    weekly_day integer DEFAULT 5 NOT NULL,
    monthly_enabled boolean DEFAULT false NOT NULL,
    monthly_day integer DEFAULT 5 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT periodic_no_medical_alerts CHECK ((NOT medical_alerts)),
    CONSTRAINT periodic_report_settings_monthly_day_check CHECK (((monthly_day >= 1) AND (monthly_day <= 31))),
    CONSTRAINT periodic_report_settings_weekly_day_check CHECK (((weekly_day >= 1) AND (weekly_day <= 7)))
);


ALTER TABLE auditar_sst.periodic_report_settings OWNER TO neondb_owner;

--

-- Name: portal_media_links_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.portal_media_links_v1 (
    company_id uuid NOT NULL,
    inspection_id uuid NOT NULL,
    record_id text NOT NULL,
    kind text NOT NULL,
    asset_id uuid NOT NULL,
    shared_by uuid NOT NULL,
    shared_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT portal_media_links_v1_kind_check CHECK ((kind = ANY (ARRAY['photo'::text, 'pdf'::text])))
);


ALTER TABLE auditar_sst.portal_media_links_v1 OWNER TO neondb_owner;

--

-- Name: private_media_pilot_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.private_media_pilot_v1 (
    company_id uuid NOT NULL,
    record_id text NOT NULL,
    kind text NOT NULL,
    asset_id uuid NOT NULL,
    mime text NOT NULL,
    checksum text NOT NULL,
    data bytea NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT private_media_pilot_v1_check CHECK ((((kind = 'pdf'::text) AND (mime = 'application/pdf'::text)) OR ((kind = 'signature'::text) AND (mime = ANY (ARRAY['image/png'::text, 'image/jpeg'::text]))) OR ((kind = 'photo'::text) AND (mime = ANY (ARRAY['image/png'::text, 'image/jpeg'::text, 'image/webp'::text]))))),
    CONSTRAINT private_media_pilot_v1_check1 CHECK ((checksum = encode(sha256(data), 'hex'::text))),
    CONSTRAINT private_media_pilot_v1_checksum_check CHECK ((checksum ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT private_media_pilot_v1_data_check CHECK (((octet_length(data) >= 1) AND (octet_length(data) <= 3145728))),
    CONSTRAINT private_media_pilot_v1_kind_check CHECK ((kind = ANY (ARRAY['photo'::text, 'signature'::text, 'pdf'::text]))),
    CONSTRAINT private_media_pilot_v1_record_id_check CHECK ((record_id ~ '^[A-Za-z0-9_-]{1,120}$'::text))
);


ALTER TABLE auditar_sst.private_media_pilot_v1 OWNER TO neondb_owner;

--

-- Name: r2_shadow_receipts_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.r2_shadow_receipts_v1 (
    company_id uuid NOT NULL,
    object_key text NOT NULL,
    sha256 text NOT NULL,
    size_bytes integer NOT NULL,
    reserved_by uuid NOT NULL,
    reserved_at timestamp with time zone DEFAULT now() NOT NULL,
    verified_by uuid,
    verified_at timestamp with time zone,
    CONSTRAINT r2_shadow_receipts_v1_check CHECK (((verified_by IS NULL) = (verified_at IS NULL))),
    CONSTRAINT r2_shadow_receipts_v1_object_key_check CHECK (((length(object_key) >= 1) AND (length(object_key) <= 600))),
    CONSTRAINT r2_shadow_receipts_v1_sha256_check CHECK ((sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT r2_shadow_receipts_v1_size_bytes_check CHECK (((size_bytes >= 1) AND (size_bytes <= 3145728)))
);


ALTER TABLE auditar_sst.r2_shadow_receipts_v1 OWNER TO neondb_owner;

--

-- Name: ronda_private_media_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.ronda_private_media_v1 (
    company_id uuid NOT NULL,
    record_id text NOT NULL,
    asset_id uuid NOT NULL,
    mime text NOT NULL,
    checksum text NOT NULL,
    data bytea NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ronda_private_media_v1_check CHECK ((checksum = encode(sha256(data), 'hex'::text))),
    CONSTRAINT ronda_private_media_v1_checksum_check CHECK ((checksum ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT ronda_private_media_v1_data_check CHECK (((octet_length(data) >= 4) AND (octet_length(data) <= 3145728))),
    CONSTRAINT ronda_private_media_v1_mime_check CHECK ((mime = ANY (ARRAY['image/jpeg'::text, 'image/png'::text]))),
    CONSTRAINT ronda_private_media_v1_record_id_check CHECK ((record_id ~ '^ronda-[0-9a-f-]{36}$'::text))
);


ALTER TABLE auditar_sst.ronda_private_media_v1 OWNER TO neondb_owner;

--

-- Name: sync_operations; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.sync_operations (
    company_id uuid NOT NULL,
    actor_id uuid NOT NULL,
    operation_id uuid NOT NULL,
    request_hash text NOT NULL,
    response jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT sync_operations_request_hash_check CHECK ((request_hash ~ '^[a-f0-9]{64}$'::text))
);


ALTER TABLE auditar_sst.sync_operations OWNER TO neondb_owner;

--

-- Name: treatment_events; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.treatment_events (
    company_id uuid NOT NULL,
    topic_id text NOT NULL,
    request_id text NOT NULL,
    actor_id uuid NOT NULL,
    actor_role text NOT NULL,
    author text NOT NULL,
    event jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT treatment_events_request_id_check CHECK ((request_id ~ '^[A-Za-z0-9_-]{8,100}$'::text)),
    CONSTRAINT treatment_events_topic_id_check CHECK (((length(topic_id) >= 1) AND (length(topic_id) <= 100)))
);


ALTER TABLE auditar_sst.treatment_events OWNER TO neondb_owner;

--

-- Name: treatment_notification_preferences; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.treatment_notification_preferences (
    company_id uuid NOT NULL,
    identity_id uuid NOT NULL,
    enabled boolean DEFAULT false NOT NULL,
    correcoes boolean DEFAULT false NOT NULL,
    apoio boolean DEFAULT false NOT NULL,
    respostas boolean DEFAULT false NOT NULL,
    validacoes boolean DEFAULT false NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE auditar_sst.treatment_notification_preferences OWNER TO neondb_owner;

--

-- Name: treatment_notification_queue; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.treatment_notification_queue (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    company_id uuid NOT NULL,
    topic_id text NOT NULL,
    request_id text NOT NULL,
    recipient_id uuid NOT NULL,
    event_type text NOT NULL,
    status text DEFAULT 'ready'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT treatment_notification_queue_status_check CHECK ((status = ANY (ARRAY['ready'::text, 'sent'::text, 'failed'::text, 'cancelled'::text])))
);


ALTER TABLE auditar_sst.treatment_notification_queue OWNER TO neondb_owner;

--

-- Name: web_sync_company_gate_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.web_sync_company_gate_v1 (
    company_id uuid NOT NULL,
    enabled boolean DEFAULT false NOT NULL
);


ALTER TABLE auditar_sst.web_sync_company_gate_v1 OWNER TO neondb_owner;

--

-- Name: worksite_followup; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.worksite_followup (
    company_id uuid NOT NULL,
    revision bigint NOT NULL,
    record jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_by uuid NOT NULL,
    CONSTRAINT worksite_followup_record_check CHECK (((jsonb_typeof(record) = 'object'::text) AND (octet_length((record)::text) <= 84000))),
    CONSTRAINT worksite_followup_revision_check CHECK ((revision > 0))
);


ALTER TABLE auditar_sst.worksite_followup OWNER TO neondb_owner;

--

-- Name: worksite_followup_multi_v1; Type: TABLE; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TABLE auditar_sst.worksite_followup_multi_v1 (
    company_id uuid NOT NULL,
    worksite_id text NOT NULL,
    revision bigint NOT NULL,
    record jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_by uuid NOT NULL,
    CONSTRAINT worksite_followup_multi_v1_record_check CHECK ((jsonb_typeof(record) = 'object'::text)),
    CONSTRAINT worksite_followup_multi_v1_revision_check CHECK ((revision > 0)),
    CONSTRAINT worksite_followup_multi_v1_worksite_id_check CHECK ((worksite_id ~ '^[A-Za-z0-9_-]{1,120}$'::text))
);


ALTER TABLE auditar_sst.worksite_followup_multi_v1 OWNER TO neondb_owner;

--

-- Name: admin_auth_rebind_audit_v1 admin_auth_rebind_audit_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.admin_auth_rebind_audit_v1
    ADD CONSTRAINT admin_auth_rebind_audit_v1_pkey PRIMARY KEY (identity_id);


--

-- Name: audit_events audit_events_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.audit_events
    ADD CONSTRAINT audit_events_pkey PRIMARY KEY (id);


--

-- Name: business_groups business_groups_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.business_groups
    ADD CONSTRAINT business_groups_pkey PRIMARY KEY (id);


--

-- Name: business_units business_units_cnpj_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.business_units
    ADD CONSTRAINT business_units_cnpj_key UNIQUE (cnpj);


--

-- Name: business_units business_units_company_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.business_units
    ADD CONSTRAINT business_units_company_id_key UNIQUE (company_id);


--

-- Name: business_units business_units_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.business_units
    ADD CONSTRAINT business_units_pkey PRIMARY KEY (id);


--

-- Name: cipa_attendance_audit_v1 cipa_attendance_audit_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_audit_v1
    ADD CONSTRAINT cipa_attendance_audit_v1_pkey PRIMARY KEY (id);


--

-- Name: cipa_attendance_v1 cipa_attendance_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_v1
    ADD CONSTRAINT cipa_attendance_v1_pkey PRIMARY KEY (company_id, meeting_id, member_id);


--

-- Name: cipa_attendance_validators_v1 cipa_attendance_validators_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_validators_v1
    ADD CONSTRAINT cipa_attendance_validators_v1_pkey PRIMARY KEY (company_id, meeting_id);


--

-- Name: cipa_ballot_candidates cipa_ballot_candidates_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_candidates
    ADD CONSTRAINT cipa_ballot_candidates_pkey PRIMARY KEY (election_id, id);


--

-- Name: cipa_ballot_elections cipa_ballot_elections_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_elections
    ADD CONSTRAINT cipa_ballot_elections_pkey PRIMARY KEY (id);


--

-- Name: cipa_ballot_voters cipa_ballot_voters_election_id_identity_hash_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_voters
    ADD CONSTRAINT cipa_ballot_voters_election_id_identity_hash_key UNIQUE (election_id, identity_hash);


--

-- Name: cipa_ballot_voters cipa_ballot_voters_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_voters
    ADD CONSTRAINT cipa_ballot_voters_pkey PRIMARY KEY (election_id, credential_hash);


--

-- Name: cipa_ballot_votes cipa_ballot_votes_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_votes
    ADD CONSTRAINT cipa_ballot_votes_pkey PRIMARY KEY (election_id, id);


--

-- Name: cipa_correction_photos_v1 cipa_correction_photos_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_photos_v1
    ADD CONSTRAINT cipa_correction_photos_v1_pkey PRIMARY KEY (company_id, report_id, phase);


--

-- Name: cipa_correction_reports_v1 cipa_correction_reports_v1_company_id_observation_id_review_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_reports_v1
    ADD CONSTRAINT cipa_correction_reports_v1_company_id_observation_id_review_key UNIQUE (company_id, observation_id, review_id);


--

-- Name: cipa_correction_reports_v1 cipa_correction_reports_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_reports_v1
    ADD CONSTRAINT cipa_correction_reports_v1_pkey PRIMARY KEY (id);


--

-- Name: cipa_inspection_schedule_events_v1 cipa_inspection_schedule_events_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedule_events_v1
    ADD CONSTRAINT cipa_inspection_schedule_events_v1_pkey PRIMARY KEY (company_id, schedule_id, revision);


--

-- Name: cipa_inspection_schedules_v1 cipa_inspection_schedules_v1_observation_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedules_v1
    ADD CONSTRAINT cipa_inspection_schedules_v1_observation_id_key UNIQUE (observation_id);


--

-- Name: cipa_inspection_schedules_v1 cipa_inspection_schedules_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedules_v1
    ADD CONSTRAINT cipa_inspection_schedules_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: cipa_mandates_v1 cipa_mandates_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_mandates_v1
    ADD CONSTRAINT cipa_mandates_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: cipa_meetings_v1 cipa_meetings_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_meetings_v1
    ADD CONSTRAINT cipa_meetings_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: cipa_member_links cipa_member_links_company_id_mandate_id_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_links
    ADD CONSTRAINT cipa_member_links_company_id_mandate_id_id_key UNIQUE (company_id, mandate_id, id);


--

-- Name: cipa_member_links cipa_member_links_company_id_mandate_id_identity_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_links
    ADD CONSTRAINT cipa_member_links_company_id_mandate_id_identity_id_key UNIQUE (company_id, mandate_id, identity_id);


--

-- Name: cipa_member_links cipa_member_links_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_links
    ADD CONSTRAINT cipa_member_links_pkey PRIMARY KEY (id);


--

-- Name: cipa_member_observations cipa_member_observations_member_id_request_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_observations
    ADD CONSTRAINT cipa_member_observations_member_id_request_id_key UNIQUE (member_id, request_id);


--

-- Name: cipa_member_observations cipa_member_observations_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_observations
    ADD CONSTRAINT cipa_member_observations_pkey PRIMARY KEY (id);


--

-- Name: cipa_member_profile_events_v1 cipa_member_profile_events_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_profile_events_v1
    ADD CONSTRAINT cipa_member_profile_events_v1_pkey PRIMARY KEY (company_id, mandate_id, member_id, revision);


--

-- Name: cipa_member_profiles_v1 cipa_member_profiles_v1_company_id_mandate_id_worker_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_profiles_v1
    ADD CONSTRAINT cipa_member_profiles_v1_company_id_mandate_id_worker_id_key UNIQUE (company_id, mandate_id, worker_id);


--

-- Name: cipa_member_profiles_v1 cipa_member_profiles_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_profiles_v1
    ADD CONSTRAINT cipa_member_profiles_v1_pkey PRIMARY KEY (company_id, mandate_id, member_id);


--

-- Name: cipa_minutes_receipts_v1 cipa_minutes_receipts_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_receipts_v1
    ADD CONSTRAINT cipa_minutes_receipts_v1_pkey PRIMARY KEY (company_id, meeting_id, minutes_revision, member_id);


--

-- Name: cipa_minutes_share_events_v1 cipa_minutes_share_events_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_share_events_v1
    ADD CONSTRAINT cipa_minutes_share_events_v1_pkey PRIMARY KEY (company_id, meeting_id, revision);


--

-- Name: cipa_minutes_shares_v1 cipa_minutes_shares_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_shares_v1
    ADD CONSTRAINT cipa_minutes_shares_v1_pkey PRIMARY KEY (company_id, meeting_id);


--

-- Name: cipa_minutes_signatures_v1 cipa_minutes_signatures_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_signatures_v1
    ADD CONSTRAINT cipa_minutes_signatures_v1_pkey PRIMARY KEY (company_id, meeting_id, minutes_revision, member_id);


--

-- Name: cipa_minutes_v1 cipa_minutes_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_v1
    ADD CONSTRAINT cipa_minutes_v1_pkey PRIMARY KEY (company_id, meeting_id, revision);


--

-- Name: cipa_profile_photos_v1 cipa_profile_photos_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_profile_photos_v1
    ADD CONSTRAINT cipa_profile_photos_v1_pkey PRIMARY KEY (company_id, mandate_id, member_id);


--

-- Name: cipa_recommendation_history_v1 cipa_recommendation_history_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_recommendation_history_v1
    ADD CONSTRAINT cipa_recommendation_history_v1_pkey PRIMARY KEY (company_id, observation_id, review_id);


--

-- Name: cipa_work_action_events_v1 cipa_work_action_events_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_work_action_events_v1
    ADD CONSTRAINT cipa_work_action_events_v1_pkey PRIMARY KEY (company_id, action_id, revision);


--

-- Name: cipa_work_actions_v1 cipa_work_actions_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_work_actions_v1
    ADD CONSTRAINT cipa_work_actions_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: companies companies_cnpj_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.companies
    ADD CONSTRAINT companies_cnpj_key UNIQUE (cnpj);


--

-- Name: companies companies_legacy_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.companies
    ADD CONSTRAINT companies_legacy_id_key UNIQUE (legacy_id);


--

-- Name: companies companies_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.companies
    ADD CONSTRAINT companies_pkey PRIMARY KEY (id);


--

-- Name: correction_media_objects_v1 correction_media_objects_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.correction_media_objects_v1
    ADD CONSTRAINT correction_media_objects_v1_pkey PRIMARY KEY (company_id, correction_id, kind);


--

-- Name: corrections corrections_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.corrections
    ADD CONSTRAINT corrections_pkey PRIMARY KEY (company_id, id);


--

-- Name: device_records device_records_company_id_server_version_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.device_records
    ADD CONSTRAINT device_records_company_id_server_version_key UNIQUE (company_id, server_version);


--

-- Name: device_records device_records_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.device_records
    ADD CONSTRAINT device_records_pkey PRIMARY KEY (company_id, table_name, record_id);


--

-- Name: documents documents_object_key_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.documents
    ADD CONSTRAINT documents_object_key_key UNIQUE (object_key);


--

-- Name: documents documents_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.documents
    ADD CONSTRAINT documents_pkey PRIMARY KEY (company_id, id);


--

-- Name: epi_catalog epi_catalog_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_catalog
    ADD CONSTRAINT epi_catalog_pkey PRIMARY KEY (company_id, id);


--

-- Name: epi_deliveries epi_deliveries_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_deliveries
    ADD CONSTRAINT epi_deliveries_pkey PRIMARY KEY (company_id, id);


--

-- Name: epi_movements epi_movements_company_id_delivery_id_epi_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_movements
    ADD CONSTRAINT epi_movements_company_id_delivery_id_epi_id_key UNIQUE (company_id, delivery_id, epi_id);


--

-- Name: epi_movements epi_movements_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_movements
    ADD CONSTRAINT epi_movements_pkey PRIMARY KEY (company_id, id);


--

-- Name: external_finding_photos_v1 external_finding_photos_v1_company_id_finding_id_sha256_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_finding_photos_v1
    ADD CONSTRAINT external_finding_photos_v1_company_id_finding_id_sha256_key UNIQUE (company_id, finding_id, sha256);


--

-- Name: external_finding_photos_v1 external_finding_photos_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_finding_photos_v1
    ADD CONSTRAINT external_finding_photos_v1_pkey PRIMARY KEY (company_id, finding_id, asset_id);


--

-- Name: external_photo_objects_v1 external_photo_objects_v1_object_key_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_photo_objects_v1
    ADD CONSTRAINT external_photo_objects_v1_object_key_key UNIQUE (object_key);


--

-- Name: external_photo_objects_v1 external_photo_objects_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_photo_objects_v1
    ADD CONSTRAINT external_photo_objects_v1_pkey PRIMARY KEY (company_id, finding_id, asset_id);


--

-- Name: external_report_object_reservations_v1 external_report_object_reservations_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_report_object_reservations_v1
    ADD CONSTRAINT external_report_object_reservations_v1_pkey PRIMARY KEY (company_id, report_id);


--

-- Name: external_report_objects_v1 external_report_objects_v1_object_key_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_report_objects_v1
    ADD CONSTRAINT external_report_objects_v1_object_key_key UNIQUE (object_key);


--

-- Name: external_report_objects_v1 external_report_objects_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_report_objects_v1
    ADD CONSTRAINT external_report_objects_v1_pkey PRIMARY KEY (company_id, report_id);


--

-- Name: external_reports_v1 external_reports_v1_company_id_sha256_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_reports_v1
    ADD CONSTRAINT external_reports_v1_company_id_sha256_key UNIQUE (company_id, sha256);


--

-- Name: external_reports_v1 external_reports_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_reports_v1
    ADD CONSTRAINT external_reports_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: finding_action_assignments_v1 finding_action_assignments_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.finding_action_assignments_v1
    ADD CONSTRAINT finding_action_assignments_v1_pkey PRIMARY KEY (company_id, finding_id);


--

-- Name: finding_correction_photos_v1 finding_correction_photos_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.finding_correction_photos_v1
    ADD CONSTRAINT finding_correction_photos_v1_pkey PRIMARY KEY (company_id, correction_id, kind);


--

-- Name: findings findings_company_id_legacy_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.findings
    ADD CONSTRAINT findings_company_id_legacy_id_key UNIQUE (company_id, legacy_id);


--

-- Name: findings findings_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.findings
    ADD CONSTRAINT findings_pkey PRIMARY KEY (company_id, id);


--

-- Name: identities identities_auth_subject_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.identities
    ADD CONSTRAINT identities_auth_subject_key UNIQUE (auth_subject);


--

-- Name: identities identities_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.identities
    ADD CONSTRAINT identities_pkey PRIMARY KEY (id);


--

-- Name: inspections inspections_company_id_legacy_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.inspections
    ADD CONSTRAINT inspections_company_id_legacy_id_key UNIQUE (company_id, legacy_id);


--

-- Name: inspections inspections_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.inspections
    ADD CONSTRAINT inspections_pkey PRIMARY KEY (company_id, id);


--

-- Name: internal_media_objects_v1 internal_media_objects_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.internal_media_objects_v1
    ADD CONSTRAINT internal_media_objects_v1_pkey PRIMARY KEY (company_id, record_id, kind, asset_id);


--

-- Name: knowledge_models knowledge_models_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.knowledge_models
    ADD CONSTRAINT knowledge_models_pkey PRIMARY KEY (id);


--

-- Name: legacy_user_access legacy_user_access_legacy_user_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.legacy_user_access
    ADD CONSTRAINT legacy_user_access_legacy_user_id_key UNIQUE (legacy_user_id);


--

-- Name: legacy_user_access legacy_user_access_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.legacy_user_access
    ADD CONSTRAINT legacy_user_access_pkey PRIMARY KEY (identity_id);


--

-- Name: management_snapshot_drafts_v1 management_snapshot_drafts_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.management_snapshot_drafts_v1
    ADD CONSTRAINT management_snapshot_drafts_v1_pkey PRIMARY KEY (company_id, owner_id);


--

-- Name: memberships memberships_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.memberships
    ADD CONSTRAINT memberships_pkey PRIMARY KEY (company_id, identity_id);


--

-- Name: messages messages_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (company_id, id);


--

-- Name: native_login_limits_v1 native_login_limits_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.native_login_limits_v1
    ADD CONSTRAINT native_login_limits_v1_pkey PRIMARY KEY (bucket);


--

-- Name: operational_drafts_v1 operational_drafts_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_drafts_v1
    ADD CONSTRAINT operational_drafts_v1_pkey PRIMARY KEY (company_id, owner_id, kind, draft_id);


--

-- Name: operational_task_events operational_task_events_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_task_events
    ADD CONSTRAINT operational_task_events_pkey PRIMARY KEY (id);


--

-- Name: operational_tasks operational_tasks_created_by_request_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_tasks
    ADD CONSTRAINT operational_tasks_created_by_request_id_key UNIQUE (created_by, request_id);


--

-- Name: operational_tasks operational_tasks_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_tasks
    ADD CONSTRAINT operational_tasks_pkey PRIMARY KEY (id);


--

-- Name: original_ai_budget_v1 original_ai_budget_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_ai_budget_v1
    ADD CONSTRAINT original_ai_budget_v1_pkey PRIMARY KEY (bucket);


--

-- Name: original_alert_receipts_v1 original_alert_receipts_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_alert_receipts_v1
    ADD CONSTRAINT original_alert_receipts_v1_pkey PRIMARY KEY (identity_id, company_id, notification_id);


--

-- Name: original_client_panel_access_v1 original_client_panel_access_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_client_panel_access_v1
    ADD CONSTRAINT original_client_panel_access_v1_pkey PRIMARY KEY (company_id);


--

-- Name: original_company_enrollment_v1 original_company_enrollment_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_company_enrollment_v1
    ADD CONSTRAINT original_company_enrollment_v1_pkey PRIMARY KEY (company_id);


--

-- Name: original_contract_visits_v1 original_contract_visits_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_contract_visits_v1
    ADD CONSTRAINT original_contract_visits_v1_pkey PRIMARY KEY (company_id, inspection_id);


--

-- Name: original_conversation_seen_v1 original_conversation_seen_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_conversation_seen_v1
    ADD CONSTRAINT original_conversation_seen_v1_pkey PRIMARY KEY (company_id, identity_id, topic_id);


--

-- Name: original_panel_archive_events_v1 original_panel_archive_events_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_archive_events_v1
    ADD CONSTRAINT original_panel_archive_events_v1_pkey PRIMARY KEY (id);


--

-- Name: original_panel_archive_v1 original_panel_archive_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_archive_v1
    ADD CONSTRAINT original_panel_archive_v1_pkey PRIMARY KEY (company_id);


--

-- Name: original_panel_sessions_v1 original_panel_sessions_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_sessions_v1
    ADD CONSTRAINT original_panel_sessions_v1_pkey PRIMARY KEY (token_hash);


--

-- Name: original_plan_drafts_v1 original_plan_drafts_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_plan_drafts_v1
    ADD CONSTRAINT original_plan_drafts_v1_pkey PRIMARY KEY (company_id, finding_id, identity_id, kind);


--

-- Name: original_report_email_log_v1 original_report_email_log_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_report_email_log_v1
    ADD CONSTRAINT original_report_email_log_v1_pkey PRIMARY KEY (actor_id, company_id, request_id);


--

-- Name: original_technician_enrollment_v1 original_technician_enrollment_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_technician_enrollment_v1
    ADD CONSTRAINT original_technician_enrollment_v1_pkey PRIMARY KEY (identity_id);


--

-- Name: original_technician_invites_v1 original_technician_invites_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_technician_invites_v1
    ADD CONSTRAINT original_technician_invites_v1_pkey PRIMARY KEY (id);


--

-- Name: original_validity_register_v1 original_validity_register_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_validity_register_v1
    ADD CONSTRAINT original_validity_register_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: original_visit_agenda_v1 original_visit_agenda_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_visit_agenda_v1
    ADD CONSTRAINT original_visit_agenda_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: original_visit_contracts_v1 original_visit_contracts_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_visit_contracts_v1
    ADD CONSTRAINT original_visit_contracts_v1_pkey PRIMARY KEY (company_id, id);


--

-- Name: panel_update_email_oidc_runs_v1 panel_update_email_oidc_runs_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_oidc_runs_v1
    ADD CONSTRAINT panel_update_email_oidc_runs_v1_pkey PRIMARY KEY (run_key);


--

-- Name: panel_update_email_queue_v1 panel_update_email_queue_v1_company_id_recipient_id_bucket_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_queue_v1
    ADD CONSTRAINT panel_update_email_queue_v1_company_id_recipient_id_bucket_key UNIQUE (company_id, recipient_id, bucket);


--

-- Name: panel_update_email_queue_v1 panel_update_email_queue_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_queue_v1
    ADD CONSTRAINT panel_update_email_queue_v1_pkey PRIMARY KEY (id);


--

-- Name: panel_update_email_setting_events_v1 panel_update_email_setting_events_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_setting_events_v1
    ADD CONSTRAINT panel_update_email_setting_events_v1_pkey PRIMARY KEY (id);


--

-- Name: panel_update_email_settings_v1 panel_update_email_settings_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_settings_v1
    ADD CONSTRAINT panel_update_email_settings_v1_pkey PRIMARY KEY (company_id);


--

-- Name: panel_update_email_worker_health_v1 panel_update_email_worker_health_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_worker_health_v1
    ADD CONSTRAINT panel_update_email_worker_health_v1_pkey PRIMARY KEY (singleton);


--

-- Name: periodic_report_settings periodic_report_settings_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.periodic_report_settings
    ADD CONSTRAINT periodic_report_settings_pkey PRIMARY KEY (company_id);


--

-- Name: portal_media_links_v1 portal_media_links_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.portal_media_links_v1
    ADD CONSTRAINT portal_media_links_v1_pkey PRIMARY KEY (company_id, inspection_id, kind, asset_id);


--

-- Name: private_media_pilot_v1 private_media_pilot_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.private_media_pilot_v1
    ADD CONSTRAINT private_media_pilot_v1_pkey PRIMARY KEY (company_id, record_id, kind, asset_id);


--

-- Name: r2_shadow_receipts_v1 r2_shadow_receipts_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.r2_shadow_receipts_v1
    ADD CONSTRAINT r2_shadow_receipts_v1_pkey PRIMARY KEY (company_id, object_key);


--

-- Name: ronda_private_media_v1 ronda_private_media_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.ronda_private_media_v1
    ADD CONSTRAINT ronda_private_media_v1_pkey PRIMARY KEY (company_id, record_id, asset_id);


--

-- Name: sync_operations sync_operations_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.sync_operations
    ADD CONSTRAINT sync_operations_pkey PRIMARY KEY (company_id, actor_id, operation_id);


--

-- Name: treatment_events treatment_events_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_events
    ADD CONSTRAINT treatment_events_pkey PRIMARY KEY (company_id, topic_id, request_id);


--

-- Name: treatment_notification_preferences treatment_notification_preferences_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_notification_preferences
    ADD CONSTRAINT treatment_notification_preferences_pkey PRIMARY KEY (company_id, identity_id);


--

-- Name: treatment_notification_queue treatment_notification_queue_company_id_topic_id_request_id_key; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_notification_queue
    ADD CONSTRAINT treatment_notification_queue_company_id_topic_id_request_id_key UNIQUE (company_id, topic_id, request_id, recipient_id);


--

-- Name: treatment_notification_queue treatment_notification_queue_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_notification_queue
    ADD CONSTRAINT treatment_notification_queue_pkey PRIMARY KEY (id);


--

-- Name: web_sync_company_gate_v1 web_sync_company_gate_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.web_sync_company_gate_v1
    ADD CONSTRAINT web_sync_company_gate_v1_pkey PRIMARY KEY (company_id);


--

-- Name: worksite_followup_multi_v1 worksite_followup_multi_v1_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.worksite_followup_multi_v1
    ADD CONSTRAINT worksite_followup_multi_v1_pkey PRIMARY KEY (company_id, worksite_id);


--

-- Name: worksite_followup worksite_followup_pkey; Type: CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.worksite_followup
    ADD CONSTRAINT worksite_followup_pkey PRIMARY KEY (company_id);


--

-- Name: audit_timeline_idx; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX audit_timeline_idx ON auditar_sst.audit_events USING btree (company_id, entity_id, created_at);


--

-- Name: business_groups_name_unique; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE UNIQUE INDEX business_groups_name_unique ON auditar_sst.business_groups USING btree (lower(name)) WHERE active;


--

-- Name: cipa_mandates_active_establishment_v1; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE UNIQUE INDEX cipa_mandates_active_establishment_v1 ON auditar_sst.cipa_mandates_v1 USING btree (company_id, establishment_key) WHERE (status = 'active'::text);


--

-- Name: external_reports_followup_parent_v1; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX external_reports_followup_parent_v1 ON auditar_sst.external_reports_v1 USING btree (company_id, inspection_id) WHERE (status = 'published'::text);


--

-- Name: findings_followup_parent_v1; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX findings_followup_parent_v1 ON auditar_sst.findings USING btree (company_id, inspection_id) WHERE (status <> 'archived'::text);


--

-- Name: findings_queue_idx; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX findings_queue_idx ON auditar_sst.findings USING btree (company_id, status, due_at);


--

-- Name: findings_sync_idx; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX findings_sync_idx ON auditar_sst.findings USING btree (company_id, updated_at, id);


--

-- Name: inspections_followup_date_v1; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX inspections_followup_date_v1 ON auditar_sst.inspections USING btree (company_id, inspected_at, id) WHERE (status = 'published'::text);


--

-- Name: inspections_sync_idx; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX inspections_sync_idx ON auditar_sst.inspections USING btree (company_id, updated_at, id);


--

-- Name: original_panel_sessions_v1_identity_expiry; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX original_panel_sessions_v1_identity_expiry ON auditar_sst.original_panel_sessions_v1 USING btree (identity_id, expires_at);


--

-- Name: original_technician_invite_pending_email_v1; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE UNIQUE INDEX original_technician_invite_pending_email_v1 ON auditar_sst.original_technician_invites_v1 USING btree (email) WHERE (status = 'pending'::text);


--

-- Name: original_visit_agenda_technician_v1; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX original_visit_agenda_technician_v1 ON auditar_sst.original_visit_agenda_v1 USING btree (technician_id, starts_at) WHERE (status = 'scheduled'::text);


--

-- Name: original_visit_agenda_time_v1; Type: INDEX; Schema: auditar_sst; Owner: neondb_owner
--

CREATE INDEX original_visit_agenda_time_v1 ON auditar_sst.original_visit_agenda_v1 USING btree (company_id, starts_at);


--

-- Name: corrections panel_update_email_v1; Type: TRIGGER; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.corrections FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();


--

-- Name: finding_action_assignments_v1 panel_update_email_v1; Type: TRIGGER; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.finding_action_assignments_v1 FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();


--

-- Name: findings panel_update_email_v1; Type: TRIGGER; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.findings FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();


--

-- Name: inspections panel_update_email_v1; Type: TRIGGER; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TRIGGER panel_update_email_v1 AFTER INSERT OR UPDATE ON auditar_sst.inspections FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();


--

-- Name: portal_media_links_v1 panel_update_email_v1; Type: TRIGGER; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TRIGGER panel_update_email_v1 AFTER INSERT ON auditar_sst.portal_media_links_v1 FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();


--

-- Name: treatment_events panel_update_email_v1; Type: TRIGGER; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TRIGGER panel_update_email_v1 AFTER INSERT ON auditar_sst.treatment_events FOR EACH ROW EXECUTE FUNCTION auditar_sst.panel_update_email_trigger_v1();


--

-- Name: treatment_events treatment_notification_enqueue; Type: TRIGGER; Schema: auditar_sst; Owner: neondb_owner
--

CREATE TRIGGER treatment_notification_enqueue AFTER INSERT ON auditar_sst.treatment_events FOR EACH ROW EXECUTE FUNCTION auditar_sst.enqueue_treatment_notification();


--

-- Name: admin_auth_rebind_audit_v1 admin_auth_rebind_audit_v1_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.admin_auth_rebind_audit_v1
    ADD CONSTRAINT admin_auth_rebind_audit_v1_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: audit_events audit_events_company_id_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.audit_events
    ADD CONSTRAINT audit_events_company_id_actor_id_fkey FOREIGN KEY (company_id, actor_id) REFERENCES auditar_sst.memberships(company_id, identity_id);


--

-- Name: audit_events audit_events_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.audit_events
    ADD CONSTRAINT audit_events_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: business_units business_units_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.business_units
    ADD CONSTRAINT business_units_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: business_units business_units_group_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.business_units
    ADD CONSTRAINT business_units_group_id_fkey FOREIGN KEY (group_id) REFERENCES auditar_sst.business_groups(id);


--

-- Name: cipa_attendance_audit_v1 cipa_attendance_audit_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_audit_v1
    ADD CONSTRAINT cipa_attendance_audit_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_attendance_audit_v1 cipa_attendance_audit_v1_company_id_meeting_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_audit_v1
    ADD CONSTRAINT cipa_attendance_audit_v1_company_id_meeting_id_fkey FOREIGN KEY (company_id, meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id, id);


--

-- Name: cipa_attendance_v1 cipa_attendance_v1_checked_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_v1
    ADD CONSTRAINT cipa_attendance_v1_checked_by_fkey FOREIGN KEY (checked_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_attendance_v1 cipa_attendance_v1_company_id_mandate_id_member_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_v1
    ADD CONSTRAINT cipa_attendance_v1_company_id_mandate_id_member_id_fkey FOREIGN KEY (company_id, mandate_id, member_id) REFERENCES auditar_sst.cipa_member_links(company_id, mandate_id, id);


--

-- Name: cipa_attendance_v1 cipa_attendance_v1_company_id_meeting_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_v1
    ADD CONSTRAINT cipa_attendance_v1_company_id_meeting_id_fkey FOREIGN KEY (company_id, meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id, id);


--

-- Name: cipa_attendance_validators_v1 cipa_attendance_validators_v1_assigned_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_validators_v1
    ADD CONSTRAINT cipa_attendance_validators_v1_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_attendance_validators_v1 cipa_attendance_validators_v1_company_id_mandate_id_member_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_validators_v1
    ADD CONSTRAINT cipa_attendance_validators_v1_company_id_mandate_id_member_fkey FOREIGN KEY (company_id, mandate_id, member_id) REFERENCES auditar_sst.cipa_member_links(company_id, mandate_id, id);


--

-- Name: cipa_attendance_validators_v1 cipa_attendance_validators_v1_company_id_meeting_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_attendance_validators_v1
    ADD CONSTRAINT cipa_attendance_validators_v1_company_id_meeting_id_fkey FOREIGN KEY (company_id, meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id, id);


--

-- Name: cipa_ballot_candidates cipa_ballot_candidates_election_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_candidates
    ADD CONSTRAINT cipa_ballot_candidates_election_id_fkey FOREIGN KEY (election_id) REFERENCES auditar_sst.cipa_ballot_elections(id);


--

-- Name: cipa_ballot_elections cipa_ballot_elections_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_elections
    ADD CONSTRAINT cipa_ballot_elections_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: cipa_ballot_voters cipa_ballot_voters_election_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_voters
    ADD CONSTRAINT cipa_ballot_voters_election_id_fkey FOREIGN KEY (election_id) REFERENCES auditar_sst.cipa_ballot_elections(id);


--

-- Name: cipa_ballot_votes cipa_ballot_votes_election_id_candidate_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_ballot_votes
    ADD CONSTRAINT cipa_ballot_votes_election_id_candidate_id_fkey FOREIGN KEY (election_id, candidate_id) REFERENCES auditar_sst.cipa_ballot_candidates(election_id, id);


--

-- Name: cipa_correction_photos_v1 cipa_correction_photos_v1_report_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_photos_v1
    ADD CONSTRAINT cipa_correction_photos_v1_report_id_fkey FOREIGN KEY (report_id) REFERENCES auditar_sst.cipa_correction_reports_v1(id);


--

-- Name: cipa_correction_photos_v1 cipa_correction_photos_v1_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_photos_v1
    ADD CONSTRAINT cipa_correction_photos_v1_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_correction_reports_v1 cipa_correction_reports_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_reports_v1
    ADD CONSTRAINT cipa_correction_reports_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: cipa_correction_reports_v1 cipa_correction_reports_v1_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_reports_v1
    ADD CONSTRAINT cipa_correction_reports_v1_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_correction_reports_v1 cipa_correction_reports_v1_member_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_reports_v1
    ADD CONSTRAINT cipa_correction_reports_v1_member_id_fkey FOREIGN KEY (member_id) REFERENCES auditar_sst.cipa_member_links(id);


--

-- Name: cipa_correction_reports_v1 cipa_correction_reports_v1_observation_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_correction_reports_v1
    ADD CONSTRAINT cipa_correction_reports_v1_observation_id_fkey FOREIGN KEY (observation_id) REFERENCES auditar_sst.cipa_member_observations(id);


--

-- Name: cipa_inspection_schedule_events_v1 cipa_inspection_schedule_events_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedule_events_v1
    ADD CONSTRAINT cipa_inspection_schedule_events_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_inspection_schedule_events_v1 cipa_inspection_schedule_events_v1_company_id_schedule_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedule_events_v1
    ADD CONSTRAINT cipa_inspection_schedule_events_v1_company_id_schedule_id_fkey FOREIGN KEY (company_id, schedule_id) REFERENCES auditar_sst.cipa_inspection_schedules_v1(company_id, id);


--

-- Name: cipa_inspection_schedules_v1 cipa_inspection_schedules_v1_company_id_mandate_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedules_v1
    ADD CONSTRAINT cipa_inspection_schedules_v1_company_id_mandate_id_fkey FOREIGN KEY (company_id, mandate_id) REFERENCES auditar_sst.cipa_mandates_v1(company_id, id);


--

-- Name: cipa_inspection_schedules_v1 cipa_inspection_schedules_v1_company_id_mandate_id_member__fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedules_v1
    ADD CONSTRAINT cipa_inspection_schedules_v1_company_id_mandate_id_member__fkey FOREIGN KEY (company_id, mandate_id, member_id) REFERENCES auditar_sst.cipa_member_links(company_id, mandate_id, id);


--

-- Name: cipa_inspection_schedules_v1 cipa_inspection_schedules_v1_observation_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedules_v1
    ADD CONSTRAINT cipa_inspection_schedules_v1_observation_id_fkey FOREIGN KEY (observation_id) REFERENCES auditar_sst.cipa_member_observations(id);


--

-- Name: cipa_inspection_schedules_v1 cipa_inspection_schedules_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_inspection_schedules_v1
    ADD CONSTRAINT cipa_inspection_schedules_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_mandates_v1 cipa_mandates_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_mandates_v1
    ADD CONSTRAINT cipa_mandates_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: cipa_mandates_v1 cipa_mandates_v1_election_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_mandates_v1
    ADD CONSTRAINT cipa_mandates_v1_election_id_fkey FOREIGN KEY (election_id) REFERENCES auditar_sst.cipa_ballot_elections(id);


--

-- Name: cipa_mandates_v1 cipa_mandates_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_mandates_v1
    ADD CONSTRAINT cipa_mandates_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_meetings_v1 cipa_meetings_v1_company_id_mandate_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_meetings_v1
    ADD CONSTRAINT cipa_meetings_v1_company_id_mandate_id_fkey FOREIGN KEY (company_id, mandate_id) REFERENCES auditar_sst.cipa_mandates_v1(company_id, id);


--

-- Name: cipa_meetings_v1 cipa_meetings_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_meetings_v1
    ADD CONSTRAINT cipa_meetings_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_member_links cipa_member_links_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_links
    ADD CONSTRAINT cipa_member_links_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: cipa_member_links cipa_member_links_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_links
    ADD CONSTRAINT cipa_member_links_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_member_observations cipa_member_observations_company_id_mandate_id_member_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_observations
    ADD CONSTRAINT cipa_member_observations_company_id_mandate_id_member_id_fkey FOREIGN KEY (company_id, mandate_id, member_id) REFERENCES auditar_sst.cipa_member_links(company_id, mandate_id, id);


--

-- Name: cipa_member_observations cipa_member_observations_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_observations
    ADD CONSTRAINT cipa_member_observations_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_member_profile_events_v1 cipa_member_profile_events_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_profile_events_v1
    ADD CONSTRAINT cipa_member_profile_events_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_member_profile_events_v1 cipa_member_profile_events_v1_company_id_mandate_id_member_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_profile_events_v1
    ADD CONSTRAINT cipa_member_profile_events_v1_company_id_mandate_id_member_fkey FOREIGN KEY (company_id, mandate_id, member_id) REFERENCES auditar_sst.cipa_member_profiles_v1(company_id, mandate_id, member_id);


--

-- Name: cipa_member_profiles_v1 cipa_member_profiles_v1_company_id_mandate_id_member_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_profiles_v1
    ADD CONSTRAINT cipa_member_profiles_v1_company_id_mandate_id_member_id_fkey FOREIGN KEY (company_id, mandate_id, member_id) REFERENCES auditar_sst.cipa_member_links(company_id, mandate_id, id);


--

-- Name: cipa_member_profiles_v1 cipa_member_profiles_v1_confirmed_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_member_profiles_v1
    ADD CONSTRAINT cipa_member_profiles_v1_confirmed_by_fkey FOREIGN KEY (confirmed_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_minutes_receipts_v1 cipa_minutes_receipts_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_receipts_v1
    ADD CONSTRAINT cipa_minutes_receipts_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_minutes_receipts_v1 cipa_minutes_receipts_v1_company_id_meeting_id_minutes_rev_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_receipts_v1
    ADD CONSTRAINT cipa_minutes_receipts_v1_company_id_meeting_id_minutes_rev_fkey FOREIGN KEY (company_id, meeting_id, minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id, meeting_id, revision);


--

-- Name: cipa_minutes_receipts_v1 cipa_minutes_receipts_v1_member_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_receipts_v1
    ADD CONSTRAINT cipa_minutes_receipts_v1_member_id_fkey FOREIGN KEY (member_id) REFERENCES auditar_sst.cipa_member_links(id);


--

-- Name: cipa_minutes_share_events_v1 cipa_minutes_share_events_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_share_events_v1
    ADD CONSTRAINT cipa_minutes_share_events_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_minutes_share_events_v1 cipa_minutes_share_events_v1_company_id_meeting_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_share_events_v1
    ADD CONSTRAINT cipa_minutes_share_events_v1_company_id_meeting_id_fkey FOREIGN KEY (company_id, meeting_id) REFERENCES auditar_sst.cipa_minutes_shares_v1(company_id, meeting_id);


--

-- Name: cipa_minutes_shares_v1 cipa_minutes_shares_v1_changed_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_shares_v1
    ADD CONSTRAINT cipa_minutes_shares_v1_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_minutes_shares_v1 cipa_minutes_shares_v1_company_id_meeting_id_minutes_revis_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_shares_v1
    ADD CONSTRAINT cipa_minutes_shares_v1_company_id_meeting_id_minutes_revis_fkey FOREIGN KEY (company_id, meeting_id, minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id, meeting_id, revision);


--

-- Name: cipa_minutes_signatures_v1 cipa_minutes_signatures_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_signatures_v1
    ADD CONSTRAINT cipa_minutes_signatures_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_minutes_signatures_v1 cipa_minutes_signatures_v1_company_id_meeting_id_minutes_r_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_signatures_v1
    ADD CONSTRAINT cipa_minutes_signatures_v1_company_id_meeting_id_minutes_r_fkey FOREIGN KEY (company_id, meeting_id, minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id, meeting_id, revision);


--

-- Name: cipa_minutes_signatures_v1 cipa_minutes_signatures_v1_member_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_signatures_v1
    ADD CONSTRAINT cipa_minutes_signatures_v1_member_id_fkey FOREIGN KEY (member_id) REFERENCES auditar_sst.cipa_member_links(id);


--

-- Name: cipa_minutes_v1 cipa_minutes_v1_author_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_v1
    ADD CONSTRAINT cipa_minutes_v1_author_id_fkey FOREIGN KEY (author_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_minutes_v1 cipa_minutes_v1_company_id_meeting_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_minutes_v1
    ADD CONSTRAINT cipa_minutes_v1_company_id_meeting_id_fkey FOREIGN KEY (company_id, meeting_id) REFERENCES auditar_sst.cipa_meetings_v1(company_id, id);


--

-- Name: cipa_profile_photos_v1 cipa_profile_photos_v1_company_id_mandate_id_member_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_profile_photos_v1
    ADD CONSTRAINT cipa_profile_photos_v1_company_id_mandate_id_member_id_fkey FOREIGN KEY (company_id, mandate_id, member_id) REFERENCES auditar_sst.cipa_member_profiles_v1(company_id, mandate_id, member_id);


--

-- Name: cipa_profile_photos_v1 cipa_profile_photos_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_profile_photos_v1
    ADD CONSTRAINT cipa_profile_photos_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_recommendation_history_v1 cipa_recommendation_history_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_recommendation_history_v1
    ADD CONSTRAINT cipa_recommendation_history_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_recommendation_history_v1 cipa_recommendation_history_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_recommendation_history_v1
    ADD CONSTRAINT cipa_recommendation_history_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: cipa_recommendation_history_v1 cipa_recommendation_history_v1_observation_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_recommendation_history_v1
    ADD CONSTRAINT cipa_recommendation_history_v1_observation_id_fkey FOREIGN KEY (observation_id) REFERENCES auditar_sst.cipa_member_observations(id);


--

-- Name: cipa_work_action_events_v1 cipa_work_action_events_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_work_action_events_v1
    ADD CONSTRAINT cipa_work_action_events_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: cipa_work_action_events_v1 cipa_work_action_events_v1_company_id_action_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_work_action_events_v1
    ADD CONSTRAINT cipa_work_action_events_v1_company_id_action_id_fkey FOREIGN KEY (company_id, action_id) REFERENCES auditar_sst.cipa_work_actions_v1(company_id, id);


--

-- Name: cipa_work_actions_v1 cipa_work_actions_v1_company_id_mandate_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_work_actions_v1
    ADD CONSTRAINT cipa_work_actions_v1_company_id_mandate_id_fkey FOREIGN KEY (company_id, mandate_id) REFERENCES auditar_sst.cipa_mandates_v1(company_id, id);


--

-- Name: cipa_work_actions_v1 cipa_work_actions_v1_company_id_meeting_id_minutes_revisio_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_work_actions_v1
    ADD CONSTRAINT cipa_work_actions_v1_company_id_meeting_id_minutes_revisio_fkey FOREIGN KEY (company_id, meeting_id, minutes_revision) REFERENCES auditar_sst.cipa_minutes_v1(company_id, meeting_id, revision);


--

-- Name: cipa_work_actions_v1 cipa_work_actions_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.cipa_work_actions_v1
    ADD CONSTRAINT cipa_work_actions_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: correction_media_objects_v1 correction_media_objects_v1_company_id_correction_id_kind_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.correction_media_objects_v1
    ADD CONSTRAINT correction_media_objects_v1_company_id_correction_id_kind_fkey FOREIGN KEY (company_id, correction_id, kind) REFERENCES auditar_sst.finding_correction_photos_v1(company_id, correction_id, kind);


--

-- Name: correction_media_objects_v1 correction_media_objects_v1_reserved_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.correction_media_objects_v1
    ADD CONSTRAINT correction_media_objects_v1_reserved_by_fkey FOREIGN KEY (reserved_by) REFERENCES auditar_sst.identities(id);


--

-- Name: correction_media_objects_v1 correction_media_objects_v1_verified_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.correction_media_objects_v1
    ADD CONSTRAINT correction_media_objects_v1_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES auditar_sst.identities(id);


--

-- Name: corrections corrections_company_id_finding_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.corrections
    ADD CONSTRAINT corrections_company_id_finding_id_fkey FOREIGN KEY (company_id, finding_id) REFERENCES auditar_sst.findings(company_id, id);


--

-- Name: corrections corrections_company_id_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.corrections
    ADD CONSTRAINT corrections_company_id_reviewed_by_fkey FOREIGN KEY (company_id, reviewed_by) REFERENCES auditar_sst.memberships(company_id, identity_id);


--

-- Name: corrections corrections_company_id_submitted_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.corrections
    ADD CONSTRAINT corrections_company_id_submitted_by_fkey FOREIGN KEY (company_id, submitted_by) REFERENCES auditar_sst.memberships(company_id, identity_id);


--

-- Name: device_records device_records_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.device_records
    ADD CONSTRAINT device_records_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: device_records device_records_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.device_records
    ADD CONSTRAINT device_records_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: documents documents_company_id_correction_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.documents
    ADD CONSTRAINT documents_company_id_correction_id_fkey FOREIGN KEY (company_id, correction_id) REFERENCES auditar_sst.corrections(company_id, id);


--

-- Name: documents documents_company_id_finding_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.documents
    ADD CONSTRAINT documents_company_id_finding_id_fkey FOREIGN KEY (company_id, finding_id) REFERENCES auditar_sst.findings(company_id, id);


--

-- Name: documents documents_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.documents
    ADD CONSTRAINT documents_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: documents documents_company_id_inspection_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.documents
    ADD CONSTRAINT documents_company_id_inspection_id_fkey FOREIGN KEY (company_id, inspection_id) REFERENCES auditar_sst.inspections(company_id, id);


--

-- Name: documents documents_company_id_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.documents
    ADD CONSTRAINT documents_company_id_uploaded_by_fkey FOREIGN KEY (company_id, uploaded_by) REFERENCES auditar_sst.memberships(company_id, identity_id);


--

-- Name: epi_catalog epi_catalog_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_catalog
    ADD CONSTRAINT epi_catalog_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: epi_deliveries epi_deliveries_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_deliveries
    ADD CONSTRAINT epi_deliveries_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: epi_deliveries epi_deliveries_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_deliveries
    ADD CONSTRAINT epi_deliveries_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: epi_movements epi_movements_company_id_delivery_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_movements
    ADD CONSTRAINT epi_movements_company_id_delivery_id_fkey FOREIGN KEY (company_id, delivery_id) REFERENCES auditar_sst.epi_deliveries(company_id, id);


--

-- Name: epi_movements epi_movements_company_id_epi_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_movements
    ADD CONSTRAINT epi_movements_company_id_epi_id_fkey FOREIGN KEY (company_id, epi_id) REFERENCES auditar_sst.epi_catalog(company_id, id);


--

-- Name: epi_movements epi_movements_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.epi_movements
    ADD CONSTRAINT epi_movements_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: external_finding_photos_v1 external_finding_photos_v1_company_id_finding_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_finding_photos_v1
    ADD CONSTRAINT external_finding_photos_v1_company_id_finding_id_fkey FOREIGN KEY (company_id, finding_id) REFERENCES auditar_sst.findings(company_id, id);


--

-- Name: external_finding_photos_v1 external_finding_photos_v1_company_id_report_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_finding_photos_v1
    ADD CONSTRAINT external_finding_photos_v1_company_id_report_id_fkey FOREIGN KEY (company_id, report_id) REFERENCES auditar_sst.external_reports_v1(company_id, id);


--

-- Name: external_finding_photos_v1 external_finding_photos_v1_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_finding_photos_v1
    ADD CONSTRAINT external_finding_photos_v1_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: external_photo_objects_v1 external_photo_objects_v1_company_id_finding_id_asset_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_photo_objects_v1
    ADD CONSTRAINT external_photo_objects_v1_company_id_finding_id_asset_id_fkey FOREIGN KEY (company_id, finding_id, asset_id) REFERENCES auditar_sst.external_finding_photos_v1(company_id, finding_id, asset_id);


--

-- Name: external_photo_objects_v1 external_photo_objects_v1_reserved_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_photo_objects_v1
    ADD CONSTRAINT external_photo_objects_v1_reserved_by_fkey FOREIGN KEY (reserved_by) REFERENCES auditar_sst.identities(id);


--

-- Name: external_photo_objects_v1 external_photo_objects_v1_verified_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_photo_objects_v1
    ADD CONSTRAINT external_photo_objects_v1_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES auditar_sst.identities(id);


--

-- Name: external_report_object_reservations_v1 external_report_object_reservations_v1_reserved_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_report_object_reservations_v1
    ADD CONSTRAINT external_report_object_reservations_v1_reserved_by_fkey FOREIGN KEY (reserved_by) REFERENCES auditar_sst.identities(id);


--

-- Name: external_report_object_reservations_v1 external_report_object_reservations_v_company_id_report_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_report_object_reservations_v1
    ADD CONSTRAINT external_report_object_reservations_v_company_id_report_id_fkey FOREIGN KEY (company_id, report_id) REFERENCES auditar_sst.external_reports_v1(company_id, id);


--

-- Name: external_report_objects_v1 external_report_objects_v1_company_id_report_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_report_objects_v1
    ADD CONSTRAINT external_report_objects_v1_company_id_report_id_fkey FOREIGN KEY (company_id, report_id) REFERENCES auditar_sst.external_reports_v1(company_id, id);


--

-- Name: external_report_objects_v1 external_report_objects_v1_verified_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_report_objects_v1
    ADD CONSTRAINT external_report_objects_v1_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES auditar_sst.identities(id);


--

-- Name: external_reports_v1 external_reports_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_reports_v1
    ADD CONSTRAINT external_reports_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: external_reports_v1 external_reports_v1_company_id_inspection_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_reports_v1
    ADD CONSTRAINT external_reports_v1_company_id_inspection_id_fkey FOREIGN KEY (company_id, inspection_id) REFERENCES auditar_sst.inspections(company_id, id);


--

-- Name: external_reports_v1 external_reports_v1_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_reports_v1
    ADD CONSTRAINT external_reports_v1_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: external_reports_v1 external_reports_v1_published_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.external_reports_v1
    ADD CONSTRAINT external_reports_v1_published_by_fkey FOREIGN KEY (published_by) REFERENCES auditar_sst.identities(id);


--

-- Name: finding_action_assignments_v1 finding_action_assignments_v1_company_id_finding_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.finding_action_assignments_v1
    ADD CONSTRAINT finding_action_assignments_v1_company_id_finding_id_fkey FOREIGN KEY (company_id, finding_id) REFERENCES auditar_sst.findings(company_id, id);


--

-- Name: finding_action_assignments_v1 finding_action_assignments_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.finding_action_assignments_v1
    ADD CONSTRAINT finding_action_assignments_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: finding_correction_photos_v1 finding_correction_photos_v1_company_id_correction_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.finding_correction_photos_v1
    ADD CONSTRAINT finding_correction_photos_v1_company_id_correction_id_fkey FOREIGN KEY (company_id, correction_id) REFERENCES auditar_sst.corrections(company_id, id);


--

-- Name: findings findings_company_id_inspection_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.findings
    ADD CONSTRAINT findings_company_id_inspection_id_fkey FOREIGN KEY (company_id, inspection_id) REFERENCES auditar_sst.inspections(company_id, id);


--

-- Name: inspections inspections_company_id_author_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.inspections
    ADD CONSTRAINT inspections_company_id_author_id_fkey FOREIGN KEY (company_id, author_id) REFERENCES auditar_sst.memberships(company_id, identity_id);


--

-- Name: inspections inspections_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.inspections
    ADD CONSTRAINT inspections_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: internal_media_objects_v1 internal_media_objects_v1_company_id_record_id_kind_asset__fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.internal_media_objects_v1
    ADD CONSTRAINT internal_media_objects_v1_company_id_record_id_kind_asset__fkey FOREIGN KEY (company_id, record_id, kind, asset_id) REFERENCES auditar_sst.private_media_pilot_v1(company_id, record_id, kind, asset_id);


--

-- Name: internal_media_objects_v1 internal_media_objects_v1_reserved_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.internal_media_objects_v1
    ADD CONSTRAINT internal_media_objects_v1_reserved_by_fkey FOREIGN KEY (reserved_by) REFERENCES auditar_sst.identities(id);


--

-- Name: internal_media_objects_v1 internal_media_objects_v1_verified_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.internal_media_objects_v1
    ADD CONSTRAINT internal_media_objects_v1_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES auditar_sst.identities(id);


--

-- Name: knowledge_models knowledge_models_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.knowledge_models
    ADD CONSTRAINT knowledge_models_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: legacy_user_access legacy_user_access_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.legacy_user_access
    ADD CONSTRAINT legacy_user_access_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: management_snapshot_drafts_v1 management_snapshot_drafts_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.management_snapshot_drafts_v1
    ADD CONSTRAINT management_snapshot_drafts_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: management_snapshot_drafts_v1 management_snapshot_drafts_v1_owner_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.management_snapshot_drafts_v1
    ADD CONSTRAINT management_snapshot_drafts_v1_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auditar_sst.identities(id);


--

-- Name: memberships memberships_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.memberships
    ADD CONSTRAINT memberships_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: memberships memberships_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.memberships
    ADD CONSTRAINT memberships_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: messages messages_company_id_finding_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.messages
    ADD CONSTRAINT messages_company_id_finding_id_fkey FOREIGN KEY (company_id, finding_id) REFERENCES auditar_sst.findings(company_id, id);


--

-- Name: messages messages_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.messages
    ADD CONSTRAINT messages_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: messages messages_company_id_sender_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.messages
    ADD CONSTRAINT messages_company_id_sender_id_fkey FOREIGN KEY (company_id, sender_id) REFERENCES auditar_sst.memberships(company_id, identity_id);


--

-- Name: operational_drafts_v1 operational_drafts_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_drafts_v1
    ADD CONSTRAINT operational_drafts_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: operational_drafts_v1 operational_drafts_v1_owner_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_drafts_v1
    ADD CONSTRAINT operational_drafts_v1_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auditar_sst.identities(id);


--

-- Name: operational_task_events operational_task_events_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_task_events
    ADD CONSTRAINT operational_task_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: operational_task_events operational_task_events_task_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_task_events
    ADD CONSTRAINT operational_task_events_task_id_fkey FOREIGN KEY (task_id) REFERENCES auditar_sst.operational_tasks(id);


--

-- Name: operational_tasks operational_tasks_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_tasks
    ADD CONSTRAINT operational_tasks_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: operational_tasks operational_tasks_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_tasks
    ADD CONSTRAINT operational_tasks_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: operational_tasks operational_tasks_technician_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.operational_tasks
    ADD CONSTRAINT operational_tasks_technician_id_fkey FOREIGN KEY (technician_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_alert_receipts_v1 original_alert_receipts_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_alert_receipts_v1
    ADD CONSTRAINT original_alert_receipts_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id) ON DELETE CASCADE;


--

-- Name: original_alert_receipts_v1 original_alert_receipts_v1_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_alert_receipts_v1
    ADD CONSTRAINT original_alert_receipts_v1_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id) ON DELETE CASCADE;


--

-- Name: original_client_panel_access_v1 original_client_panel_access_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_client_panel_access_v1
    ADD CONSTRAINT original_client_panel_access_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_client_panel_access_v1 original_client_panel_access_v1_last_client_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_client_panel_access_v1
    ADD CONSTRAINT original_client_panel_access_v1_last_client_id_fkey FOREIGN KEY (last_client_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_company_enrollment_v1 original_company_enrollment_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_company_enrollment_v1
    ADD CONSTRAINT original_company_enrollment_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_company_enrollment_v1 original_company_enrollment_v1_enrolled_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_company_enrollment_v1
    ADD CONSTRAINT original_company_enrollment_v1_enrolled_by_fkey FOREIGN KEY (enrolled_by) REFERENCES auditar_sst.identities(id);


--

-- Name: original_contract_visits_v1 original_contract_visits_v1_company_id_contract_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_contract_visits_v1
    ADD CONSTRAINT original_contract_visits_v1_company_id_contract_id_fkey FOREIGN KEY (company_id, contract_id) REFERENCES auditar_sst.original_visit_contracts_v1(company_id, id);


--

-- Name: original_contract_visits_v1 original_contract_visits_v1_company_id_inspection_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_contract_visits_v1
    ADD CONSTRAINT original_contract_visits_v1_company_id_inspection_id_fkey FOREIGN KEY (company_id, inspection_id) REFERENCES auditar_sst.inspections(company_id, id);


--

-- Name: original_contract_visits_v1 original_contract_visits_v1_confirmed_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_contract_visits_v1
    ADD CONSTRAINT original_contract_visits_v1_confirmed_by_fkey FOREIGN KEY (confirmed_by) REFERENCES auditar_sst.identities(id);


--

-- Name: original_conversation_seen_v1 original_conversation_seen_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_conversation_seen_v1
    ADD CONSTRAINT original_conversation_seen_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_conversation_seen_v1 original_conversation_seen_v1_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_conversation_seen_v1
    ADD CONSTRAINT original_conversation_seen_v1_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_panel_archive_events_v1 original_panel_archive_events_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_archive_events_v1
    ADD CONSTRAINT original_panel_archive_events_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_panel_archive_events_v1 original_panel_archive_events_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_archive_events_v1
    ADD CONSTRAINT original_panel_archive_events_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_panel_archive_v1 original_panel_archive_v1_changed_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_archive_v1
    ADD CONSTRAINT original_panel_archive_v1_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES auditar_sst.identities(id);


--

-- Name: original_panel_archive_v1 original_panel_archive_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_archive_v1
    ADD CONSTRAINT original_panel_archive_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_panel_sessions_v1 original_panel_sessions_v1_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_panel_sessions_v1
    ADD CONSTRAINT original_panel_sessions_v1_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_plan_drafts_v1 original_plan_drafts_v1_company_id_finding_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_plan_drafts_v1
    ADD CONSTRAINT original_plan_drafts_v1_company_id_finding_id_fkey FOREIGN KEY (company_id, finding_id) REFERENCES auditar_sst.findings(company_id, id) ON DELETE CASCADE;


--

-- Name: original_plan_drafts_v1 original_plan_drafts_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_plan_drafts_v1
    ADD CONSTRAINT original_plan_drafts_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_plan_drafts_v1 original_plan_drafts_v1_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_plan_drafts_v1
    ADD CONSTRAINT original_plan_drafts_v1_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_report_email_log_v1 original_report_email_log_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_report_email_log_v1
    ADD CONSTRAINT original_report_email_log_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_report_email_log_v1 original_report_email_log_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_report_email_log_v1
    ADD CONSTRAINT original_report_email_log_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_technician_enrollment_v1 original_technician_enrollment_v1_enrolled_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_technician_enrollment_v1
    ADD CONSTRAINT original_technician_enrollment_v1_enrolled_by_fkey FOREIGN KEY (enrolled_by) REFERENCES auditar_sst.identities(id);


--

-- Name: original_technician_enrollment_v1 original_technician_enrollment_v1_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_technician_enrollment_v1
    ADD CONSTRAINT original_technician_enrollment_v1_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_technician_invites_v1 original_technician_invites_v1_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_technician_invites_v1
    ADD CONSTRAINT original_technician_invites_v1_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_technician_invites_v1 original_technician_invites_v1_requested_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_technician_invites_v1
    ADD CONSTRAINT original_technician_invites_v1_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES auditar_sst.identities(id);


--

-- Name: original_validity_register_v1 original_validity_register_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_validity_register_v1
    ADD CONSTRAINT original_validity_register_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_validity_register_v1 original_validity_register_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_validity_register_v1
    ADD CONSTRAINT original_validity_register_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: original_visit_agenda_v1 original_visit_agenda_v1_company_id_contract_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_visit_agenda_v1
    ADD CONSTRAINT original_visit_agenda_v1_company_id_contract_id_fkey FOREIGN KEY (company_id, contract_id) REFERENCES auditar_sst.original_visit_contracts_v1(company_id, id);


--

-- Name: original_visit_agenda_v1 original_visit_agenda_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_visit_agenda_v1
    ADD CONSTRAINT original_visit_agenda_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: original_visit_agenda_v1 original_visit_agenda_v1_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_visit_agenda_v1
    ADD CONSTRAINT original_visit_agenda_v1_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: original_visit_agenda_v1 original_visit_agenda_v1_technician_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_visit_agenda_v1
    ADD CONSTRAINT original_visit_agenda_v1_technician_id_fkey FOREIGN KEY (technician_id) REFERENCES auditar_sst.identities(id);


--

-- Name: original_visit_contracts_v1 original_visit_contracts_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.original_visit_contracts_v1
    ADD CONSTRAINT original_visit_contracts_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: panel_update_email_queue_v1 panel_update_email_queue_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_queue_v1
    ADD CONSTRAINT panel_update_email_queue_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: panel_update_email_queue_v1 panel_update_email_queue_v1_recipient_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_queue_v1
    ADD CONSTRAINT panel_update_email_queue_v1_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES auditar_sst.identities(id);


--

-- Name: panel_update_email_setting_events_v1 panel_update_email_setting_events_v1_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_setting_events_v1
    ADD CONSTRAINT panel_update_email_setting_events_v1_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: panel_update_email_setting_events_v1 panel_update_email_setting_events_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_setting_events_v1
    ADD CONSTRAINT panel_update_email_setting_events_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: panel_update_email_settings_v1 panel_update_email_settings_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_settings_v1
    ADD CONSTRAINT panel_update_email_settings_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: panel_update_email_settings_v1 panel_update_email_settings_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.panel_update_email_settings_v1
    ADD CONSTRAINT panel_update_email_settings_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: periodic_report_settings periodic_report_settings_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.periodic_report_settings
    ADD CONSTRAINT periodic_report_settings_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: portal_media_links_v1 portal_media_links_v1_company_id_inspection_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.portal_media_links_v1
    ADD CONSTRAINT portal_media_links_v1_company_id_inspection_id_fkey FOREIGN KEY (company_id, inspection_id) REFERENCES auditar_sst.inspections(company_id, id);


--

-- Name: portal_media_links_v1 portal_media_links_v1_company_id_record_id_kind_asset_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.portal_media_links_v1
    ADD CONSTRAINT portal_media_links_v1_company_id_record_id_kind_asset_id_fkey FOREIGN KEY (company_id, record_id, kind, asset_id) REFERENCES auditar_sst.private_media_pilot_v1(company_id, record_id, kind, asset_id);


--

-- Name: portal_media_links_v1 portal_media_links_v1_shared_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.portal_media_links_v1
    ADD CONSTRAINT portal_media_links_v1_shared_by_fkey FOREIGN KEY (shared_by) REFERENCES auditar_sst.identities(id);


--

-- Name: private_media_pilot_v1 private_media_pilot_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.private_media_pilot_v1
    ADD CONSTRAINT private_media_pilot_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: private_media_pilot_v1 private_media_pilot_v1_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.private_media_pilot_v1
    ADD CONSTRAINT private_media_pilot_v1_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: r2_shadow_receipts_v1 r2_shadow_receipts_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.r2_shadow_receipts_v1
    ADD CONSTRAINT r2_shadow_receipts_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: r2_shadow_receipts_v1 r2_shadow_receipts_v1_reserved_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.r2_shadow_receipts_v1
    ADD CONSTRAINT r2_shadow_receipts_v1_reserved_by_fkey FOREIGN KEY (reserved_by) REFERENCES auditar_sst.identities(id);


--

-- Name: r2_shadow_receipts_v1 r2_shadow_receipts_v1_verified_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.r2_shadow_receipts_v1
    ADD CONSTRAINT r2_shadow_receipts_v1_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES auditar_sst.identities(id);


--

-- Name: ronda_private_media_v1 ronda_private_media_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.ronda_private_media_v1
    ADD CONSTRAINT ronda_private_media_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: ronda_private_media_v1 ronda_private_media_v1_created_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.ronda_private_media_v1
    ADD CONSTRAINT ronda_private_media_v1_created_by_fkey FOREIGN KEY (created_by) REFERENCES auditar_sst.identities(id);


--

-- Name: sync_operations sync_operations_company_id_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.sync_operations
    ADD CONSTRAINT sync_operations_company_id_actor_id_fkey FOREIGN KEY (company_id, actor_id) REFERENCES auditar_sst.memberships(company_id, identity_id);


--

-- Name: sync_operations sync_operations_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.sync_operations
    ADD CONSTRAINT sync_operations_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: treatment_events treatment_events_actor_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_events
    ADD CONSTRAINT treatment_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auditar_sst.identities(id);


--

-- Name: treatment_events treatment_events_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_events
    ADD CONSTRAINT treatment_events_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: treatment_notification_preferences treatment_notification_preferences_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_notification_preferences
    ADD CONSTRAINT treatment_notification_preferences_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: treatment_notification_preferences treatment_notification_preferences_identity_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_notification_preferences
    ADD CONSTRAINT treatment_notification_preferences_identity_id_fkey FOREIGN KEY (identity_id) REFERENCES auditar_sst.identities(id);


--

-- Name: treatment_notification_queue treatment_notification_queue_company_id_topic_id_request_i_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_notification_queue
    ADD CONSTRAINT treatment_notification_queue_company_id_topic_id_request_i_fkey FOREIGN KEY (company_id, topic_id, request_id) REFERENCES auditar_sst.treatment_events(company_id, topic_id, request_id);


--

-- Name: treatment_notification_queue treatment_notification_queue_recipient_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.treatment_notification_queue
    ADD CONSTRAINT treatment_notification_queue_recipient_id_fkey FOREIGN KEY (recipient_id) REFERENCES auditar_sst.identities(id);


--

-- Name: web_sync_company_gate_v1 web_sync_company_gate_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.web_sync_company_gate_v1
    ADD CONSTRAINT web_sync_company_gate_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: worksite_followup worksite_followup_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.worksite_followup
    ADD CONSTRAINT worksite_followup_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: worksite_followup_multi_v1 worksite_followup_multi_v1_company_id_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.worksite_followup_multi_v1
    ADD CONSTRAINT worksite_followup_multi_v1_company_id_fkey FOREIGN KEY (company_id) REFERENCES auditar_sst.companies(id);


--

-- Name: worksite_followup_multi_v1 worksite_followup_multi_v1_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.worksite_followup_multi_v1
    ADD CONSTRAINT worksite_followup_multi_v1_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: worksite_followup worksite_followup_updated_by_fkey; Type: FK CONSTRAINT; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE ONLY auditar_sst.worksite_followup
    ADD CONSTRAINT worksite_followup_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auditar_sst.identities(id);


--

-- Name: admin_auth_rebind_audit_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.admin_auth_rebind_audit_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: companies api_companies; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_companies ON auditar_sst.companies FOR SELECT TO auditar_sst_api USING ((auditar_sst.company_role(id) IS NOT NULL));


--

-- Name: corrections api_corrections; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_corrections ON auditar_sst.corrections FOR SELECT TO auditar_sst_api USING (auditar_sst.can_view_finding(company_id, finding_id));


--

-- Name: documents api_documents; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_documents ON auditar_sst.documents FOR SELECT TO auditar_sst_api USING (((status = 'verified'::text) AND (auditar_sst.company_role(company_id) IS NOT NULL) AND (((inspection_id IS NOT NULL) AND auditar_sst.can_view_inspection(company_id, inspection_id)) OR ((finding_id IS NOT NULL) AND auditar_sst.can_view_finding(company_id, finding_id)) OR ((correction_id IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM auditar_sst.corrections c
  WHERE ((c.company_id = documents.company_id) AND (c.id = documents.correction_id) AND auditar_sst.can_view_finding(c.company_id, c.finding_id))))))));


--

-- Name: findings api_findings; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_findings ON auditar_sst.findings FOR SELECT TO auditar_sst_api USING (auditar_sst.can_view_finding(company_id, id));


--

-- Name: identities api_identity; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_identity ON auditar_sst.identities FOR SELECT TO auditar_sst_api USING ((id = auditar_sst.actor_id()));


--

-- Name: inspections api_inspections; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_inspections ON auditar_sst.inspections FOR SELECT TO auditar_sst_api USING (auditar_sst.can_view_inspection(company_id, id));


--

-- Name: memberships api_memberships; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_memberships ON auditar_sst.memberships FOR SELECT TO auditar_sst_api USING (((identity_id = auditar_sst.actor_id()) AND active AND (auditar_sst.company_role(company_id) IS NOT NULL)));


--

-- Name: messages api_messages; Type: POLICY; Schema: auditar_sst; Owner: neondb_owner
--

CREATE POLICY api_messages ON auditar_sst.messages FOR SELECT TO auditar_sst_api USING (((auditar_sst.company_role(company_id) IS NOT NULL) AND ((finding_id IS NULL) OR auditar_sst.can_view_finding(company_id, finding_id))));


--

-- Name: audit_events; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.audit_events ENABLE ROW LEVEL SECURITY;

--

-- Name: business_groups; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.business_groups ENABLE ROW LEVEL SECURITY;

--

-- Name: business_units; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.business_units ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_attendance_audit_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_attendance_audit_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_attendance_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_attendance_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_attendance_validators_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_attendance_validators_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_ballot_candidates; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_ballot_candidates ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_ballot_elections; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_ballot_elections ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_ballot_voters; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_ballot_voters ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_ballot_votes; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_ballot_votes ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_correction_photos_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_correction_photos_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_correction_reports_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_correction_reports_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_inspection_schedule_events_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_inspection_schedule_events_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_inspection_schedules_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_inspection_schedules_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_mandates_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_mandates_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_meetings_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_meetings_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_member_links; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_member_links ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_member_observations; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_member_observations ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_member_profile_events_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_member_profile_events_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_member_profiles_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_member_profiles_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_minutes_receipts_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_minutes_receipts_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_minutes_share_events_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_minutes_share_events_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_minutes_shares_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_minutes_shares_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_minutes_signatures_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_minutes_signatures_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_minutes_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_minutes_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_profile_photos_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_profile_photos_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_recommendation_history_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_recommendation_history_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_work_action_events_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_work_action_events_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: cipa_work_actions_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.cipa_work_actions_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: companies; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.companies ENABLE ROW LEVEL SECURITY;

--

-- Name: correction_media_objects_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.correction_media_objects_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: corrections; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.corrections ENABLE ROW LEVEL SECURITY;

--

-- Name: device_records; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.device_records ENABLE ROW LEVEL SECURITY;

--

-- Name: documents; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.documents ENABLE ROW LEVEL SECURITY;

--

-- Name: epi_catalog; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.epi_catalog ENABLE ROW LEVEL SECURITY;

--

-- Name: epi_deliveries; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.epi_deliveries ENABLE ROW LEVEL SECURITY;

--

-- Name: epi_movements; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.epi_movements ENABLE ROW LEVEL SECURITY;

--

-- Name: external_finding_photos_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.external_finding_photos_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: external_photo_objects_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.external_photo_objects_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: external_report_object_reservations_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.external_report_object_reservations_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: external_report_objects_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.external_report_objects_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: external_reports_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.external_reports_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: finding_action_assignments_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.finding_action_assignments_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: finding_correction_photos_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.finding_correction_photos_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: findings; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.findings ENABLE ROW LEVEL SECURITY;

--

-- Name: identities; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.identities ENABLE ROW LEVEL SECURITY;

--

-- Name: inspections; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.inspections ENABLE ROW LEVEL SECURITY;

--

-- Name: internal_media_objects_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.internal_media_objects_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: knowledge_models; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.knowledge_models ENABLE ROW LEVEL SECURITY;

--

-- Name: legacy_user_access; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.legacy_user_access ENABLE ROW LEVEL SECURITY;

--

-- Name: management_snapshot_drafts_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.management_snapshot_drafts_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: memberships; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.memberships ENABLE ROW LEVEL SECURITY;

--

-- Name: messages; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.messages ENABLE ROW LEVEL SECURITY;

--

-- Name: native_login_limits_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.native_login_limits_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: operational_drafts_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.operational_drafts_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: operational_task_events; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.operational_task_events ENABLE ROW LEVEL SECURITY;

--

-- Name: operational_tasks; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.operational_tasks ENABLE ROW LEVEL SECURITY;

--

-- Name: original_ai_budget_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_ai_budget_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_alert_receipts_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_alert_receipts_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_client_panel_access_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_client_panel_access_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_contract_visits_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_contract_visits_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_conversation_seen_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_conversation_seen_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_panel_archive_events_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_panel_archive_events_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_panel_archive_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_panel_archive_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_panel_sessions_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_panel_sessions_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_plan_drafts_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_plan_drafts_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_report_email_log_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_report_email_log_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_validity_register_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_validity_register_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_visit_agenda_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_visit_agenda_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: original_visit_contracts_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.original_visit_contracts_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: panel_update_email_oidc_runs_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.panel_update_email_oidc_runs_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: panel_update_email_queue_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.panel_update_email_queue_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: panel_update_email_setting_events_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.panel_update_email_setting_events_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: panel_update_email_settings_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.panel_update_email_settings_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: panel_update_email_worker_health_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.panel_update_email_worker_health_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: periodic_report_settings; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.periodic_report_settings ENABLE ROW LEVEL SECURITY;

--

-- Name: portal_media_links_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.portal_media_links_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: private_media_pilot_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.private_media_pilot_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: r2_shadow_receipts_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.r2_shadow_receipts_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: ronda_private_media_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.ronda_private_media_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: sync_operations; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.sync_operations ENABLE ROW LEVEL SECURITY;

--

-- Name: treatment_events; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.treatment_events ENABLE ROW LEVEL SECURITY;

--

-- Name: treatment_notification_preferences; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.treatment_notification_preferences ENABLE ROW LEVEL SECURITY;

--

-- Name: treatment_notification_queue; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.treatment_notification_queue ENABLE ROW LEVEL SECURITY;

--

-- Name: web_sync_company_gate_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.web_sync_company_gate_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: worksite_followup; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.worksite_followup ENABLE ROW LEVEL SECURITY;

--

-- Name: worksite_followup_multi_v1; Type: ROW SECURITY; Schema: auditar_sst; Owner: neondb_owner
--

ALTER TABLE auditar_sst.worksite_followup_multi_v1 ENABLE ROW LEVEL SECURITY;

--

-- Name: SCHEMA auditar_sst; Type: ACL; Schema: -; Owner: neondb_owner
--

GRANT USAGE ON SCHEMA auditar_sst TO auditar_sst_api;
GRANT USAGE ON SCHEMA auditar_sst TO auditar_panel_mail_worker;


--

-- Name: FUNCTION account_status(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.account_status() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.account_status() TO auditar_sst_api;


--

-- Name: FUNCTION actor_id(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.actor_id() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.actor_id() TO auditar_sst_api;


--

-- Name: FUNCTION admin_overview(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.admin_overview() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.admin_overview() TO auditar_sst_api;


--

-- Name: FUNCTION admin_users(p_limit integer, p_offset integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.admin_users(p_limit integer, p_offset integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.admin_users(p_limit integer, p_offset integer) TO auditar_sst_api;


--

-- Name: FUNCTION agenda_operate(p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.agenda_operate(p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.agenda_operate(p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION agenda_task_json(t auditar_sst.operational_tasks); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.agenda_task_json(t auditar_sst.operational_tasks) FROM PUBLIC;


--

-- Name: FUNCTION business_catalog(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.business_catalog() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.business_catalog() TO auditar_sst_api;


--

-- Name: FUNCTION can_view_finding(p_company uuid, p_finding uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.can_view_finding(p_company uuid, p_finding uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.can_view_finding(p_company uuid, p_finding uuid) TO auditar_sst_api;


--

-- Name: FUNCTION can_view_inspection(p_company uuid, p_inspection uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.can_view_inspection(p_company uuid, p_inspection uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.can_view_inspection(p_company uuid, p_inspection uuid) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_attendance_v1(c uuid, m uuid, mode text, member uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_attendance_v1(c uuid, m uuid, mode text, member uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_attendance_v1(c uuid, m uuid, mode text, member uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_attendance_validator_v1(c uuid, m uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_attendance_validator_v1(c uuid, m uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_attendance_validator_v1(c uuid, m uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_ballot_result(p_company uuid, p_election uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_ballot_result(p_company uuid, p_election uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_ballot_result(p_company uuid, p_election uuid) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_cast_ballot(p_election uuid, p_credential text, p_identity text, p_candidate uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_cast_ballot(p_election uuid, p_credential text, p_identity text, p_candidate uuid) FROM PUBLIC;


--

-- Name: FUNCTION cipa_correction_photos_v1(c uuid, oid uuid, rid uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_correction_photos_v1(c uuid, oid uuid, rid uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_correction_photos_v1(c uuid, oid uuid, rid uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_inspection_schedules_v1(c uuid, m uuid, mode text, sid uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_inspection_schedules_v1(c uuid, m uuid, mode text, sid uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_inspection_schedules_v1(c uuid, m uuid, mode text, sid uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_is_attendance_validator_v1(c uuid, m uuid, a uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_is_attendance_validator_v1(c uuid, m uuid, a uuid) FROM PUBLIC;


--

-- Name: FUNCTION cipa_mandates_v1(c uuid, mode text, mid uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_mandates_v1(c uuid, mode text, mid uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_mandates_v1(c uuid, mode text, mid uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_meetings_v1(c uuid, m uuid, mode text, mid uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_meetings_v1(c uuid, m uuid, mode text, mid uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_meetings_v1(c uuid, m uuid, mode text, mid uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_member_ack_feedback(p_id uuid, p_review uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_ack_feedback(p_id uuid, p_review uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_member_ack_feedback(p_id uuid, p_review uuid) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_member_dashboard(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_dashboard() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_member_dashboard() TO auditar_sst_api;


--

-- Name: FUNCTION cipa_member_observe(p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_observe(p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_member_observe(p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_member_portal_reminders_v1(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_portal_reminders_v1() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_member_portal_reminders_v1() TO auditar_sst_api;


--

-- Name: FUNCTION cipa_member_portal_v2(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_portal_v2() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_member_portal_v2() TO auditar_sst_api;


--

-- Name: FUNCTION cipa_member_profiles_v1(c uuid, m uuid, mode text, member uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_profiles_v1(c uuid, m uuid, mode text, member uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_member_profiles_v1(c uuid, m uuid, mode text, member uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_member_scope(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_member_scope() FROM PUBLIC;


--

-- Name: FUNCTION cipa_minutes_export_v1(c uuid, m uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_export_v1(c uuid, m uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_minutes_export_v1(c uuid, m uuid) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_minutes_publication_v1(c uuid, m uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_publication_v1(c uuid, m uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_minutes_publication_v1(c uuid, m uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_minutes_receipt_v1(c uuid, m uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_receipt_v1(c uuid, m uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_minutes_receipt_v1(c uuid, m uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_minutes_shared_for_v1(c uuid, m uuid, a uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_shared_for_v1(c uuid, m uuid, a uuid) FROM PUBLIC;


--

-- Name: FUNCTION cipa_minutes_signature_v1(c uuid, m uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_signature_v1(c uuid, m uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_minutes_signature_v1(c uuid, m uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_minutes_v1(c uuid, m uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_minutes_v1(c uuid, m uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_minutes_v1(c uuid, m uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_profile_photo_v1(c uuid, m uuid, member uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_profile_photo_v1(c uuid, m uuid, member uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_profile_photo_v1(c uuid, m uuid, member uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_recommendation_v1(c uuid, oid uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_recommendation_v1(c uuid, oid uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_recommendation_v1(c uuid, oid uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_staff_observations(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_staff_observations(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_staff_observations(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_staff_overview_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_staff_overview_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_staff_overview_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_staff_review(p_company uuid, p_id uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_staff_review(p_company uuid, p_id uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_staff_review(p_company uuid, p_id uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION cipa_work_actions_v1(c uuid, m uuid, mode text, aid uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.cipa_work_actions_v1(c uuid, m uuid, mode text, aid uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.cipa_work_actions_v1(c uuid, m uuid, mode text, aid uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION client_findings_filter_v1(c uuid, classification text, s text, lim integer, off integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.client_findings_filter_v1(c uuid, classification text, s text, lim integer, off integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.client_findings_filter_v1(c uuid, classification text, s text, lim integer, off integer) TO auditar_sst_api;


--

-- Name: FUNCTION client_panel_catalog_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.client_panel_catalog_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.client_panel_catalog_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION company_followup_v1(c uuid, params jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.company_followup_v1(c uuid, params jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.company_followup_v1(c uuid, params jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION company_role(p_company uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.company_role(p_company uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.company_role(p_company uuid) TO auditar_sst_api;


--

-- Name: FUNCTION correction_media_object_v1(c uuid, fid uuid, cid uuid, k text, mode text, h text, n integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.correction_media_object_v1(c uuid, fid uuid, cid uuid, k text, mode text, h text, n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.correction_media_object_v1(c uuid, fid uuid, cid uuid, k text, mode text, h text, n integer) TO auditar_sst_api;


--

-- Name: FUNCTION device_session(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.device_session() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.device_session() TO auditar_sst_api;


--

-- Name: FUNCTION device_sync_pull(p_company uuid, p_since bigint, p_limit integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.device_sync_pull(p_company uuid, p_since bigint, p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.device_sync_pull(p_company uuid, p_since bigint, p_limit integer) TO auditar_sst_api;


--

-- Name: FUNCTION device_sync_push(p_company uuid, p_device text, p_platform text, p_operation uuid, p_hash text, p_changes jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.device_sync_push(p_company uuid, p_device text, p_platform text, p_operation uuid, p_hash text, p_changes jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.device_sync_push(p_company uuid, p_device text, p_platform text, p_operation uuid, p_hash text, p_changes jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION document_download(p_company uuid, p_document uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.document_download(p_company uuid, p_document uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.document_download(p_company uuid, p_document uuid) TO auditar_sst_api;


--

-- Name: FUNCTION enqueue_treatment_notification(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.enqueue_treatment_notification() FROM PUBLIC;


--

-- Name: FUNCTION epi_adjust(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.epi_adjust(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.epi_adjust(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION epi_deliver(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.epi_deliver(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.epi_deliver(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION epi_save(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.epi_save(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.epi_save(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION epi_status(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.epi_status(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.epi_status(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION external_finding_photo_v1(c uuid, fid uuid, aid uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.external_finding_photo_v1(c uuid, fid uuid, aid uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.external_finding_photo_v1(c uuid, fid uuid, aid uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION external_photo_object_v1(c uuid, fid uuid, aid uuid, mode text, h text, n integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.external_photo_object_v1(c uuid, fid uuid, aid uuid, mode text, h text, n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.external_photo_object_v1(c uuid, fid uuid, aid uuid, mode text, h text, n integer) TO auditar_sst_api;


--

-- Name: FUNCTION external_report_findings_v1(c uuid, rid uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.external_report_findings_v1(c uuid, rid uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.external_report_findings_v1(c uuid, rid uuid) TO auditar_sst_api;


--

-- Name: FUNCTION external_report_object_v1(c uuid, rid uuid, mode text, h text, n integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.external_report_object_v1(c uuid, rid uuid, mode text, h text, n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.external_report_object_v1(c uuid, rid uuid, mode text, h text, n integer) TO auditar_sst_api;


--

-- Name: FUNCTION external_report_v1(c uuid, rid uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.external_report_v1(c uuid, rid uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.external_report_v1(c uuid, rid uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION finalize_document(p_company uuid, p_document uuid, p_sha text, p_size bigint); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.finalize_document(p_company uuid, p_document uuid, p_sha text, p_size bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.finalize_document(p_company uuid, p_document uuid, p_sha text, p_size bigint) TO auditar_sst_api;


--

-- Name: FUNCTION finding_action_v1(c uuid, fid uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.finding_action_v1(c uuid, fid uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.finding_action_v1(c uuid, fid uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION finding_correction_evidence_v1(c uuid, fid uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.finding_correction_evidence_v1(c uuid, fid uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.finding_correction_evidence_v1(c uuid, fid uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION incident_snapshot_valid_v1(j jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.incident_snapshot_valid_v1(j jsonb) FROM PUBLIC;


--

-- Name: FUNCTION internal_media_object_v1(c uuid, r text, k text, aid uuid, mode text, h text, n integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.internal_media_object_v1(c uuid, r text, k text, aid uuid, mode text, h text, n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.internal_media_object_v1(c uuid, r text, k text, aid uuid, mode text, h text, n integer) TO auditar_sst_api;


--

-- Name: FUNCTION knowledge_sync(p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.knowledge_sync(p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.knowledge_sync(p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION legacy_client_users(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.legacy_client_users() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.legacy_client_users() TO auditar_sst_api;


--

-- Name: FUNCTION legacy_portal_admin_stats(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.legacy_portal_admin_stats() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.legacy_portal_admin_stats() TO auditar_sst_api;


--

-- Name: FUNCTION legacy_portal_catalog(p_company uuid, p_full boolean); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.legacy_portal_catalog(p_company uuid, p_full boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.legacy_portal_catalog(p_company uuid, p_full boolean) TO auditar_sst_api;


--

-- Name: FUNCTION management_snapshot_draft_v1(c uuid, mode text, base bigint, raw text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.management_snapshot_draft_v1(c uuid, mode text, base bigint, raw text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.management_snapshot_draft_v1(c uuid, mode text, base bigint, raw text) TO auditar_sst_api;


--

-- Name: FUNCTION native_device_login_eligible_v1(p_email text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.native_device_login_eligible_v1(p_email text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.native_device_login_eligible_v1(p_email text) TO auditar_sst_api;


--

-- Name: FUNCTION native_login_allow_v1(p_ip text, p_account text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.native_login_allow_v1(p_ip text, p_account text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.native_login_allow_v1(p_ip text, p_account text) TO auditar_sst_api;


--

-- Name: FUNCTION notification_queue_status(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.notification_queue_status() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.notification_queue_status() TO auditar_sst_api;


--

-- Name: FUNCTION operational_draft_v1(c uuid, k text, d text, mode text, base bigint, raw text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.operational_draft_v1(c uuid, k text, d text, mode text, base bigint, raw text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.operational_draft_v1(c uuid, k text, d text, mode text, base bigint, raw text) TO auditar_sst_api;


--

-- Name: FUNCTION original_admin_pending_v1(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_admin_pending_v1() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_admin_pending_v1() TO auditar_sst_api;


--

-- Name: FUNCTION original_ai_reserve_v1(p_company uuid, p_attempts integer, p_global_cap integer, p_user_cap integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_ai_reserve_v1(p_company uuid, p_attempts integer, p_global_cap integer, p_user_cap integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_ai_reserve_v1(p_company uuid, p_attempts integer, p_global_cap integer, p_user_cap integer) TO auditar_sst_api;


--

-- Name: FUNCTION original_alert_center_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_alert_center_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_alert_center_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_alert_mark_read_v1(c uuid, n uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_alert_mark_read_v1(c uuid, n uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_alert_mark_read_v1(c uuid, n uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_client_login_profile_v1(p_email text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_client_login_profile_v1(p_email text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_client_login_profile_v1(p_email text) TO auditar_sst_api;


--

-- Name: FUNCTION original_client_pdfs_v1(c uuid, i uuid, u uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_client_pdfs_v1(c uuid, i uuid, u uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_client_pdfs_v1(c uuid, i uuid, u uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_company_create_v1(p_legacy_id text, p_name text, p_cnpj text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_company_create_v1(p_legacy_id text, p_name text, p_cnpj text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_company_create_v1(p_legacy_id text, p_name text, p_cnpj text) TO auditar_sst_api;


--

-- Name: FUNCTION original_company_create_v2(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_company_create_v2(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_company_create_v2(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) TO auditar_sst_api;


--

-- Name: FUNCTION original_company_create_v3(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_company_create_v3(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_company_create_v3(p_legacy_id text, p_name text, p_cnpj text, p_city text, p_uf text) TO auditar_sst_api;


--

-- Name: FUNCTION original_company_directory_v1(p_limit integer, p_offset integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_company_directory_v1(p_limit integer, p_offset integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_company_directory_v1(p_limit integer, p_offset integer) TO auditar_sst_api;


--

-- Name: FUNCTION original_company_edit_v1(p_id uuid, p_name text, p_cnpj text, p_city text, p_uf text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_company_edit_v1(p_id uuid, p_name text, p_cnpj text, p_city text, p_uf text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_company_edit_v1(p_id uuid, p_name text, p_cnpj text, p_city text, p_uf text) TO auditar_sst_api;


--

-- Name: FUNCTION original_company_management_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_company_management_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_company_management_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_company_set_active_v1(p_id uuid, p_active boolean); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_company_set_active_v1(p_id uuid, p_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_company_set_active_v1(p_id uuid, p_active boolean) TO auditar_sst_api;


--

-- Name: FUNCTION original_conversation_v1(c uuid, t text, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_conversation_v1(c uuid, t text, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_conversation_v1(c uuid, t text, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION original_deadline_center_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_deadline_center_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_deadline_center_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_evidence_photo_v1(k uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_evidence_photo_v1(k uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_evidence_photo_v1(k uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_evidence_queue_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_evidence_queue_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_evidence_queue_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_global_agenda_v1(lo date, hi date); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_global_agenda_v1(lo date, hi date) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_global_agenda_v1(lo date, hi date) TO auditar_sst_api;


--

-- Name: FUNCTION original_live_plan_v1(c uuid, fid uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_live_plan_v1(c uuid, fid uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_live_plan_v1(c uuid, fid uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION original_monthly_services_v1(c uuid, period text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_monthly_services_v1(c uuid, period text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_monthly_services_v1(c uuid, period text) TO auditar_sst_api;


--

-- Name: FUNCTION original_panel_archive_change_v1(c uuid, desired boolean, why text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_panel_archive_change_v1(c uuid, desired boolean, why text) FROM PUBLIC;


--

-- Name: FUNCTION original_panel_archived_v1(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_panel_archived_v1() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_panel_archived_v1() TO auditar_sst_api;


--

-- Name: FUNCTION original_panel_session_v1(mode text, h text, ttl integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_panel_session_v1(mode text, h text, ttl integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_panel_session_v1(mode text, h text, ttl integer) TO auditar_sst_api;


--

-- Name: FUNCTION original_plan_draft_v1(c uuid, f uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_plan_draft_v1(c uuid, f uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_plan_draft_v1(c uuid, f uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION original_record_client_access_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_record_client_access_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_record_client_access_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_registration_lock_scope_v1(p_actor uuid, p_companies uuid[], p_require_active boolean); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_registration_lock_scope_v1(p_actor uuid, p_companies uuid[], p_require_active boolean) FROM PUBLIC;


--

-- Name: FUNCTION original_report_email_history_v1(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_report_email_history_v1(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_report_email_history_v1(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_report_email_log_operate_v1(c uuid, op text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_report_email_log_operate_v1(c uuid, op text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_report_email_log_operate_v1(c uuid, op text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_detail_v1(p_id uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_detail_v1(p_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_detail_v1(p_id uuid) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_edit_v1(p_id uuid, p_name text, p_companies uuid[], p_active boolean); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_edit_v1(p_id uuid, p_name text, p_companies uuid[], p_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_edit_v1(p_id uuid, p_name text, p_companies uuid[], p_active boolean) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_invite_finish_v1(p_id uuid, p_action text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_invite_finish_v1(p_id uuid, p_action text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_invite_finish_v1(p_id uuid, p_action text) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_invite_v1(p_email text, p_name text, p_companies uuid[]); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_invite_v1(p_email text, p_name text, p_companies uuid[]) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_invite_v1(p_email text, p_name text, p_companies uuid[]) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_invites_v1(p_limit integer, p_offset integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_invites_v1(p_limit integer, p_offset integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_invites_v1(p_limit integer, p_offset integer) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_prepare_email_v1(p_email text, p_name text, p_companies uuid[]); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_prepare_email_v1(p_email text, p_name text, p_companies uuid[]) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_prepare_email_v1(p_email text, p_name text, p_companies uuid[]) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_companies uuid[]); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_companies uuid[]) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_companies uuid[]) TO auditar_sst_api;


--

-- Name: FUNCTION original_technician_routine_v1(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_technician_routine_v1() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_technician_routine_v1() TO auditar_sst_api;


--

-- Name: FUNCTION original_user_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_role text, p_companies uuid[]); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_user_prepare_v1(p_subject uuid, p_legacy_id text, p_name text, p_role text, p_companies uuid[]) FROM PUBLIC;


--

-- Name: FUNCTION original_validity_register_v1(c uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_validity_register_v1(c uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_validity_register_v1(c uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION original_visible_catalog_v1(c uuid, full_data boolean); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_visible_catalog_v1(c uuid, full_data boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_visible_catalog_v1(c uuid, full_data boolean) TO auditar_sst_api;


--

-- Name: FUNCTION original_visit_agenda_v1(c uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_visit_agenda_v1(c uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_visit_agenda_v1(c uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION original_visit_contract_v1(c uuid, mode text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.original_visit_contract_v1(c uuid, mode text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.original_visit_contract_v1(c uuid, mode text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION panel_session_v1(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_session_v1() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.panel_session_v1() TO auditar_sst_api;


--

-- Name: FUNCTION panel_update_email_admin_v1(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_admin_v1(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.panel_update_email_admin_v1(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION panel_update_email_claim_v1(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_claim_v1() FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.panel_update_email_claim_v1() TO auditar_panel_mail_worker;


--

-- Name: FUNCTION panel_update_email_enqueue_v1(c uuid, k text, perm text, topic text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_enqueue_v1(c uuid, k text, perm text, topic text) FROM PUBLIC;


--

-- Name: FUNCTION panel_update_email_finish_v1(k uuid, accepted boolean, provider_id text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_finish_v1(k uuid, accepted boolean, provider_id text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.panel_update_email_finish_v1(k uuid, accepted boolean, provider_id text) TO auditar_panel_mail_worker;


--

-- Name: FUNCTION panel_update_email_oidc_v1(r text, op text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_oidc_v1(r text, op text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.panel_update_email_oidc_v1(r text, op text, p jsonb) TO auditar_panel_mail_worker;


--

-- Name: FUNCTION panel_update_email_trigger_v1(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_trigger_v1() FROM PUBLIC;


--

-- Name: FUNCTION panel_update_email_worker_check_v1(stage text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.panel_update_email_worker_check_v1(stage text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.panel_update_email_worker_check_v1(stage text) TO auditar_panel_mail_worker;


--

-- Name: FUNCTION periodic_report_preview(c uuid, p_kind text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.periodic_report_preview(c uuid, p_kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.periodic_report_preview(c uuid, p_kind text) TO auditar_sst_api;


--

-- Name: FUNCTION periodic_settings(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.periodic_settings(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.periodic_settings(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION portal_media_v1(c uuid, i uuid, mode text, k text, u uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.portal_media_v1(c uuid, i uuid, mode text, k text, u uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.portal_media_v1(c uuid, i uuid, mode text, k text, u uuid) TO auditar_sst_api;


--

-- Name: FUNCTION portal_overview(p_company uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.portal_overview(p_company uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.portal_overview(p_company uuid) TO auditar_sst_api;


--

-- Name: FUNCTION private_media_allowed_v1(c uuid, r text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.private_media_allowed_v1(c uuid, r text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.private_media_allowed_v1(c uuid, r text) TO auditar_sst_api;


--

-- Name: FUNCTION private_media_get_v1(c uuid, r text, k text, a uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.private_media_get_v1(c uuid, r text, k text, a uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.private_media_get_v1(c uuid, r text, k text, a uuid) TO auditar_sst_api;


--

-- Name: FUNCTION private_media_put_v1(c uuid, r text, k text, a uuid, m text, h text, b bytea); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.private_media_put_v1(c uuid, r text, k text, a uuid, m text, h text, b bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.private_media_put_v1(c uuid, r text, k text, a uuid, m text, h text, b bytea) TO auditar_sst_api;


--

-- Name: FUNCTION publish_synced_inspection(p_company uuid, p_record text, p_version bigint, p_data jsonb, p_findings jsonb, p_operation uuid, p_hash text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.publish_synced_inspection(p_company uuid, p_record text, p_version bigint, p_data jsonb, p_findings jsonb, p_operation uuid, p_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.publish_synced_inspection(p_company uuid, p_record text, p_version bigint, p_data jsonb, p_findings jsonb, p_operation uuid, p_hash text) TO auditar_sst_api;


--

-- Name: FUNCTION r2_shadow_receipt_v1(c uuid, family text, r text, aid uuid, fid uuid, k text, mode text, h text, n integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.r2_shadow_receipt_v1(c uuid, family text, r text, aid uuid, fid uuid, k text, mode text, h text, n integer) FROM PUBLIC;


--

-- Name: FUNCTION report_priority_v1(raw text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.report_priority_v1(raw text) FROM PUBLIC;


--

-- Name: FUNCTION require_epi_staff(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.require_epi_staff(c uuid) FROM PUBLIC;


--

-- Name: FUNCTION require_global_admin(); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.require_global_admin() FROM PUBLIC;


--

-- Name: FUNCTION reserve_document(p_company uuid, p_parent_type text, p_parent uuid, p_mime text, p_size bigint, p_sha text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.reserve_document(p_company uuid, p_parent_type text, p_parent uuid, p_mime text, p_size bigint, p_sha text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.reserve_document(p_company uuid, p_parent_type text, p_parent uuid, p_mime text, p_size bigint, p_sha text) TO auditar_sst_api;


--

-- Name: FUNCTION reserve_external_report_object_v1(c uuid, rid uuid, h text, n integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.reserve_external_report_object_v1(c uuid, rid uuid, h text, n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.reserve_external_report_object_v1(c uuid, rid uuid, h text, n integer) TO auditar_sst_api;


--

-- Name: FUNCTION review_correction(p_company uuid, p_correction uuid, p_decision text, p_reason text, p_operation uuid, p_hash text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.review_correction(p_company uuid, p_correction uuid, p_decision text, p_reason text, p_operation uuid, p_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.review_correction(p_company uuid, p_correction uuid, p_decision text, p_reason text, p_operation uuid, p_hash text) TO auditar_sst_api;


--

-- Name: FUNCTION ronda_photo_allowed_v1(c uuid, r text, a uuid, m text, h text, n integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.ronda_photo_allowed_v1(c uuid, r text, a uuid, m text, h text, n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.ronda_photo_allowed_v1(c uuid, r text, a uuid, m text, h text, n integer) TO auditar_sst_api;


--

-- Name: FUNCTION ronda_photo_get_v1(c uuid, r text, a uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.ronda_photo_get_v1(c uuid, r text, a uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.ronda_photo_get_v1(c uuid, r text, a uuid) TO auditar_sst_api;


--

-- Name: FUNCTION ronda_photo_put_v1(c uuid, r text, a uuid, m text, h text, b bytea); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.ronda_photo_put_v1(c uuid, r text, a uuid, m text, h text, b bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.ronda_photo_put_v1(c uuid, r text, a uuid, m text, h text, b bytea) TO auditar_sst_api;


--

-- Name: FUNCTION save_business_group(p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.save_business_group(p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.save_business_group(p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION save_business_unit(p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.save_business_unit(p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.save_business_unit(p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION staff_access(a uuid, c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.staff_access(a uuid, c uuid) FROM PUBLIC;


--

-- Name: FUNCTION submit_correction(p_company uuid, p_finding uuid, p_description text, p_operation uuid, p_hash text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.submit_correction(p_company uuid, p_finding uuid, p_description text, p_operation uuid, p_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.submit_correction(p_company uuid, p_finding uuid, p_description text, p_operation uuid, p_hash text) TO auditar_sst_api;


--

-- Name: FUNCTION technician_supervision(p_days integer, p_limit integer); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.technician_supervision(p_days integer, p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.technician_supervision(p_days integer, p_limit integer) TO auditar_sst_api;


--

-- Name: FUNCTION treatment_email_preferences(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.treatment_email_preferences(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.treatment_email_preferences(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION treatment_list(c uuid, t text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.treatment_list(c uuid, t text) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.treatment_list(c uuid, t text) TO auditar_sst_api;


--

-- Name: FUNCTION treatment_post(c uuid, t text, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.treatment_post(c uuid, t text, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.treatment_post(c uuid, t text, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION treatment_role(c uuid, t text); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.treatment_role(c uuid, t text) FROM PUBLIC;


--

-- Name: FUNCTION treatment_topics(c uuid); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.treatment_topics(c uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.treatment_topics(c uuid) TO auditar_sst_api;


--

-- Name: FUNCTION worksite_followup_operate(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.worksite_followup_operate(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.worksite_followup_operate(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: FUNCTION worksite_multi_v1(c uuid, p jsonb); Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

REVOKE ALL ON FUNCTION auditar_sst.worksite_multi_v1(c uuid, p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION auditar_sst.worksite_multi_v1(c uuid, p jsonb) TO auditar_sst_api;


--

-- Name: TABLE companies; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.companies TO auditar_sst_api;


--

-- Name: TABLE corrections; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.corrections TO auditar_sst_api;


--

-- Name: TABLE documents; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.documents TO auditar_sst_api;


--

-- Name: TABLE findings; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.findings TO auditar_sst_api;


--

-- Name: TABLE identities; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.identities TO auditar_sst_api;


--

-- Name: TABLE inspections; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.inspections TO auditar_sst_api;


--

-- Name: TABLE memberships; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.memberships TO auditar_sst_api;


--

-- Name: TABLE messages; Type: ACL; Schema: auditar_sst; Owner: neondb_owner
--

GRANT SELECT ON TABLE auditar_sst.messages TO auditar_sst_api;


--

COMMIT;
