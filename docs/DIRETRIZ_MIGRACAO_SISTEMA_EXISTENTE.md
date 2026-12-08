# Diretriz de migração — Auditar SST existente

Registro de escopo em 08/12/2026. Este documento orienta a migração, não autoriza implantação nem alterações em produção.

## Objetivo
Transferir o Auditar SST existente, incluindo Android, Windows e Painel do Cliente, Central Administrativa e Painel Gerencial, para infraestrutura própria, substituindo dependências do Google Apps Script. Manter layout, navegação, identidade visual e funcionalidades originais. Não criar outro site, projeto paralelo de produto ou painel substituto. O ambiente de homologação não é uma nova plataforma comercial.

## Dados e escopo
- Preservar os cinco usuários existentes (1 ADM, 3 técnicos, 1 cliente), permissões e vínculos; não importar senhas antigas.
- Conforme histórico de migração fornecido pelo responsável, iniciar a base operacional nova sem históricos antigos. Manter arquivos, planilhas, registros locais e infraestrutura antiga como backup; não apagar nem enviar automaticamente dados operacionais antigos. Qualquer exceção exige autorização explícita.
- Minha CIPA faz parte da arquitetura final, mas seu desenvolvimento permanece pausado; preservar a interface e funções existentes. Gestão EPI/EPI Campo são projetos separados e não devem ser alterados nesta etapa. Alertas automáticos de exames permanecem fora do escopo; preservar registros de saúde.
- Upload de relatórios externos restrito à equipe técnica autorizada (ADM/técnico conforme permissões), nunca ao cliente. Cliente informa adequações; validação técnica antes de encerrar ocorrência.

## Fontes e evidências
O histórico apresentado cita os códigos Apps Script, 15 conteúdos distintos e 559 declarações de funções antes do manifesto; são números relatados no histórico, não uma nova auditoria integral. Foi localizada na biblioteca uma cópia de ClientPortal.txt (1975 linhas no leitor, HTML original do Apps Script). Não está demonstrado que seja idêntica à publicação Vercel. Não substituir o painel atual com ela sem comparar. O ZIP original e os três arquivos integrais da implantação (index.html, cliente-original.js e api/legacy.mjs) continuam não recuperados. Ver docs/PAINEL_CLIENTE_ATUAL_20261208.md para inventário e hashes.

## Ordem de liberação
1. Recuperar e verificar fonte integral e inventário de dependências e funcionalidades.
2. Definir servidor de destino e domínio estável. A infraestrutura própria pode ser contratada ou administrada pela Auditar; ainda não há destino informado. Neon e Vercel atuais são referências de homologação/implantação, não confirmação de servidor próprio físico.
3. Preparar API, banco, autenticação individual, armazenamento privado, TLS, segredos e rotinas de backup com teste de restauração em homologação. Não promover automaticamente a configuração restrita a preview.
4. Integrar transporte à interface web original e aos apps existentes, preservar offline, impedir importação automática de históricos antigos e remover a chave compartilhada apenas no novo fluxo validado.
5. Testar login real de perfis autorizados, isolamento por empresa, relatórios, fotos, correções, sincronização Android/Windows e recuperação de falhas; verificar paridade funcional com os originais.
6. Gerar APK com identificador e assinatura compatíveis e versionCode superior; gerar instalador Windows. Testar atualização sem perda do banco local. Manter sistema antigo e possibilidade de retorno até aceite.
7. Liberar no endereço definitivo aprovado, desativar dependências antigas somente após validação e backup.

## Situação
Os testes isolados de interface e sincronização anteriores foram aprovados (incluindo agenda run 48081032956). Não equivalem a login real, build de aplicativo instalado, ou migração de produção. Nesta revisão nenhuma infraestrutura ou usuário foi alterado. Evitar ampliar funcionalidades antes de completar a migração do sistema existente.

## Complemento do segundo histórico fornecido em 08/12/2026

