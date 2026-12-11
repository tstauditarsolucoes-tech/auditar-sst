# Envio original de PDF — homologação controlada

A rota POST /api/v1/companies/{uuid}/reports/email passa a usar a autenticação e o registro durável 082-original-report-email-log.sql existentes. Não usa Apps Script nem altera o Painel do Cliente.

Por segurança, o host está fechado por padrão e só aceita **um** envio previamente aprovado (mesmo usuário, empresa, vistoria, identificador persistente, destinatários, nome e SHA-256 do PDF). A reserva no banco, confirmada antes de chamar o provedor, impede repetição do identificador; erros ambíguos ficam UNKNOWN, sem reenvio automático. SENT significa aceitação pelo provedor, não recebimento na caixa.

Configurar exclusivamente no ambiente privado de homologação: SST_ORIGINAL_REPORT_EMAIL_QA=true, SST_REPORT_MAIL_QA_COMPANY, SST_REPORT_MAIL_QA_SUBJECT (sub do JWT), SST_REPORT_MAIL_QA_REQUEST_ID, SST_REPORT_MAIL_QA_INSPECTION, SST_REPORT_MAIL_QA_TO, SST_REPORT_MAIL_QA_CC (opcional), SST_REPORT_MAIL_QA_FILENAME, SST_REPORT_MAIL_QA_PDF_SHA256. Reutiliza SST_PANEL_MAIL_PROVIDER (gmail ou resend, explícito), SST_PANEL_MAIL_FROM e SST_GMAIL_APP_PASSWORD ou RESEND_API_KEY. Não copiar segredos ao repositório. A existência de segredos em outro executor não implica disponibilidade no Neon; verificar conectividade SMTP 465 ou HTTPS conforme provedor. Não habilitar para empresas reais.

Teste: node --test central_neon/original-report-email*.test.mjs central_neon/neon-functions-adapter-v1.test.mjs. Utiliza transporte simulado, sem rede real. Depois, em ambiente isolado e com autorização específica, usar PDF sintético válido, conferir SHA-256, enviar uma vez, verificar histórico SENT, repetir mesmo identificador e verificar ausência de novo envio. Confirmar manualmente recebimento e integridade do anexo. Desativar flag ao terminar.

Pendências: homologar provedor real e confirmar recebimento, interface de histórico no app, identidade persistente entre plataformas e autorização de destinatários de produção. A política de envio único de QA não é política de produção. Não desativar Apps Script globalmente.

## Integração da tela original

O serviço ReportEmailService original é adaptado na montagem QA antes de consultar a URL/chave do Apps Script. A mesma tela, confirmação, destinatários cadastrados e gerador de PDF são preservados. O ID passa a ser report- + SHA-256 do JSON de [UUID da empresa, vistoria, destinatário normalizado, cópia normalizada, nome do PDF, SHA-256 dos bytes]. Configure esse ID no piloto. PDFs regenerados com bytes diferentes são novas versões e ainda exigem nova autorização; o controle atual é por usuário e solicitação, não entre usuários. O cliente não faz reenvio automático. Não confundir resposta do provedor com entrega. A inspeção de metadados de 09/12 não encontrou os segredos SMTP/Resend na função auditarsst; a função panelmail listou apenas SST_PANEL_MAIL_DATABASE_URL. Nenhum segredo foi lido ou copiado. A integração de código não equivale à ativação no Neon.

## Histórico QA (migração adicional)

A migração 092-original-report-email-history.sql é candidata, ainda não aplicada. Coordenador deve revisar a numeração junto às outras branches e aplicar após 082-original-report-email-log.sql. A leitura GET /api/v1/companies/{uuid}/reports/email/history usa flag independente SST_ORIGINAL_REPORT_EMAIL_HISTORY_QA, sem credenciais do remetente. Retorna até 50 envios próprios da empresa, nunca PDFs ou fingerprints. A tela original filtra a vistoria atual. SENT = aceito pelo provedor; UNKNOWN/SENDING não autorizam repetição. Sem consulta real até a migração e publicação coordenadas.

