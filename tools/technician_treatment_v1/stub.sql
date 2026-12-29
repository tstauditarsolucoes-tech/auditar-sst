-- Test-only bed for the technician treatment checks (local Postgres 16).
-- Reuses the agenda bed (ADM, ADM2, T1 in A and B, T2 in A, T3 inactive,
-- clients, company A with a published inspection, findings f1-f3 and the
-- seeded conversations) and adds exact copies of the live QA functions
-- treatment_list and treatment_post (read from the QA branch on 29/12).
\ir ../technician_agenda_v1/stub.sql
UPDATE auditar_sst.companies SET name='Empresa A' WHERE legacy_id='qa-a';
UPDATE auditar_sst.companies SET name='Empresa B' WHERE legacy_id='qa-b';
CREATE TABLE auditar_sst.device_records(company_id uuid NOT NULL, table_name text NOT NULL, record_id text NOT NULL, deleted boolean NOT NULL DEFAULT false);

CREATE OR REPLACE FUNCTION auditar_sst.treatment_list(c uuid, t text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
DECLARE r text:=auditar_sst.treatment_role(c,t); n bigint; result jsonb;
BEGIN
SELECT count(*) INTO n FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t;
SELECT coalesce(jsonb_agg(x.event||jsonb_build_object('id','treat_'||x.request_id,'at',x.created_at,'author',x.author,'role',x.actor_role) ORDER BY x.created_at,x.request_id),'[]') INTO result FROM (SELECT * FROM auditar_sst.treatment_events WHERE company_id=c AND topic_id=t ORDER BY created_at DESC,request_id DESC LIMIT 150)x;
RETURN jsonb_build_object('ok',true,'companyId',c,'topicId',t,'events',result,'total',n,'hasEarlier',n>150,'sourcePreserved',true); END $function$;

CREATE OR REPLACE FUNCTION auditar_sst.treatment_post(c uuid, t text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'auditar_sst'
AS $function$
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
RETURN jsonb_build_object('ok',true,'id','treat_'||req,'at',stamp); END $function$;