- APR, AR, PT, PET e investigação de acidentes: migrações 024/025 mencionadas no histórico. Conferida no catálogo Neon de homologação a função operational_draft_v1, que admite apr/ar/pt/pet/incident, separa por empresa e proprietário, verifica versão e SHA-256 e retorna status draft e authorizesWork=false. Não equivale à emissão, assinatura ou liberação de trabalho. Preservar formulários, rubricas locais e anexos originais; sincronização das imagens de assinatura e anexos, conexão às telas originais e teste em dispositivo físico ainda não confirmados. Não transmitir CAT automaticamente.
- A montagem integral Android/Windows mencionada no histórico foi uma validação de montagem de homologação. Não confundir com APK/instalador final ou sincronização real.
- Ponto de pausa da CIPA: manter o que já foi produzido; não avançar neste módulo enquanto se prioriza a transferência do Auditar SST. O histórico relata mandatos por estabelecimento, dimensionamento, reuniões, delegação de presença, atas versionadas, plano de trabalho, inspeções, recomendações, portal Minha CIPA, recibos, aceite autenticado, PDF, evidências, perfis/fotos e lembretes. Confirmada a existência de funções correspondentes no catálogo Neon (mandatos, reuniões, presença, validador, atas, publicação/exportação, recibo, assinatura, plano de trabalho, agenda de inspeções, recomendações, fotos, perfil, portal e lembretes). Isso não confirma interface implantada ou fluxo ponta a ponta. Ao retomar, manter validação de presença e ata por membro designado, com acompanhamento pelo TST; acesso a link Meet não prova presença. Preservar sigilo eleitoral. Não reativar nem modificar CIPA nesta etapa.
- Painel alvo explicitado no histórico: https://auditar-lt4guveq1-auditarsolucoes-3990.vercel.app/ (implantação de referência). Preservar painel e endereço fixo enquanto se prepara migração. Filtros conforme classificação original de relatório (Imediata, Alta, Média, Baixa); relatórios externos somente equipe técnica autorizada; acompanhar NCs, recorrência, prazo, evidências e validação. Não criar interface web substituta.
- O histórico termina com tentativa de recuperação do código integral e script Recuperar_Painel_Auditar.ps1; não contém o código integral dos arquivos faltantes. A fonte do histórico, por si só, não resolve a recuperação.
- Auditar Ponto RH também permanece fora desta migração.

A presente atualização é documental e de verificação de catálogo, sem alteração de código operacional, usuários, banco, CIPA, EPI ou implantação. Próxima etapa depende de recuperar fontes verificáveis e preparar servidor de destino com credenciais restritas.

## Reenvio do ZIP original do Apps Script — 08/12/2026

Recebido drive-download-20261207T195358Z-1-001.zip, 199783 bytes, SHA-256 d1c29623998cdd4d8cc007b881671810eb158dbdd0f7643af41317d609fc1b8b. Verificação CRC de todos os membros sem erros. 14 arquivos, 12 conteúdos distintos após ignorar diferenças de espaços nas extremidades; 519 declarações textuais de função nas 12 fontes. Contagem por expressão regular, não análise AST/executabilidade.

| Fonte de referência | Declarações de função | Uso |
|---|---:|---|
| gs central.txt | 93 | Central, API legada, sincronização, Drive e IA |
| ClientPortal.txt | 174 | Interface HTML original Apps Script |
| ClientPortalBackend.txt | 82 | Backend do cliente |
| multiuser.txt | 34 | Usuários e permissões |
| GrupoEmpresariais.txt | 66 | Grupos e unidades |
| clientPortalmanager.txt | 30 | Administração de painéis |
| ClientPortalTreatments.gs | 8 | Tratativas |
| WorksiteFollowupCloud.gs | 2 | Obras |
| OperationalAgendaV1.txt | 8 | Agenda |
| biblioteca tecnica.txt | 2 | Biblioteca |
| igmil, alertas.txt | 19 | E-mails e alertas |
| tratativas.txt | 1 | Supervisão técnica |

As cópias .txt de WorksiteFollowupCloud e ClientPortalTreatments são equivalentes às .gs após trim. O arquivo ClientPortal.txt tem 316909 bytes e SHA-1 17640e74a5e803f1d2ca2a50e70c3488b1eb6886; script inline extraído sem alterações tem 182393 bytes e SHA-1 5116e7b0d006256fea99ba4a6a05405b62d0acf0. Não coincidem com os hashes da referência Vercel (index.html 6b36c9e2b31f03dcb2d119d7a5ee4fd8525e1196 e cliente-original.js 4deba2d7356c37320bf30ff9f04c6939c497855f). O ZIP é fonte legada válida para paridade funcional, não recuperação comprovada dos arquivos exatos da publicação. Não substituir painel às cegas.

Dependências Apps Script detectadas: SpreadsheetApp, DriveApp, PropertiesService, ScriptApp, LockService, CacheService, HtmlService, ContentService, Utilities, Session, GmailApp, MailApp, UrlFetchApp e google.script.run no HTML. Migrar por equivalência, não executar os .gs diretamente como Node.js. EpiSync, Index gerencial, Votacao e appsscript.json não estão neste ZIP; histórico anterior relata recebimento separado, mas os bytes integrais dessas fontes não foram verificados nesta etapa (manifesto textual está no histórico). Não versionar fontes brutas sem revisão de segredos/dados pessoais. Não houve publicação, alteração de banco, CIPA ou EPI. 

