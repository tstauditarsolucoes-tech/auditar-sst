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
