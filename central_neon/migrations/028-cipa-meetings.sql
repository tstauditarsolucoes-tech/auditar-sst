CREATE TABLE auditar_sst.cipa_meetings_v1(
 company_id uuid NOT NULL, id uuid NOT NULL, mandate_id uuid NOT NULL,
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 300),
 starts_at timestamptz NOT NULL, ends_at timestamptz NOT NULL CHECK(ends_at>starts_at),
 kind text NOT NULL CHECK(kind IN ('ordinary','extraordinary')),
 format text NOT NULL CHECK(format IN ('in_person','online','hybrid')),
 location text NOT NULL DEFAULT '', meet_url text NOT NULL DEFAULT '', agenda text NOT NULL DEFAULT '',
 status text NOT NULL CHECK(status IN ('scheduled','held','cancelled')),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id), updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(company_id,id), FOREIGN KEY(company_id,mandate_id) REFERENCES auditar_sst.cipa_mandates_v1(company_id,id)
);
ALTER TABLE auditar_sst.cipa_meetings_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON auditar_sst.cipa_meetings_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.cipa_meetings_v1(c uuid, m uuid, mode text, mid uuid DEFAULT NULL::uuid, p jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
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
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.cipa_meetings_v1(uuid,uuid,text,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.cipa_meetings_v1(uuid,uuid,text,uuid,jsonb) TO auditar_sst_api;
