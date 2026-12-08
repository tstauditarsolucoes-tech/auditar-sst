CREATE TABLE auditar_sst.external_reports_v1(
 company_id uuid NOT NULL REFERENCES auditar_sst.companies(id),
 id uuid NOT NULL,
 filename text NOT NULL CHECK(length(filename) BETWEEN 1 AND 200),
 sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 data bytea NOT NULL CHECK(octet_length(data) BETWEEN 16 AND 2097152 AND sha256=encode(pg_catalog.sha256(data),'hex')),
 status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','published')),
 inspection_id uuid,
 review jsonb,
 created_by uuid NOT NULL REFERENCES auditar_sst.identities(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 published_by uuid REFERENCES auditar_sst.identities(id),
 published_at timestamptz,
 PRIMARY KEY(company_id,id), UNIQUE(company_id,sha256),
 FOREIGN KEY(company_id,inspection_id) REFERENCES auditar_sst.inspections(company_id,id),
 CHECK((status='draft' AND inspection_id IS NULL AND review IS NULL AND published_by IS NULL AND published_at IS NULL) OR (status='published' AND inspection_id IS NOT NULL AND review IS NOT NULL AND published_by IS NOT NULL AND published_at IS NOT NULL))
);

ALTER TABLE auditar_sst.external_reports_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON auditar_sst.external_reports_v1 FROM PUBLIC,auditar_sst_api;

CREATE OR REPLACE FUNCTION auditar_sst.report_priority_v1(raw text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO pg_catalog AS $$
 SELECT CASE lower(translate(btrim(coalesce(raw,'')),'áàâãéêíóôõúçÁÀÂÃÉÊÍÓÔÕÚÇ','aaaaeeioooucAAAAEEIOOOUC'))
 WHEN 'imediato' THEN 'critical' WHEN 'imediata' THEN 'critical' WHEN 'critica' THEN 'critical' WHEN 'critico' THEN 'critical' WHEN 'grave' THEN 'critical' WHEN 'critical' THEN 'critical'
 WHEN 'alta' THEN 'high' WHEN 'alto' THEN 'high' WHEN 'high' THEN 'high'
 WHEN 'media' THEN 'medium' WHEN 'medio' THEN 'medium' WHEN 'medium' THEN 'medium'
 WHEN 'baixa' THEN 'low' WHEN 'baixo' THEN 'low' WHEN 'low' THEN 'low'
 ELSE NULL END
$$;

CREATE OR REPLACE FUNCTION auditar_sst.external_report_v1(c uuid,rid uuid,mode text,p jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
DECLARE a uuid:=auditar_sst.actor_id(); row_ auditar_sst.external_reports_v1%ROWTYPE; raw bytea; h text; fname text; iid uuid; f jsonb; priority text; idx int:=0; fids jsonb:='[]'; result jsonb;
BEGIN
 IF a IS NULL OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) OR mode IS NULL OR mode NOT IN ('list','read','file','upload','publish') THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
 IF mode IN ('upload','publish') THEN
  PERFORM 1 FROM auditar_sst.companies WHERE id=c FOR UPDATE;
  IF NOT FOUND OR NOT coalesce(auditar_sst.company_role(c) IN ('technician','auditar_admin'),false) OR NOT auditar_sst.staff_access(a,c) THEN RAISE EXCEPTION 'forbidden' USING ERRCODE='42501'; END IF;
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
END $$;

CREATE OR REPLACE FUNCTION auditar_sst.client_findings_filter_v1(c uuid,classification text DEFAULT NULL,s text DEFAULT NULL,lim int DEFAULT 100,off int DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog,auditar_sst AS $$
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

REVOKE ALL ON FUNCTION auditar_sst.report_priority_v1(text),auditar_sst.external_report_v1(uuid,uuid,text,jsonb),auditar_sst.client_findings_filter_v1(uuid,text,text,int,int) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION auditar_sst.external_report_v1(uuid,uuid,text,jsonb),auditar_sst.client_findings_filter_v1(uuid,text,text,int,int) TO auditar_sst_api;
