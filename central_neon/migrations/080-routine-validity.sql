CREATE OR REPLACE FUNCTION auditar_sst.original_technician_routine_v1() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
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
END $fn$;

CREATE TABLE IF NOT EXISTS auditar_sst.original_validity_register_v1 (
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id), id uuid NOT NULL, kind text NOT NULL CHECK(kind IN ('document','training')), title text NOT NULL CHECK(length(title) BETWEEN 1 AND 160), subject_label text NOT NULL DEFAULT '' CHECK(length(subject_label)<=160), reference_label text NOT NULL DEFAULT '' CHECK(length(reference_label)<=240), issued_on date NOT NULL, expires_on date CHECK(expires_on>=issued_on), archived boolean NOT NULL DEFAULT false, revision bigint NOT NULL DEFAULT 1 CHECK(revision>0), updated_by uuid NOT NULL REFERENCES auditar_sst.identities(id), updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(company_id,id)
);

ALTER TABLE auditar_sst.original_validity_register_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.original_validity_register_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.original_validity_register_v1(c uuid,mode text,p jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog','auditar_sst' AS $fn$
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
END $fn$;

REVOKE ALL ON FUNCTION auditar_sst.original_technician_routine_v1() FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.original_technician_routine_v1() TO auditar_sst_api;

REVOKE ALL ON FUNCTION auditar_sst.original_validity_register_v1(uuid,text,jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.original_validity_register_v1(uuid,text,jsonb) TO auditar_sst_api;