## Recebimento das três fontes complementares — 08/12/2026

Foram conferidos os bytes integrais dos três arquivos anexados separadamente. Inventário acumulado desta entrega: 17 arquivos, 15 conteúdos distintos (consideradas as duas cópias equivalentes do ZIP), 559 declarações de funções nomeadas identificadas por expressão regular. Manifesto appsscript.json disponível como texto no histórico, não como arquivo original verificado.

| Arquivo | Bytes | Funções | SHA-256 |
|---|---:|---:|---|
| EpiSync.txt | 9034 | 17 | 8fe38ac0d4d3fdca02a6c40f8cec268c3e753b70940914caf9f9272d40923c81 |
| Votacao.txt | 18647 | 2 | 97ec9119da01b3b936d285a9af50ba2747b2527d3cc9cb468a8e45c6352ef3f5 |
| Index.txt | 75518 | 21 | eea11218611a134bf26df9b80ddb9b9e8ddd53e3692b670bdd222e9396d798cf |

Index.txt é o Painel Gerencial Web Adaptativo v3.29.91, com oito abas: Resumo geral, Treinamentos e saúde, Problemas e providências, Situações de risco, Melhorias, Agenda da semana, Extintores, Visitas e relatórios. Preservar identidade visual dinâmica por empresa, gráficos e impressão. Não usa google.script.run; depende de injeção server-side de payloadJson em DATA. A adaptação deve preservar HTML/CSS/JS de apresentação e produzir o contrato de dados por empresa após autenticação, com serialização segura contra injeção de script, sem publicar dados privados em arquivo estático. Campos DATA identificados: agenda, agendaSummary, company, companySectors, extinguisherSummary, extinguishers, improvementSummary, improvements, medicalAlerts, medicalExams, missingRequiredTrainings, monthlyTrend, openNonConformities, pendingActions, periodComparison, recentActivities, recentInspections, safetyObservationSummary, safetyObservations, sectors, sstScore, summary, trainingAlerts, trainingRecords, trainingSummary, updatedAt, workforceDetails, workforceSummary. Catálogo Neon de homologação confirma portal_overview, admin_overview e periodic_report_preview; não se demonstrou ainda que essas funções forneçam o contrato integral DATA. Não preencher lacunas com zeros fictícios; conferir origem, permissões e cálculos de cada campo. Preservar registros de saúde, sem ativar alertas automáticos de exames.

Votacao.txt é a interface original de votação: injeção electionJson em ELECTION e chamada google.script.run.registrarVoto com token da eleição, código, CPF e candidato. Preservar layout e sigilo; adaptação futura deve usar API autorizada, sem expor CPF/código em URL/log ou vincular eleitor à cédula. CIPA pausada; nenhuma mudança nesta interface.

EpiSync.txt contém sincronização dos sistemas EPI Campo/Gestão em JSON no Drive (LockService, PropertiesService e chave compartilhada), revisões, fusão de registros e baixas automáticas por entrega/EPI. Preservar como referência, sem alterar os projetos EPI separados.

Os três anexos completam o conjunto de fontes Apps Script identificado no histórico, mas não recuperam os três arquivos integrais exatos do deployment Vercel do Painel do Cliente. Não confundir Index.txt gerencial com src/public/index.html da implantação cliente. Nenhum código original foi substituído, nenhum arquivo bruto com possíveis dados pessoais/segredos foi publicado, nenhuma alteração operacional, implantação ou mudança de banco realizada nesta etapa.

## Continuação do Painel Gerencial original

CI 48084177556 SUCCESS (contrato mínimo e serialização inicial). Conferência do ZIP original: savePanelPayload_ guarda snapshot JSON produzido pelo aplicativo na planilha; findPanelPayload_ recupera por token antigo; doGet injeta clientPortalSharePayload_(record.payload) em Index. A publicação de destino deve reaproveitar o produtor de snapshot do app, com autenticação individual e confirmação de empresa, em vez de inventar indicadores a partir de consultas parciais. O HTML original não foi alterado. O hash do Index.txt permanece referência.

