BEGIN;

-- Reverses 20261229-technician-treatment.sql: only the function goes away; the
-- conversations stay in treatment_events, where the client panel keeps them.
DROP FUNCTION IF EXISTS auditar_sst.technician_treatment_v1(text,jsonb);

COMMIT;
