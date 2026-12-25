-- Rollback of 20261225-original-panel-config.sql. Saved configurations are
-- discarded; every panel returns to the default selection of the original UI.
BEGIN;
DROP FUNCTION IF EXISTS auditar_sst.original_panel_config_v1(text,uuid,jsonb,uuid);
DROP FUNCTION IF EXISTS auditar_sst.original_panel_config_valid_v1(jsonb);
DROP TABLE IF EXISTS auditar_sst.original_panel_config_v1;
COMMIT;
