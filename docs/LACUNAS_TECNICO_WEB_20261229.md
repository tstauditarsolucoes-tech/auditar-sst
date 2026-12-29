# Lacunas do app do técnico na Central nova (29/12/2026)

Origem: vídeo do Luan testando a Web do técnico na homologação (13:18, sem áudio).

## Visto no vídeo

1. **Minha agenda:** "Transporte antigo desabilitado nesta homologação." e "Não foi possível consultar a agenda." A tela chama `agenda_tecnicos_v1` pelo transporte antigo.
2. **Comunicação e tratativas:** "Configure a Central antes de preparar mensagens." A tela chama `client_treatment_v2` pelo transporte antigo.
3. **Ronda Expressa:** a tela fica em branco depois de carregar. `express_round_screen.dart` usa `dart:io` (`File(...).existsSync()`), que não funciona na Web, e também `DeviceSyncService` e os rascunhos na nuvem pelo transporte antigo.

Funcionaram no vídeo: Central Executiva, empresas, página da empresa (visão geral, vistorias, NCs, ações, PGR), biblioteca de checklists, Central inteligente, Central de gestão, configurações, linha do tempo, menu de visita.

## Causa comum

`lib/services/apps_script_http.dart` recusa toda chamada ao transporte antigo quando o app está no modo da Central nova (`neonOriginalQa`). As funções que ainda dependem dele não foram ligadas na Central nova, e o servidor do Fly não responde a essas ações.

## Funções que ainda usam o transporte antigo

| Tela ou serviço | Ação antiga | Caminho na Central nova hoje |
|---|---|---|
| Minha agenda (`technician_agenda_screen.dart`) | `agenda_tecnicos_v1` | nenhum |
| Tratativas (`client_treatment_inbox_screen.dart`) | `client_treatment_v2` | nenhum no app (o painel do cliente já tem a caixa) |
| Assistente de IA (`ai_assistant_service.dart`, 9 chamadas) | `ai_assistant` | parcial |
| PGR (`pgr_service.dart`) | `pgr_upload` | nenhum |
| E-mail de relatório (`report_email_service.dart`) | `report_email_send`, `report_email_history` | parcial |
| Importação de trabalhadores, treinamentos e exames | ações de importação por IA | nenhum |
| Modelos de relatório por IA (`report_template_ai_import_service.dart`) | IA | nenhum |
| Acompanhamento de obras (`worksite_followup_cloud_service.dart`) | `worksite_followup_sync_v1` | nenhum |
| Grupos de empresas (`company_organization.dart`) | `company_groups_sync_v1` | nenhum |
| Supervisão de técnicos (`admin_technician_supervision_screen.dart`) | `technician_supervision_v1` | nenhum |
| Biblioteca offline (`offline_knowledge_cloud_service.dart`) | `offline_knowledge_sync_v1` | parcial |
| Auditoria (`audit_service.dart`) | `audit_list` | nenhum |
| Lista de presença em papel (`paper_attendance_screen.dart`) | transporte antigo | nenhum |
| CIPA antiga: votação e publicação (`cipa_voting_service.dart`, `cipa_management_service.dart`) | `cipa_publish`, `cipa_participation`, `cipa_close` | a Minha CIPA nova cobre parte |
| Drive (`drive_service.dart`) e painel gerencial antigo (`management_panel_service.dart`) | transporte antigo | a conferir |

Sincronização de registros e fotos, documentos técnicos, Minha CIPA e login já usam a Central nova.

## Próximo passo

Ligar cada função na Central nova, em ordem de uso, sem remover nenhuma. Para cada uma: rota no servidor do Fly com o mesmo isolamento por empresa, patch no app, teste. Ronda Expressa na Web: tirar o uso de `dart:io` no caminho da Web.

## Prioridade do Luan (29/12)

1. **Primeiro:** agenda, tratativas e Ronda Expressa (as três do vídeo) e a IA no app (checklist, fotos, textos, relatórios e Ronda).
2. **Depois, também de uso frequente:** importações por IA (trabalhadores, treinamentos, exames, modelos), acompanhamento de obras e grupos de empresas, supervisão de técnicos e auditoria, lista de presença em papel e CIPA antiga.
3. **Por último, sem remover:** PGR com IA (vira base do PGR vivo) e e-mail de relatório.

## Notas de implementação: agenda (primeira da fila)

- Contrato antigo: `feature_sources/OperationalAgendaV1.gs`, ação `agenda_tecnicos_v1`, operações `list`, `create` e `status`.
  - `list`: o ADM vê todas as tarefas das empresas que acessa; o técnico vê só as dele. Filtro opcional por empresa; até 300 tarefas, ordenadas por `scheduledAt`, com `truncated`.
  - `create`: só ADM. Pede empresa, técnico ativo com acesso à empresa, título de 4 a 140 caracteres, descrição até 1.800, `scheduledAt`, `dueAt` opcional e não anterior, e `requestId` para repetição segura (dados diferentes no mesmo `requestId` dão conflito).
  - `status`: planned → in_progress, blocked, done ou cancelled; in_progress → blocked, done ou cancelled; blocked → in_progress, done ou cancelled. Só o ADM cancela. Bloqueio e conclusão pedem motivo de 5 a 500 caracteres. O técnico só mexe nas próprias tarefas.
  - Resposta em camelCase: `id`, `companyId`, `technicianId`, `title`, `description`, `scheduledAt`, `dueAt`, `status`, `createdBy`, `createdAt`, `updatedAt`, `lastReason`. Cada mudança grava um evento no histórico.
