-- Reversão de 20261228-technical-documents.sql. ATENÇÃO: apaga os documentos
-- técnicos sincronizados e as referências das fotos (os objetos no R2 ficam).
-- Os aparelhos mantêm as suas cópias locais. Retirar antes o servidor que usa
-- estes objetos, ou ele deixa de responder pela verificação de prontidão.
DROP FUNCTION IF EXISTS auditar_sst.technical_document_v1(text,uuid,jsonb);
DROP TABLE IF EXISTS auditar_sst.technical_documents_v1;
DROP TABLE IF EXISTS auditar_sst.technical_document_media_v1;