Contrato real do Neon confirmado por catálogo: portal_overview contém inspections, open, awaitingValidation, resolved, overdue, documents, mas não equivale à visão gerencial completa; não usar contagem de inspeções não arquivadas como contagem publicada. client_panel_catalog_v1 fornece contagens publicadas com permissão indicadores e listas limitadas conforme permissões; periodic_report_preview é exclusivo ADM global e calcula semana/mês anterior, não equivale ao período comparativo do Index. Não converter open em ncPending ou conformity sem regras originais do produtor. Extintores, treinamento, setor, melhorias, ocorrências, agenda e pontuação precisam de contrato validado e fonte autorizada.

Revisada filtragem de compartilhamento original: publicPanelPayload_ remove registros de saúde, clientPortalSharePayload_ também remove workforceDetails, credenciais, notificações e contato da empresa. Corrigido contrato mínimo QA para não exigir workforceDetails, rejeitar campos restritos e reproduzir projeção de compartilhamento em cópia sem alterar snapshot. O filtro não é autorização e não garante ausência de dados pessoais em texto livre; validação estrutural de cada lista e revisão de privacidade ainda pendentes. A interface antiga tem seções de saúde com valores padrão: não publicar dados incompletos nem apresentar zeros como fatos. Testes adicionados no commit 02faf4a45f910a92f051779920dee9a42c480421. Nenhuma publicação, escrita de banco ou alteração CIPA/EPI. Próximo bloqueio: localizar produtor Flutter de payload original, validar campos e escopo, configurar armazenamento privado e servidor de destino.
## Armazenamento gerencial — migração 050

Auditoria 48085319333 SUCCESS encontrou 25/25 literais esperados no produtor original buildSnapshot, sem validar valores ou cálculos. CI 48085775121 SUCCESS confirmou a rota inicial de validação. Migração 050 aplicada exclusivamente ao branch Neon sst-api-homologacao: tabela privada de rascunhos por empresa e proprietário, revisão base, SHA-256, limite 2 MiB por snapshot, reenvio idêntico sem nova revisão. Catálogo confirma RLS, EXECUTE do papel API, ausência de EXECUTE PUBLIC e ausência de privilégios diretos API na tabela; zero registros. GET/PUT /api/v1/companies/:id/management-snapshot/draft devolve somente metadados ou confirmação, exige perfil técnico/ADM e vínculo ativo, e fica desabilitado salvo SST_MANAGEMENT_DRAFT=true. Testes simulados de revisão/conflito e campos restritos registrados; não houve teste de gravação com identidade ativa nem envio de dados reais. Validação mínima não comprova anonimização ou paridade de todos os campos; não habilitar até revisão completa de listas, dados pessoais e origem do snapshot novo. Nenhuma leitura de conteúdo ao cliente, publicação, mudança de layout, integração no produtor Flutter ou troca de servidor nesta etapa. Não migrar históricos antigos automaticamente. CIPA/EPI preservados. Próximos passos: transporte autenticado a partir de buildSnapshot, mapeamento de IDs e bloqueio de históricos, revisão estrutural e privacidade, teste real protegido e configuração do servidor próprio.

## Transporte Flutter dos rascunhos gerenciais

Na sessão NeonDeviceAuth existente, adicionados prepareManagementSnapshot, managementDraftMetadata e saveManagementDraft (commit 5a173d97e666b28d6e1e4d0dca689a4423dc025d). A preparação recebe o snapshot externo já produzido pelo app, confere o vínculo e somente converte ID legado quando corresponde inequivocamente ao legacyId do perfil autorizado. Cópia separada, remoção das categorias restritas identificadas no filtro original, rejeição de chaves sensíveis aninhadas e limite de tamanho. Gravação manual por HTTPS com token em memória, revisão base, confirmação e declaração de privacidade e de uso exclusivo de dados operacionais novos. Essa declaração NÃO comprova a origem dos dados; nenhum acesso ao banco local, agendamento ou envio automático foi criado. Respostas de sessão anterior são rejeitadas; conflito exige reconsulta manual; hash recebido tem validação de formato, não comparação de serialização canônica no Dart. Testes adicionados no commit a8784bd781b7e75b3f177a450087787211d20775. Ainda falta conectar buildSnapshot original à ponte por meio de integração explícita e homologar a fonte nova e todas as listas; não ativar SST_MANAGEMENT_DRAFT antes disso. Nenhum envio real, alteração do serviço legado, implantação ou alteração de produção, CIPA ou EPI nesta etapa.

