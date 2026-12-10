# Envio original de PDF — homologação controlada

A rota POST /api/v1/companies/{uuid}/reports/email passa a usar a autenticação e o registro durável 082-original-report-email-log.sql existentes. Não usa Apps Script nem altera o Painel do Cliente.

Por segurança, o host está fechado por padrão e só aceita **um** envio previamente aprovado (mesmo usuário, empresa, vistoria, identificador persistente, destinatários, nome e SHA-256 do PDF). A reserva no banco, confirmada antes de chamar o provedor, impede repetição do identificador; erros ambíguos ficam UNKNOWN, sem reenvio automático. SENT significa aceitação pelo provedor, não recebimento na caixa.

Configurar exclusivamente no ambiente privado de homologação: SST_ORIGINAL_REPORT_EMAIL_QA=true, SST_REPORT_MAIL_QA_COMPANY, SST_REPORT_MAIL_QA_SUBJECT (sub do JWT), SST_REPORT_MAIL_QA_REQUEST_ID, SST_REPORT_MAIL_QA_INSPECTION, SST_REPORT_MAIL_QA_TO, SST_REPORT_MAIL_QA_CC (opcional), SST_REPORT_MAIL_QA_FILENAME, SST_REPORT_MAIL_QA_PDF_SHA256. Reutiliza SST_PANEL_MAIL_PROVIDER (gmail ou resend, explícito), SST_PANEL_MAIL_FROM e SST_GMAIL_APP_PASSWORD ou RESEND_API_KEY. Não copiar segredos ao repositório. A existência de segredos em outro executor não implica disponibilidade no Neon; verificar conectividade SMTP 465 ou HTTPS conforme provedor. Não habilitar para empresas reais.

Teste: node --test central_neon/original-report-email*.test.mjs central_neon/neon-functions-adapter-v1.test.mjs. Utiliza transporte simulado, sem rede real. Depois, em ambiente isolado e com autorização específica, usar PDF sintético válido, conferir SHA-256, enviar uma vez, verificar histórico SENT, repetir mesmo identificador e verificar ausência de novo envio. Confirmar manualmente recebimento e integridade do anexo. Desativar flag ao terminar.

Pendências: homologar provedor real e confirmar recebimento, interface de histórico no app, identidade persistente entre plataformas e autorização de destinatários de produção. A política de envio único de QA não é política de produção. Não desativar Apps Script globalmente.
