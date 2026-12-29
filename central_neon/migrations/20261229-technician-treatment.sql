BEGIN;

-- Treatments (client_treatment_v2) for the Auditar team in the app, on the new
-- central. Same contract as feature_sources/ClientPortalTreatments_v1.gs:
-- inbox, topics, list and post. The conversations are the central's own
-- treatment_events, the same ones the client panel reads and writes, through
-- the existing treatment_list and treatment_post (their rules are unchanged).
-- Companies come and go as the app's legacy ids. No table; one checked function.
CREATE OR REPLACE FUNCTION auditar_sst.technician_treatment_v1(mode text, p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog', 'auditar_sst' AS $function$
DECLARE a uuid:=auditar_sst.actor_id(); staff boolean; c uuid; cl text; t text; result jsonb;
 denied constant jsonb:=jsonb_build_object('ok',false,'code','ACCESS_DENIED','message','Empresa ou assunto não autorizado.');
 invalid constant jsonb:=jsonb_build_object('ok',false,'code','INVALID_INPUT','message','Confira a empresa, o assunto e a mensagem: texto de 1 a 1.600 caracteres, prazo AAAA-MM-DD e ação existente no plano.');
 unavailable constant jsonb:=jsonb_build_object('ok',false,'code','TOPIC_UNAVAILABLE','message','Ocorrência não está publicada para esta empresa.');
BEGIN
 SELECT true INTO staff FROM auditar_sst.identities i JOIN auditar_sst.legacy_user_access l ON l.identity_id=i.id
  WHERE i.id=a AND i.active AND l.legacy_active AND l.legacy_role IN ('admin','tecnico');
 IF a IS NULL OR staff IS NULL THEN RETURN denied; END IF;
 IF mode IS NULL OR mode NOT IN ('inbox','topics','list','post') OR p IS NULL OR jsonb_typeof(p)<>'object' THEN
  RETURN jsonb_build_object('ok',false,'code','INVALID_MODE','message','Operação de tratativas não reconhecida.'); END IF;
 -- A company comes as the app's legacy id (or the central id), never guessed.
 IF jsonb_typeof(p->'companyId')='string' AND btrim(p->>'companyId')<>'' THEN
  SELECT co.id,coalesce(co.legacy_id,co.id::text) INTO c,cl FROM auditar_sst.companies co
   WHERE co.active AND (co.legacy_id=p->>'companyId' OR co.id::text=lower(p->>'companyId')) LIMIT 1;
  IF c IS NULL OR NOT coalesce(auditar_sst.staff_access(a,c),false) THEN RETURN denied; END IF;
 END IF;

 IF mode='inbox' THEN
  WITH comp AS (
   SELECT co.id,coalesce(co.legacy_id,co.id::text) legacy,left(co.name,140) name FROM auditar_sst.companies co
   WHERE co.active AND (c IS NULL OR co.id=c) AND coalesce(auditar_sst.staff_access(a,co.id),false)
  ), topics AS (
   SELECT comp.id company_id,'GERAL'::text topic_id,'Conversa geral'::text title FROM comp
   UNION ALL
   SELECT f.company_id,f.id::text,left(f.title,180) FROM auditar_sst.findings f JOIN comp ON comp.id=f.company_id
    JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
   WHERE f.status<>'archived' AND i.status='published'
  ), ev AS (
   SELECT e.company_id,e.topic_id,e.request_id,e.actor_role,e.author,e.event,e.created_at
   FROM auditar_sst.treatment_events e JOIN topics x ON x.company_id=e.company_id AND x.topic_id=e.topic_id
  ), last AS (
   SELECT DISTINCT ON (company_id,topic_id) company_id,topic_id,actor_role,author,coalesce(event->>'type','') typ,
    left(coalesce(event->>'message',''),240) msg,created_at
   FROM ev ORDER BY company_id,topic_id,created_at DESC,request_id DESC
  ), due AS (
   SELECT DISTINCT ON (company_id,topic_id) company_id,topic_id,event->>'dueDate' due_date FROM ev
   WHERE actor_role<>'cliente' AND coalesce(event->>'dueDate','')<>''
   ORDER BY company_id,topic_id,created_at DESC,request_id DESC
  ), act AS (
   SELECT DISTINCT ON (company_id,topic_id) company_id,topic_id,event->>'actionId' action_id FROM ev
   WHERE coalesce(event->>'actionId','')<>''
   ORDER BY company_id,topic_id,created_at DESC,request_id DESC
  ), counts AS (SELECT company_id,topic_id,count(*) n FROM ev GROUP BY company_id,topic_id
  ), rows AS (
   SELECT comp.legacy company_id,comp.name company_name,x.topic_id,x.title,l.created_at,l.typ,l.msg,left(l.author,120) author,l.actor_role,k.n,
    CASE WHEN l.typ='eficacia_confirmada' THEN 'Concluída' WHEN l.actor_role='cliente' THEN 'Aguardando Auditar'
     WHEN l.typ='solicitar_verificacao' THEN 'Aguardando verificação' ELSE 'Aguardando cliente' END status,
    coalesce(d.due_date,'') due_date,coalesce(z.action_id,'') action_id,
    l.typ<>'eficacia_confirmada' AND coalesce(d.due_date,'')<>'' AND d.due_date<to_char(now() AT TIME ZONE 'America/Sao_Paulo','YYYY-MM-DD') overdue
   FROM topics x JOIN comp ON comp.id=x.company_id
    JOIN last l ON l.company_id=x.company_id AND l.topic_id=x.topic_id
    JOIN counts k ON k.company_id=x.company_id AND k.topic_id=x.topic_id
    LEFT JOIN due d ON d.company_id=x.company_id AND d.topic_id=x.topic_id
    LEFT JOIN act z ON z.company_id=x.company_id AND z.topic_id=x.topic_id
  )
  SELECT jsonb_build_object('ok',true,
   'threads',coalesce((SELECT jsonb_agg(jsonb_build_object('companyId',r.company_id,'companyName',r.company_name,'topicId',r.topic_id,'title',r.title,
     'updatedAt',to_char(r.created_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'lastType',r.typ,'lastMessage',r.msg,'lastAuthor',r.author,
     'lastRole',r.actor_role,'status',r.status,'events',r.n,'dueDate',r.due_date,'actionId',r.action_id,'overdue',r.overdue)
     ORDER BY r.created_at DESC,r.company_id,r.topic_id)
    FROM (SELECT * FROM rows ORDER BY created_at DESC,company_id,topic_id LIMIT 120) r),'[]'::jsonb),
   'total',(SELECT count(*) FROM rows),'truncated',(SELECT count(*) FROM rows)>120,
   'summary',jsonb_build_object('awaitingAuditar',(SELECT count(*) FROM rows WHERE status='Aguardando Auditar'),
    'awaitingClient',(SELECT count(*) FROM rows WHERE status='Aguardando cliente'),
    'awaitingVerification',(SELECT count(*) FROM rows WHERE status='Aguardando verificação'),
    'overdue',(SELECT count(*) FROM rows WHERE overdue)))
  INTO result;
  RETURN result;
 END IF;

 IF c IS NULL THEN RETURN invalid; END IF;
 IF mode='topics' THEN
  SELECT jsonb_build_object('ok',true,'topics',jsonb_build_array(jsonb_build_object('id','GERAL','title','Comunicação geral'))||
   coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id::text,'title',x.title,'sector','','status',x.st) ORDER BY x.updated_at DESC,x.title,x.id)
    FROM (SELECT f.id,left(f.title,160) title,f.updated_at,
     CASE f.status WHEN 'resolved' THEN 'Resolvida conforme publicação' WHEN 'awaiting_validation' THEN 'Aguardando validação' ELSE '' END st
     FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
     WHERE f.company_id=c AND f.status<>'archived' AND i.status='published' ORDER BY f.updated_at DESC,f.title,f.id LIMIT 250) x),'[]'::jsonb))
  INTO result;
  RETURN result;
 END IF;

 t:=CASE WHEN jsonb_typeof(p->'topicId')='string' THEN p->>'topicId' ELSE '' END;
 IF char_length(t) NOT BETWEEN 1 AND 100 THEN RETURN invalid; END IF;
 IF mode='list' THEN
  BEGIN
   result:=auditar_sst.treatment_list(c,t);
  EXCEPTION WHEN insufficient_privilege THEN RETURN unavailable;
  END;
  RETURN result||jsonb_build_object('companyId',cl);
 END IF;

 -- post: the record keeps every rule of treatment_post (types for the team,
 -- request id, deadlines, linked action, effectiveness evidence, limits).
 IF jsonb_typeof(p->'record') IS DISTINCT FROM 'object' THEN RETURN invalid; END IF;
 BEGIN
  result:=auditar_sst.treatment_post(c,t,p->'record');
 EXCEPTION
  WHEN insufficient_privilege THEN
   IF t<>'GERAL' AND NOT EXISTS(SELECT 1 FROM auditar_sst.findings f JOIN auditar_sst.inspections i ON i.company_id=f.company_id AND i.id=f.inspection_id
     WHERE f.company_id=c AND f.id::text=t AND f.status<>'archived' AND i.status='published') THEN RETURN unavailable; END IF;
   RETURN jsonb_build_object('ok',false,'code','ACCESS_DENIED','message','Este tipo de mensagem não é permitido à equipe Auditar neste assunto.');
  WHEN invalid_parameter_value OR invalid_datetime_format OR datetime_field_overflow THEN RETURN invalid;
  WHEN unique_violation THEN
   RETURN jsonb_build_object('ok',false,'code','REQUEST_COLLISION','message','Este envio já foi registrado com outro conteúdo. Remova o pendente e escreva de novo.');
  WHEN check_violation THEN
   RETURN jsonb_build_object('ok',false,'code','TOPIC_LIMIT','message','Esta conversa chegou ao limite de mensagens.');
 END;
 RETURN result;
END $function$;
REVOKE ALL ON FUNCTION auditar_sst.technician_treatment_v1(text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auditar_sst.technician_treatment_v1(text,jsonb) TO auditar_sst_api;

COMMIT;
