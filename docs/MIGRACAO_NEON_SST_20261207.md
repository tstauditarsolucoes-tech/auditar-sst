# Migração Neon — Auditar SST (07/12/2026)

Escopo: exclusivamente Auditar SST Android, Windows, painel original e integração Minha CIPA. Não alterar Gestão EPI/EPI Campo, main, instalações atuais ou Apps Script em produção. O controle de EPIs interno do SST permanece. Alertas de exames fora do escopo.

## Estado confirmado

Base da branch: feature/checklists-busca-inteligente-20261130 (PR #94, encadeada a #93, #92, #90 e linha #87). A montagem completa por patches precisa ser validada; não confundir pubspec da base legada com versão final. Preservar APR/AR/PT/PET e assinaturas, Ronda, vistorias, biblioteca, investigação, CIPA, relatórios e recursos anteriores.

Nesta etapa foram adicionados feature_sources/neon_sync_transport_v1.dart, teste de contrato, gate central_neon/sync_epoch.mjs, teste Node e workflow isolado. Não há alteração das telas, SQLite, autenticação existente ou mecanismo Apps Script. Não há APK/EXE novo nem sincronização habilitada.

## Contrato da nova Central

- HTTPS, JWT individual, sem chave compartilhada no binário, sem seguir redirecionamentos.
- GET /api/v1/sync/capabilities: protocolo sst-sync-v1 e epoch provisionado no servidor, para conta ativa admin/técnico.
- GET /api/v1/companies/:uuid/sync/pull?epoch=...&sinceVersion=...&limit=...
- POST /api/v1/companies/:uuid/sync/push?epoch=...: operation_id UUID, deviceId, platform, changes contendo table, id, companyId UUID, deleted, localVersion, baseServerVersion e payload quando não excluído.
- POST /api/v1/companies/:uuid/sync/publish-inspection?epoch=...: publicação explícita, não automática.
- Não gerar novo operation_id para reenvio do mesmo lote após timeout; persistir corpo e ID em fila nova segregada por conta/empresa/epoch.
- Resposta acceptedChanges e conflicts separadas. Marcar como enviado somente o registro aceito com mesma versão local. Não sobrescrever pendência local com pull. Salvar cursor e aplicação remota na mesma transação. Respostas desconhecidas bloqueiam avanço.
- O epoch não é segredo nem autenticação. Não reaproveitar o cursor nem a fila do Apps Script. Não transferir automaticamente históricos locais. A autorização de cada empresa continua no banco.

## Pendências de liberação

1. Versionar a API completa, revisar rotas/contratos antigos, autenticação individual e vinculação de empresas. Configurar secrets no servidor por meio protegido, sem expô-los.
2. Implementar fila SQLite dedicada, mapeamento de chaves estrangeiras/empresas, versão por registro, sincronização por conta/empresa, conflitos, logout/conta desativada, recuperação offline, e início vazio (somente dados novos). O transporte já escrito não substitui o serviço operacional.
3. Testar montagem integral Android e Windows, assinatura original do APK, versionCode, instalação sem desinstalar, rollback, PDF, mídia e fotos privadas. Nunca habilitar dois sincronizadores ao mesmo tempo.
4. Painel Cliente/Gerencial/ADM e grupos; tratativas, EPI interno, CIPA, agenda, biblioteca, obras, supervisão, notificações de treinamento e relatórios. Conectar o Minha CIPA ao mesmo backend mantendo a interface. Configurar envio e armazenamento privado, sem avisos de exames.
5. Publicar API integral na Vercel protegida, validar login real, integrações e isolamento entre empresas. Não remover Apps Script até aceite ponta a ponta das quatro plataformas.


## Etapa de fila local — 07/12/2026

- CI anterior do contrato: run 47953899335, três jobs aprovados (Node, Dart Linux e Dart Windows).
- `feature_sources/neon_sync_outbox_v1.dart`: três tabelas auxiliares novas, isoladas por subject autenticado/empresa/epoch. Fila vazia no primeiro uso; sem varredura ou importação de tabelas legadas. Um lote por escopo, persistido antes do envio, com operação e corpo imutáveis. Reabertura recupera o mesmo lote.
- A confirmação é transacional: somente alterações aceitas na versão enviada saem da fila. Edições posteriores são preservadas; conflito fica bloqueado para resolução explícita. Falha de conexão ou resposta inválida não elimina o lote.
- O transporte confere o subject do JWT a cada requisição para impedir troca acidental de conta. A assinatura e as permissões ainda são verificadas exclusivamente pela API.
- `feature_sources/neon_sync_outbox_test_v1.dart` e workflow isolado SQLite FFI para Linux/Windows: testes de reabertura, isolamento, rollback, edição concorrente, conflito e falha de rede. Resultado da nova execução ainda precisa ser conferido.
- Não guarda credenciais, mas os dados da fila são conteúdo SST: a integração deverá garantir banco local privado e proteção no dispositivo. A classe ainda não está ligada ao banco operacional, nem implementa pull/cursor transacional, resolução de conflitos ou UI. Não usar fila de testes com dados reais.
- Sem compilação de APK/EXE, sem alteração da main, sem mudança nos módulos EPI externos e sem publicação da API.