- A agenda geral da Central (`original_management_records_v1`, tipo `agenda`) é por empresa, sem técnico nem estados. É outro conceito; a agenda do técnico precisa de tabela própria.
- O app chama a Central nova pela classe de sessão do dispositivo: `_request(method, path, token, body, external:true)`, `_profile` (papel, empresas com `id`, `legacyId` e `role`) e `_generation`. É o mesmo caminho que a Minha CIPA injeta em `tools/minha_cipa_fly_v1/device_auth_methods.dart.txt`.
- Lição da prontidão: tabela ou função nova no esquema precisa entrar na lista de opcionais da contagem fixa do `fly_sst_prod/server.mjs`, e no verificador e no plano de produção.

## Situação em 29/12, tarde: agenda e tratativas publicadas na homologação

- Rota única `/api/v1/technician/legacy/<ação>` (chave `SST_TECH_LEGACY_QA`, só na homologação). O app, no modo da Central nova, manda para lá apenas as ações com rota; o resto continua recusado como antes.
- **Agenda** (`agenda_tecnicos_v1`): migração `20261229-technician-agenda.sql` aplicada no ramo QA. Testes locais em `tools/technician_agenda_v1` (21 mutantes mortos, volta testada).
- **Tratativas** (`client_treatment_v2`): migração `20261229-technician-treatment.sql` aplicada no ramo QA. Usa as mesmas conversas do Painel do Cliente (`treatment_events`, `treatment_list`, `treatment_post`). Testes locais em `tools/technician_treatment_v1` (20 mutantes mortos).
- Conferência no ramo QA, numa transação desfeita: o ADM listou os técnicos e criou uma tarefa para o Técnico A; o Técnico A listou, iniciou e concluiu; a caixa de tratativas, os assuntos, o envio e a leitura funcionaram; outra empresa foi recusada. Nada ficou gravado.
- As funções no QA têm a mesma impressão (md5 do corpo) das testadas localmente: agenda `7fb1fd05…`, auxiliar `9c7bc435…`, tratativas `ca441e07…`.
- Compilação Web 52573511830 (testes Flutter do patch incluídos), release `ed9a8a19`, implantação 2570221. Prontidão `ready`. Rota sem token 401, GET 405, ação fechada 503. `main.dart.js` servido igual ao da release (`f2ab6ac0…`).

### Próximos
- **Ronda Expressa na Web**: a tela fica em branco porque o rascunho usa arquivo (`path_provider`) e as fotos usam `dart:io`. Plano: rascunho no banco local do navegador, fotos no armazenamento local da Web (`SstFieldWebMedia`, tipo `ronda`), PDF lendo as fotos de lá. A sincronização da Ronda com a Central nova ainda não está ligada em nenhuma plataforma (`allowRonda` desligado); fica como etapa seguinte.
- **IA no app**: a Central do Fly ainda não tem a rota `/api/v1/companies/<id>/ai/assistant` ligada, e o app de homologação não tem a chave `GEMINI_API_KEY`. O código do serviço existe em `central_neon/original-ai-host-v2.mjs`.

## Ronda Expressa na Web (29/12, 7ª compilação)

- `tools/patch_express_round_web_v1.py`, só na cadeia Web: o rascunho da Ronda fica no banco local do navegador (mesmo documento e mesmas conferências de empresa e ronda) e as fotos no armazenamento local da Web desta conta e empresa (`SstFieldWebMedia`, tipo `ronda`, fotos reduzidas a até 512 KiB, limite de 30 MiB por empresa somando os relatórios de campo). O PDF (modelos comum e Padrão Auditar 3) lê as fotos de lá. Na Web não há cópia do rascunho na nuvem nem a fila antiga de mídia. O assistente offline usa os modelos embutidos, em memória.
- No Android e no Windows os auxiliares mantêm as chamadas de arquivo originais (o patch não entra na compilação nativa).
- Compilação 52576753298 (teste Flutter `sst_express_round_web_v1_test.dart` incluído), release `5b2b88dc`, junção `28cfeeef`. Implantação 2570489 na homologação: prontidão `ready`, rota da IA fechada (503), `main.dart.js` servido igual ao da junção (`bfb9347d…`).
- Pendente: a Ronda ainda não sobe para a Central nova em nenhuma plataforma (`allowRonda` desligado no app; as migrações 064 e 065 de fotos da Ronda existem). Sem isso, a Ronda feita no navegador fica só naquele navegador.

## IA no app (rota pronta, desligada)