## Ligação com o produtor Flutter original
Auditoria 48087067431 SUCCESS confirmou assinatura efetiva: static Future<Map<String, Object?>> buildSnapshot(Company company, {bool? enabledOverride}) async. Hash SHA-256 da fonte base 638b68e2ee404b8e625d7ef6b00eec7fa7d87472da6dd810f209653f6fe31e7a e após patch original de agenda a6636434fbec7afe746b805891aec8006a2baf581cd171492a55907b90fda652. Criado tools/patch_management_native_bridge_v1.py: apenas em montagem QA, exige o hash efetivo exato, preserva corpo e todos os bytes do serviço original, adiciona import da sessão e função prepareOriginalManagementDraft. Verifica confirmação explícita da fonte operacional nova antes de ler, perfil, empresa e mapeamento legado, invoca buildSnapshot original e rejeita mudança do perfil antes de preparar snapshot. A confirmação não prova ausência de históricos; não chamar com base local antiga. Não há chamada automática, alteração de sincronizador legado, publicação, armazenamento executado nem mudança de entrada do app. A ponte prepara o snapshot para saveManagementDraft já existente; não grava por si só. Workflow test-management-native-bridge-v1.yml monta fonte real e verifica tipos, sem abrir banco ou executar aplicativo. Commit a5bce5440ab286d99e989e670fbb3b659dc8bade. Resultado de análise ainda não confirmado. Execuções anteriores 48086674685 (fila de mídia) e 48086674796 (SQLite) SUCCESS. Configuração do servidor definitivo, login real, origem dos dados novos e integração visual continuam bloqueios de liberação. Nenhuma mudança na produção, CIPA ou EPI.

## Prioridade operacional reafirmada — 08/12/2026

Por solicitação do responsável, pausar o Painel do Cliente na publicação V18 e concentrar o trabalho na transferência integral dos aplicativos Android e Windows originais. Não criar outro aplicativo, outra home, outra biblioteca ou IA substituta. A entrada SST_NEON_PILOT=true é apenas uma bancada de homologação: desvia da inicialização original para NeonLoginPilot e não comprova acesso às telas operacionais. Não distribuir como aplicativo migrado.

Prioridades: integrar autenticação individual ao fluxo original (HomeScreen e banco SQLite preservados), mapear os contratos reais de IA de foto/texto da Central Apps Script e portar a lógica/prompts/fallbacks originais, migrar a biblioteca técnica compartilhada mantendo acervo local e aprendizado, e substituir transporte de sincronização e mídias por equivalência. Preservar Ronda Expressa, vistorias, checklists, relatórios PDF, assinaturas e módulos de campo. CIPA e Gestão EPI separados permanecem pausados. Não apagar bancos locais, importar filas antigas automaticamente, alterar painel publicado ou distribuir instaladores sem paridade e homologação.

Nesta etapa: método knowledgeModels na sessão Neon existente e ponto de ligação opcional bindNeonRead no serviço original OfflineKnowledgeCloudService. A leitura é autenticada, preserva cache, não transmite a fila histórica. Ainda falta ligar ao login original com mapeamento inequívoco de identidade e validar em montagem integral. A IA original ainda usa Central Apps Script; não considerar migrada. Sem alteração Neon/painel ou dados de produção.

## Acesso integral em celular, computador e navegador — 08/12/2026

Requisito explícito: o mesmo Auditar SST operacional, não apenas o Painel do Cliente, deve ser utilizável em celular, PC e web. Manter identidade, menus, modelos, biblioteca técnica, IA, Ronda, vistorias, checklists, relatórios, assinaturas e dados autorizados em uma Central comum. Reaproveitar os componentes Flutter e a lógica original; não iniciar outro produto. O código original usa dart:io, Platform, SQLite/FFI, arquivos e plugins nativos. O navegador exige adaptadores de persistência, mídia/câmera, PDF/download, sessão e transporte HTTP compatíveis, sem chaves de serviço no cliente, e homologação de cada módulo. Não chamar o painel web existente de aplicativo web completo. A distribuição móvel não implica iOS nativo homologado; navegador móvel é parte do objetivo web.

IA: extraídos sem alteração os prompts e schemas de uma fonte original versionada, e portado o transporte Gemini para Node com configuração explícita e testes simulados. Esta é uma base antiga parcial (cinco modos iniciais); ainda falta comparar a fonte Apps Script atual e os modos efetivos do Flutter montado, manter os contratos completos, integrar autorização por empresa, limites de uso e privacidade, configurar o provedor existente e testar sem inventar paridade. Serviço novo não conectado ao runtime nem publicado. Painel do Cliente permanece pausado.