## Evidências de homologação — 09/12/2026

- GitHub Actions 48438867936: jobs client e email concluídos com sucesso (commit 42cac6e). Testes de integração host/router e transporte Dart isolado; não equivalem ao APK integral.
- Neon projeto tst, branch br-noisy-mode-bess53yc: migração 092 executada temporariamente dentro de subtransação PostgreSQL, 52 envios de um técnico e 2 de outro, 2 empresas e 2 identidades sintéticas. Aprovados limite 50, ordem decrescente, estados UNKNOWN/SENDING, privacidade, isolamento entre atores da mesma empresa, negação de outra empresa e de identidade inexistente, EXECUTE para auditar_sst_api e ausência de EXECUTE público. A subtransação reverteu DDL e dados. Consulta posterior: função de histórico ausente, 0 logs e 0 usuários sintéticos. Nenhuma alteração persistente.
- Incluídos testes específicos do cliente GET histórico, adaptação do botão e resolução/importação da versão SMTP com transporte MIME local (sem envio de e-mail).
- A migração definitiva e publicação dependem da integração coordenada. O envio real segue bloqueado por falta de credenciais e escopo de piloto aprovado.

## Evidência de 10/12/2026

GitHub Actions 48440806831 (06f71c4): client, email e dependency concluídos com sucesso, incluindo npm install da versão exata do nodemailer 10.6.5 e MIME local com anexo, sem transmissão. Habilitado o workflow de montagem integral original também nesta branch exclusiva, sem deploy ou credenciais. A branch de integração não foi modificada. O coordenador pode remover a inclusão temporária desta branch na lista de triggers após homologação. O histórico SQL permanece validado por rollback; nenhuma migração definitiva ou envio real efetuado.

## Correção de montagem integral — 10/12/2026

A execução 48519776279 falhou no patch de histórico em Android e Windows: o botão de vistoria mudou em versões posteriores; Web ficou pulado. Testes isolados 48519776284 aprovados. Corrigido para reutilizar a Central de documentos e a aba de histórico original, sem adicionar botão de vistoria. Em QA, a central usa apenas o histórico autenticado Neon e a rota individual por destinatário, sem UUID local aleatório; mantém a lista original de até 10 destinatários, interrompendo o lote na primeira resposta incerta. O histórico indisponível mostra aviso; não implica ausência de envios. O piloto ainda permite somente o envelope previamente autorizado. Reexecução integral solicitada pelo push. Sem alteração no Painel do Cliente, IA ou main.

## Resultado integral — 11/12/2026

- 48564451156: client, email e dependency aprovados.
- 48564451104: catálogo aprovado; Android e Windows ultrapassaram o patch de e-mail, mas falharam no patch compartilhado de usuários (tools/patch_neon_original_entry_qa_v1.py:475, inject initState). O arquivo source_overrides/Auditar_SST_v1_5_dashboard/lib/screens/users_screen.dart tem dois initState (linhas 22 e 167) e dois build (65 e 229), de classes distintas. Coordenação/cadastro deve limitar a adaptação à classe _UsersScreenState, preservando a segunda classe, e executar montagem integral. Web ficou pulado. Não alterar cadastro nesta branch.
- Neon auditarsst: verificação de nomes de configuração não encontrou credenciais SMTP/Resend; somente SST_ADMIN_QA_EMAIL. O ambiente GitHub auditar-email e fluxo main existente não disponibilizam segredos via connector. Não copiar segredos para logs, repositório ou chat.
- Adicionado gerador puro makeSyntheticReportPdf e prepareSyntheticReportMail em original-report-email-qa-payload-v1.mjs, para construir PDF de teste válido e envelope/id/hash exatos sem rede nem dados de clientes. Usar somente empresa/identidade sintéticas autorizadas e o próprio Gmail remetente, explicitamente fornecido no ambiente protegido. O gerador não ativa flags, não implanta nem envia. Testes exercitam xref e comprimento do stream e aprovação exata do host.
- Pendências: integração coordenada de 092 e código de servidor, compilação integral após correção de cadastro, configuração protegida do remetente (ou transporte aprovado pelo coordenador), autorização do piloto e verificação de recebimento real. Não liberar para produção; política atual permite apenas um envelope QA, não envio automático geral.