- `fly_sst_prod/original-ai-runtime.mjs` liga a rota que o app já chama (`/api/v1/companies/<id>/ai/assistant`) ao serviço Gemini original, com orçamento diário no banco (`original_ai_reserve_v1`, já no QA) e só para as análises da lista `SST_AI_MODES_QA` (fotos e textos do app). Importações de PDF e PGR ficam fora.
- Falta: autorização do responsável para enviar fotos e textos ao Gemini do Google, o segredo `GEMINI_API_KEY` no app de homologação e o interruptor `SST_ORIGINAL_AI_QA = "true"`.

## Funções de campo mais escondidas na Web (decisão do Luan, 29/12)

- Pedido: as funções de uso em campo são para o app Android; na Web elas não saem, só ficam mais escondidas.
- `tools/patch_web_field_tools_v1.py`, só na cadeia Web: nova vistoria, visita rápida, Ronda Expressa e extintores saem do topo da tela inicial, das listas de acesso rápido, do menu lateral e dos atalhos da empresa. Elas ficam num cartão recolhido "Ferramentas de campo", no fim da tela inicial e da página da empresa, com o aviso "Em campo, use o app Android". Android e Windows não mudam.
- Ficou como está: "Atos e condições inseguras" (tem relatórios) e a Rotina SST, que é a área de layout do ChatGPT.
- A pergunta sobre o que fazer com o botão não foi respondida; adotei o cartão recolhido, que mantém tudo disponível.
- A verificação no navegador da compilação (`tools/test_fly_original_publication_media_v1.mjs`) passou a abrir o cartão para iniciar a vistoria; a primeira tentativa (52593777433) parou porque esperava o botão no menu lateral. Compilação 52594848557 aprovada, com o fluxo completo de vistoria, fotos, assinatura e relatório; release `0fa33ce6`; implantação 2571216. Prontidão `ready`; `main.dart.js` servido igual ao da release (`3aa7c86b…`).

## Ronda Expressa na Central nova (29/12, 9ª compilação)

- `tools/patch_ronda_central_sync_v1.py` (Web, Android e Windows), chave `SST_NEON_ORIGINAL_RONDA_SYNC_QA` (só homologação). Liga às telas originais a costura que já existia (`saveNewRonda`, `rondaAssetAccepted`) e o espaço privado de fotos `ronda-<id>` do servidor:
  - item novo vai para a Central com o manifesto das fotos; as fotos ficam numa fila privada do aparelho (`neon_original_ronda_photo_stage_v1`) e só sobem depois que a Central confirma o item, até 6 por rodada de sincronização;
  - edição de item já enviado (inclusive a revisão da IA) atualiza o texto e mantém o manifesto; trocar a foto de item já enviado é recusado com mensagem;
  - item anterior à sincronização continua só no aparelho, como antes;
  - o setor é cadastro só do aparelho e não vai para a Central (o nome do setor já vai no item); sem isso, a Web pararia de receber ao ver um setor que não tem;
  - foto que não for JPEG ou PNG de até 3 MB vai reduzida em JPEG; a foto do aparelho não muda;
  - PDF Padrão Auditar 3: foto do aparelho primeiro; a da Central só para item feito em outro aparelho (antes, na Web, esse modelo recusava as fotos guardadas no navegador).
- Servidor: nada novo; as migrações 064 e 065 e a cópia no R2 com recibo já estavam na homologação. Conferido no Neon de homologação com bloco desfeito: técnico da empresa A envia o item (aceito), grava a foto (`created`), lê de volta e o recibo do R2 da família `ronda` responde `ok`; também pela plataforma Web (porta da empresa A ligada).
- Teste Flutter `sst_ronda_central_sync_v1_test.dart` (9 testes): identificador da foto no formato da Ronda e estável; item novo com manifesto, sem caminho e sem setor do aparelho; só texto; foto ausente; item antigo; recusa sem sobra na fila; edição mantém o manifesto e recusa troca de foto; foto só depois da confirmação; 413, 403, 503, 401 e recibo errado mantêm a foto; item apagado limpa a fila.
- Compilação Web 52604148415 (todos os testes, verificação no navegador e pacote com a fila da Ronda), release `4730f1f4`. Implantação 2571552 no `auditar-sst-qa`: prontidão `ready`, pacote `ffbf7f7e…` igual ao da release; rota de fotos da Ronda recusa época errada (409) e sessão inválida (401).
- Android e Windows: o mesmo patch entra no workflow nativo (depois das ações antigas do técnico); compilação nativa a seguir.
- Pendências: apagar item da Ronda continua só no aparelho; na Web, os outros modelos de PDF (fora o Padrão 3) não mostram as fotos de item feito em outro aparelho; a cota de fotos da homologação é de 30 MB por empresa no Neon; na produção a Ronda ainda precisa do caminho de fotos por empresa no R2 (hoje só as fotos internas usam).
- Android e Windows de homologação: compilação nativa 52606291635 (merge `aa052773`, disparo `e485d3f2`), com as ações antigas do técnico (agenda e tratativas) e a Ronda na Central. Nas duas montagens: patch aplicado (modo nativo), análise sem erros e teste da Ronda com 9 testes aprovados. APK assinado: artefato 18181803594; Windows: artefato 18182124364.
