\set ON_ERROR_STOP on
-- Extends the disposable finalized-guard fixture; never use production.
ALTER TABLE auditar_sst.findings ADD COLUMN status text NOT NULL DEFAULT 'open' CHECK(status IN ('open','awaiting_validation','resolved','archived'));
UPDATE auditar_sst.device_records SET payload='{"id":"final","company_id":"aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa","status":"Finalizada","checklist_type":"Vistoria QA","area":"Setor QA","date":"2026-12-23T09:00:00.123456","technician_signature_path":"PRIVATE_QA_SENTINEL","general_notes":"PRIVATE_QA_SENTINEL"}'
WHERE company_id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa' AND table_name='inspections' AND record_id='final';
UPDATE auditar_sst.device_records SET payload='{"id":"nc1","inspection_id":"final","answer_id":"a1","code":"NC1","description":"Proteção ausente","recommendation":"Instalar proteção","classification":"Crítica","status":"Pendente","risk_identified":"PRIVATE_QA_SENTINEL"}'
WHERE company_id='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa' AND table_name='non_conformities' AND record_id='nc1';
INSERT INTO auditar_sst.device_records(company_id,table_name,record_id,server_version,payload) VALUES
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','answers','a1',16,'{"id":"a1","inspection_id":"final","question_text":"Proteção de máquinas","occurrences_json":"PRIVATE_QA_SENTINEL"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','answers','a2',17,'{"id":"a2","inspection_id":"final","question_text":"Sinalização"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','answers','a3',18,'{"id":"a3","inspection_id":"final","question_text":"Organização do setor"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','non_conformities','nc2',19,'{"id":"nc2","inspection_id":"final","answer_id":"a2","code":"NC2","description":"Placa substituída","recommendation":"","classification":"Média","status":"Concluída"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','non_conformities','nc3',20,'{"id":"nc3","inspection_id":"final","answer_id":"a3","code":"NC3","description":"Ação realizada","recommendation":"","classification":"Baixa","status":"Aguardando verificação"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','action_plans','p1',21,'{"id":"p1","inspection_id":"final","answer_id":"a1","nc_id":"nc1","due_date":"2026-12-30T00:00:00.000","status":"Pendente"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','action_plans','p2',22,'{"id":"p2","inspection_id":"final","answer_id":"a1","nc_id":"nc1","due_date":"2026-12-27T00:00:00-03:00","status":"Em andamento"}'),
 ('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','action_plans','p3',23,'{"id":"p3","inspection_id":"final","answer_id":"a1","nc_id":"nc1","due_date":"2026-12-24T00:00:00.000","status":"Concluído"}'),
 ('bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb','answers','a1',24,'{"id":"a1","inspection_id":"final","question_text":"PRIVATE_QA_SENTINEL"}'),
 ('bbbbbbbb-bbbb-4bbb-abbb-bbbbbbbbbbbb','action_plans','p1',25,'{"id":"p1","inspection_id":"final","answer_id":"a1","nc_id":"nc1","due_date":"2026-12-23T00:00:00.000","status":"Pendente"}');