## Teste de Gmail com anexo — fluxo preparado para integração

A execução 48813748488 concluiu client, email e dependency com sucesso, incluindo o PDF sintético. Adicionado workflow manual report-email-gmail-check.yml, restrito à main, primeira tentativa, confirmação textual explícita e ambiente protegido auditar-email. Não é agendado e não recebe destinatários externos; envia somente ao próprio Gmail configurado e utiliza PDF sintético. Não altera nem reutiliza o fluxo de avisos do Painel do Cliente. A branch exclusiva não tem acesso ao ambiente protegido main; o fluxo não foi executado. Após integração autorizada, pode validar recebimento e abertura do anexo no Gmail, mas não substitui o teste ponta a ponta do Neon (credenciais/rota ativa/reserva/histórico). Não executar novamente sem verificar a caixa de entrada. A coordenação deve escolher a configuração segura do remetente no serviço Neon para produção. Nenhuma credencial copiada ou exibida.

## Aplicação definitiva 092 na Central de homologação — 11/12/2026

Autorizada pelo usuário. Projeto tst (plain-lake-39845601), branch sst-api-homologacao (br-noisy-mode-bess53yc), neondb. Antes: 15:42:06 UTC, LSN 0/324E380, função ausente, tabela 082 presente, 0 logs. Retenção PITR 21600 segundos; snapshot recusado pelo Neon por ser branch não raiz. Criada branch de recuperação sem compute sst-recovery-pre-092-email-20261211 (br-sweet-surf-be5le97f), parent br-noisy-mode-bess53yc, LSN 0/324E488, criada 15:42:29 UTC e confirmada ready. Manter até conclusão da homologação; nenhuma restauração executada. O snapshot não foi criado.

Aplicada exclusivamente 092-original-report-email-history.sql (blob a40b7a9e48a1b3f63be2e7bf0171ad5a51055a0f) em transação única com guarda de pré-condições e verificação de permissões. Verificação após commit às 15:42:55 UTC, LSN 0/324FAC8: função presente, EXECUTE para auditar_sst_api, sem EXECUTE público. Repetida validação funcional de 54 registros sintéticos, isolamento por empresa e usuário, limite, ordem, estados e negação de sessão inexistente; subtransação revertida. Consulta final: função persistida, 0 logs, 0 identidades sintéticas, PUBLIC revogado. Produção não alterada. Outras migrações são responsabilidade da coordenação. Nenhuma publicação de função, flag ou envio de e-mail efetuada; a rota HTTP e o Gmail ainda dependem da integração e homologação operacional.

## Preparação da publicação coordenada — 11/12/2026

Função auditarsst permanece na implantação 48 (09/12/2026 16:21 UTC). A branch de integração ainda aponta a 683b6b5 e os PRs 102/104/105/108 permanecem abertos, portanto um bundle isolado não é versão integrada e não deve substituir a função ativa. Habilitado o workflow existente test-neon-functions-bundle-v1.yml na branch de e-mail, incluindo os testes do serviço e verificação no bundle de que POST de envio e GET de histórico retornam 503 por padrão. Preservadas verificações do painel original. O ZIP é exclusivamente candidato de homologação; publicar apenas o bundle da integração coordenada, após revisão dos PRs e verificação da implantação ativa. A migração 092 já está aplicada; credenciais/flags e publicação continuam pendentes.
