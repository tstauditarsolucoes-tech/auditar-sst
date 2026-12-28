# Painel do Cliente: registros de gestão e caixa de entrada (homologação, 28/12/2026)

## O que passou a funcionar

| Módulo do painel original | Antes | Agora |
|---|---|---|
| Agenda e prazos, Documentos e validades, Acidentes e ocorrências | sempre vazios; "+ Adicionar registro" falhava | a Central ADM adiciona e edita; cliente e técnico da empresa veem |
| Solicitações à Auditar | o envio do cliente falhava | o cliente envia (máx. 20 por dia por empresa); a ADM vê e atualiza a situação |
| Comunicação e tratativas: caixa de entrada | "Sem acesso à caixa de entrada" | resumo "Aguardando Auditar / Aguardando cliente / Atrasados" e lista de assuntos, do mais recente ao mais antigo |

Regra da caixa de entrada: a última mensagem define o estado (cliente escreveu por último = aguardando Auditar; Auditar escreveu = aguardando cliente; "eficácia confirmada" = concluído). Prazo vencido = último prazo informado na conversa já passou e o assunto não foi concluído. O cliente sem permissão de não conformidades vê só a comunicação geral.

## Peças

- Migração `central_neon/migrations/20261228-original-panel-management.sql` e `-rollback.sql`: tabela `original_management_records_v1`, funções `original_management_record_v1` (read_many, save, request) e `treatment_inbox_v1`.
- Testes do banco: `tools/panel_management_v1/` (Postgres 16 local, aplicar, reverter e reaplicar).
- Servidor: ações `clientPortalAdminSaveManagementRecord`, `clientPortalSubmitRequest`, `clientPortalTreatmentInbox` em `fly_sst_prod/original-panel-actions.mjs`; `managementRecords` anexado aos dados da empresa em `original-panel-runtime.mjs`; checagem `management_ok` em `server.mjs`.

## Publicação (feita na homologação)

1. Código: commit 48b00bcc, deploy Fly 2563122. As flags `SST_R2_PRIMARY_INTERNAL_QA` (segredo do Fly) e `SST_CLIENT_INVITE_QA` continuaram ativas.
2. Migração no banco de homologação (`br-snowy-lab-besdjf1f`). Funções iguais às testadas: md5 do código `17d5cecb4df72e59bec9ecf3b253de72` (registros) e `c203f3e2630d23d673f686f7f334f2aa` (caixa de entrada); só a API executa; tabela privada.
3. Conferência: saúde `database: ready`; caixa de entrada real da empresa de teste A mostra a conversa geral "Aguardando Auditar"; leitura dos registros das empresas QA A e B responde vazia; chamada sem sessão responde 401.

## Ainda falta no painel

- Grupos e unidades (`agGroupRollup`, `agUnitPortalData`, `agUnitCompanyLogo`, `agGetFile`).
- Excluir registro de gestão (hoje só editar e mudar a situação).
- Botão para cancelar convite de cliente.
