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


## Etapa de recebimento SQLite — 07/12/2026

- Fila de saída: ambos os jobs Linux e Windows do run 47954467297 concluíram com SUCCESS, incluindo análise Dart e teste SQLite em arquivo.
- `feature_sources/neon_sync_inbox_v1.dart`: espelho remoto e cursor por conta/empresa/epoch, persistidos em uma única transação. Valida empresa, tabela, versão, ordem, payload e limites. Tombstones são preservados sem excluir registros operacionais.
- Páginas inválidas, cursor desatualizado, erro de banco ou lote de envio pendente impedem avanço. Mudança local pendente não é substituída pela versão remota; conflito mantém os dados locais e o snapshot remoto. Versão anterior a envio confirmado não regride o estado conhecido.
- `feature_sources/neon_sync_inbox_test_v1.dart`: testes de página, exclusão remota, conflito, isolamento, reabertura e falha SQLite provocada para verificar rollback.
- O workflow de SQLite foi ampliado para executar os testes de saída e entrada. Não confundir a implementação com aprovação da nova execução.
- A área de espelho NÃO é a base operacional do Auditar SST. Faltam mapeamento das tabelas e dependências, resolução explícita de conflitos, integração com gravação de vistorias, autenticação real, fotos privadas, controle de sessão e teste em aparelhos. No candidato, IDs de empresa devem ser UUIDs da nova Central; tradução de IDs legados não é automática. Não importar registros anteriores.
- Nenhum APK/EXE gerado, nenhuma alteração da main, Gestão EPI ou Apps Script em produção.


## Ponte transacional operacional — 07/12/2026

- Run 47954851568: Linux e Windows concluídos com SUCCESS (análise e testes de envio/recebimento em SQLite).
- O outbox aceita gravação na transação operacional; o inbox aceita adaptador de aplicação remota na mesma transação do cursor. O adaptador deve usar exclusivamente o Transaction recebido, validar schema e escopo, preservar campos locais, não executar rede e falhar em caso de incompatibilidade.
- `neon_operational_sync_v1.dart` coordena envio e recebimento limitado, uma execução por instância, encerra a sessão e não reutiliza silenciosamente cursor de uma prévia sem adaptação operacional. Registro e fila podem confirmar ou reverter juntos.
- Teste novo com tabela sintética de inspeções, transações reais e servidor simulado: falha local, rollback de página, retry, bloqueio de sessão encerrada e chamadas simultâneas. Resultado da nova CI ainda não confirmado.
- Ainda NÃO é uma integração das telas reais: faltam adaptadores por tabela da montagem Flutter completa, vinculação do login, resolução manual de conflitos, mídia, mapeamento de IDs e instalação física. A tabela usada no teste não é a tabela real de vistorias. A ativação deve ser explícita; sem migração automática de histórico. Manter interfaces, instalações, Apps Script e Gestão EPI externos intactos.


## Sessão técnica e mapeamento do banco-base

- Revisado `Auditar_SST_v1.5_dashboard_completo.zip` na branch atual (blob 1be381a7a24496482c31b4aec39bedd33df53e08), arquivo `Auditar_SST_v1_5_dashboard/lib/database.dart`. O código final ainda é remontado por patches em ambos os sistemas; não confundir a base com a montagem atual.
- A API v0.16.0 adiciona POST /api/v1/auth/device-login e GET /api/v1/device/session. Função device_session() instalada no Neon de homologação: exige identidade e perfil legado ativos, admin/técnico e vínculos ativos de technician/auditar_admin. O legado allCompanies não concede automaticamente acesso de escrita a empresas; os vínculos precisarão ser provisionados. Cinco usuários permanecem inativos, sem importar histórico.
- Arquivos central_neon/device-auth.mjs e central_neon/migrations/016-device-session.sql; versão completa da API no pacote v0.16.0. 113 testes Node locais aprovados, além de teste SQL com fixtures revertidas (escopo de empresas, conta cliente e desativada, ausência de vínculos). Sem login real ainda: faltam configuração JWT/Neon Auth, credenciais no servidor, ativação autorizada, recuperação de senha e homologação. Antes da produção, implementar limitação de tentativas de login.
- Cliente Dart neon_device_auth_v1: token somente em memória, perfil de empresa validado, transporte limitado à empresa selecionada, encerramento local da sessão e bloqueio de troca de conta. Não é cache de login offline e não revoga sessão no provedor; integração com telas e armazenamento seguro ainda pendentes.
- neon_core_sqlite_adapter_v1: oito tabelas reconhecidas no DDL original: companies, worksites, sectors, workers, inspections, answers, non_conformities e action_plans. Valida schema em tempo de execução, campos obrigatórios e escopo; filhos da vistoria não têm company_id próprio, exigem pai válido. Atualiza sem REPLACE e preserva caminhos locais de assinatura/ASO/logo. Exclusões automáticas, outros módulos, campos novos, mapeamento legado e ordenação/deferimento de dependências em páginas ainda exigem revisão. Se o pai faltar ou o schema divergir, aborta a transação. Não ativar em base com histórico; o teste usa DDL reduzido de homologação, não a montagem real.
- CI da autenticação e dos adaptadores foi configurada; novos resultados ainda precisam ser conferidos. Nenhum APK/EXE gerado, sem alterar main, aplicativos existentes, Gestão EPI ou Apps Script. 


## Interface piloto e vínculo operacional de sessão

- Runs 47956933945 e 47956934323: cinco jobs SUCCESS (contrato Node/Dart e interface Flutter Linux/Windows). Run 47956450164: adaptador SQLite Linux/Windows SUCCESS.
- `neon_pilot_binding_v1.dart`: vincula sessão individual, empresa, epoch, dispositivo e plataforma a banco privado fornecido pelo chamador. Recusa banco legado com dados, tabelas não revisadas ou vínculo de outra conta. Não abre banco do aplicativo instalado. Uma vinculação ativa por objeto Database no processo; o chamador ainda deve impedir abertura concorrente do mesmo arquivo por outros processos.
- Usa adaptador das oito tabelas, gravação transacional e revalidação de autorização antes da sincronização. Bloqueia reutilização de transporte após troca de sessão. Não implementa login offline, provisionamento do arquivo, criptografia local nem UI operacional. Não substitui a tela original.
- Novos testes de vínculo, bloqueio de histórico, fila preservada e revogação de acesso. CI ainda a conferir. Sem ativação, migração, publicação ou APK/EXE.


## Validação do vínculo e contrato de mídia privada

- Run 47957906902: Windows e Linux SUCCESS, incluindo ciclo de empresa/vistoria/resposta de checklist com servidor simulado. A falha anterior de teste era instância SQLite em memória compartilhada; corrigida no commit 16381da.
- `central_neon/private-media.mjs`: contrato isolado de upload/download para fotos, assinaturas e PDF, autorização individual por empresa e registro em cada operação, SHA-256, identificação de formato por cabeçalho, limite inicial de 3 MiB, identificador imutável e retry idempotente. Não retorna URL pública. A verificação de cabeçalho não é sanitização de conteúdo ou antivírus.
- O adaptador de armazenamento privado e a função de autorização SQL real ainda precisam ser implementados e ligados às rotas da API completa, com JWT verificado e limite de requisição antes de buffering. Testes usam storage em memória, sem dados reais. Para arquivos maiores, planejar upload segmentado/privado sem URL pública permanente. Não ativar nem migrar mídias antigas. Hostinger/Drive atuais intactos.


## Fila de mídia offline isolada

- Run 47958393138: contrato Node de mídia privada SUCCESS. Armazenamento simulado, não publicado.
- `neon_media_queue_v1.dart`: banco exclusivo por conta/empresa/epoch, persistência de bytes e SHA-256, identificador imutável, confirmação estrita, retry após reabertura, revalidação da sessão antes do envio, limite de 3 MiB/arquivo e 30 MiB pendentes por base. Após confirmação retém recibo e libera apenas a cópia da fila, sem tocar original. Não armazena token.
- O callback de transporte ainda exige implementação HTTP e rota autorizada no servidor. Não há envio automático, login offline após reinício, criptografia em repouso, integração de UI ou coordenação com sincronização do registro pai. O chamador deve garantir banco privado protegido, autorização e abertura única do arquivo. Testes usam PDF sintético e servidor simulado; CI a conferir. Sem migração ou alteração das instalações e Gestão EPI.


## Contrato HTTP de mídia

- Rota proposta PUT/GET /api/v1/companies/:uuid/media/:kind/:recordId/:assetId?epoch=...; JWT individual verificado via dependência, binário com Content-Type e x-content-sha256, limite durante leitura de stream, sem redirecionamento no cliente. `private-media-route.mjs` e `neon_media_http_v1.dart` conectam os contratos; não publicados.
- Ainda exige montagem da API integral, autorização SQL real, storage privado e configuração do servidor. A conexão Neon disponível retornou projeto denominado ponto auditar; nenhuma alteração realizada no banco. Não reutilizar banco do ponto sem confirmar ambiente/schema. Testes HTTP usam Request/Response e storage em memória; cliente Dart é analisado no workflow da fila, sem rede real.


## Armazenamento de mídia PostgreSQL em homologação

- Runs 47959092652 e 47959042161 SUCCESS (fila Windows/Linux e contrato HTTP). Projeto Neon `tst`, branch `sst-api-homologacao`, confirmado por schema `auditar_sst`, device_records e funções de sessão. Não alterar production nem projeto ponto auditar.
- Migração 017 aplicada somente na homologação: tabela de bytes privada com RLS, sem privilégios diretos ao papel API, funções com autorização individual e vistoria existente não excluída, SHA-256 e quota de 30 MiB por empresa. Piloto para fotos/assinaturas/PDFs de vistorias sincronizadas, não storage definitivo. A API completa ainda deve montar serviço por requisição e conectar transação JWT; nenhum dado antigo importado.

- Teste SQL real em subtransação revertida: inclusão, retry, leitura, hash inválido, empresa alheia, registro ausente e revogação; tabela final com zero registros. Papel API sem SELECT direto e com EXECUTE na função. Rota `createPostgresMediaRoute` preparada com serviço por requisição; testes Node adicionais configurados, ainda não publicados.


## Roteador nativo da Central

- Run 47959645715 SUCCESS: contrato HTTP com adaptador PostgreSQL em teste simulado. Vercel projeto auditar-sst possui implantação READY do painel legado, com health/legacy; pacote integral v0.16.0 não localizado no repositório/implantação consultados. Não substituir painel nem promover produção.
- `central_neon/native-router.mjs`: módulo Fetch API para login, sessão, capabilities, pull/push e mídia, com JWT, epoch, escopo de empresa, limites de corpo e hash bruto de operação. Exige injeção de provedor Auth, transação isolada por subject e limitador compartilhado de login; sem secrets. Retorna null para rotas antigas e publish-inspection, que devem permanecer no servidor completo. CI configurada; não é API completa nem deploy. Necessário recuperar/montar servidor completo e validar preview protegido com credenciais de homologação antes da ativação.


## Infraestrutura de sessão e limite de login

- Run 47960132047 SUCCESS: roteador nativo testado com dependências simuladas. Migração 018 exclusivamente na branch Neon sst-api-homologacao: contador por janela fixa de 10 min, limites piloto 10/conta, 30/IP e 300 global. HMAC de identificadores na aplicação, sem e-mails/IPs brutos na tabela; papel API sem SELECT direto. Teste SQL de 10 tentativas e bloqueio da 11ª em subtransação revertida, tabela vazia após teste. Limites fixos podem permitir rajadas na virada de janela e bloqueio temporário de contas; precisam de ajuste/monitoramento e rotina de expiração de buckets antes de produção.
- native-infrastructure.mjs: transação com subject local, timeout, commit/rollback e liberação de conexão; limitador exige segredo de servidor e provedor de IP confiável. Ainda falta configurar pool de papel restrito, provedor Auth real, IP de plataforma, secrets e integração no servidor Vercel. Nenhuma publicação ou mudança de produção.


## Adaptador Neon Auth e composição do runtime

- Run 47960376870 SUCCESS. Neon Auth da branch sst-api-homologacao confirmado: better_auth, banco neondb, base e JWKS disponíveis. `neon-auth-adapter.mjs` implementa o fluxo REST sign-in/email, token JWT ou troca da sessão via /token, verificação jose de assinatura/issuer/audience/alg/exp/iat/sub e comparação com usuário autenticado; sem persistir cookie ou senha. Referências: https://neon.com/docs/auth/authentication-flow e https://better-auth.com/docs/plugins/jwt. Testes simulam provedor e biblioteca jose; ainda validar login real, cookie, issuer/audience/alg e configuração de origem permitida com usuário de teste autorizado.
- `native-runtime.mjs` compõe autenticação, pool, rate limiter, roteador e mídia. Exige SST_NATIVE_ENABLED=true e SST_ENVIRONMENT=homologacao. Template sem segredos. Ainda não há entrypoint Vercel, dependências instaladas, pool real, configuração protegida ou implantação. Não usar banco de produção; não expor credenciais nem ativar contas importadas automaticamente.


## Pacote Vercel de homologação desativado

- Run 47960685094 SUCCESS (Neon Auth simulado). `central_neon` agora contém package.json, vercel.json, api/native.mjs, api/health.mjs e página mínima de homologação; Node 22, pg/jose com versões fixadas. O primeiro build é bloqueado por releaseEnabled=false independente de variáveis herdadas; ambiente production também bloqueado. Conexão futura exige host da branch sst-api-homologacao, papel auditar_sst_api, banco neondb e TLS validado. Sem credenciais no GitHub.
- O pacote é somente API nativa de homologação, não substitui painel original e não contém todas as rotas da v0.16.0. Preview isolado sem ativação, sem uso de banco real. Testes de montagem e rotas ainda precisam ser conferidos. Vercel: https://vercel.com/docs/functions/runtimes/node-js e https://vercel.com/docs/headers/request-headers.


## Papel de conexão de homologação

- Preview dpl_4meWGpoR8D4yHkLctqMcYLs7yLSZ READY, produção original permanece READY. CI 47961031210 SUCCESS. Inventário Vercel sem variáveis de preview; auditar_sst_api existente é NOLOGIN, não deve ser convertido em login. Migração 019 aplicada apenas em sst-api-homologacao: auditar_sst_native_login NOLOGIN NOINHERIT, sem privilégios administrativos, membro com SET TRUE e INHERIT FALSE do papel API. Conexão futura usa esse papel e SET LOCAL ROLE auditar_sst_api em cada transação, antes de auditar.subject. Sem credenciais ou acesso real ainda.
- Administrador precisa provisionar LOGIN com senha forte para o papel novo somente na branch de homologação e salvar URI diretamente como segredo SST_DATABASE_URL no preview protegido, além das variáveis native.env.example. Não enviar senhas pelo chat, não usar owner nem alterar papéis existentes. A prévia continua desativada no código até homologar configuração e login real. Nenhum acesso a produção.


## Provisionamento protegido — ação administrativa pendente

- Run 47964749092 SUCCESS. Tentativa de provisionar automaticamente a credencial nova bloqueada pela segurança da ferramenta. Conferência posterior: auditar_sst_native_login permanece NOLOGIN; nenhuma variável preview registrada. Não tentar contornar o bloqueio nem inserir segredo no repositório.
- Administrador: na branch sst-api-homologacao do projeto tst, configurar LOGIN e senha nova exclusivamente no papel auditar_sst_native_login; salvar URI TLS como SST_DATABASE_URL sensível no Preview do projeto Vercel auditar-sst. Configurar SST_LOGIN_LIMIT_SECRET aleatório (mínimo 32 bytes) e variáveis não secretas conforme native.env.example; manter SST_NATIVE_ENABLED=false até validação de issuer/audience/alg/origem e credenciais. Nunca usar production/owner ou enviar senha no chat.
- native-preflight.mjs: diagnóstico somente leitura para processo confiável, sem rota pública, retorna apenas checks de papel, sessão, permissões, isolamento e acesso direto negado. Testes simulados configurados; conexão real continua pendente.


## Rotas de leitura dos painéis

- Run 47965161000 SUCCESS. Migração 020 apenas no Neon sst-api-homologacao: panel_session_v1 exige identidade e acesso legado ativos; teste SQL real com cliente, revogação, admin global e identidade inativa, fixtures revertidas. Reutiliza funções existentes portal_overview, admin_overview, business_catalog e technician_supervision, sem alterar RLS. Painel por empresa mantém permissão indicadores e escopo SQL; administração global exige all_companies. Catálogo parcial preservado; supervisão não representa presença online.
- GET /api/v1/panels/companies/:uuid/overview, /api/v1/panels/admin/overview, /api/v1/panels/admin/business, /api/v1/panels/admin/supervision. JWT, sessão, filtros, sem cache, sem dados fictícios em respostas. Runtime composto, testes simulados configurados. Ainda não publicado nem conectado às interfaces originais; credencial segue pendente. Não alterados Gestão EPI, CIPA, produção, painel legado.


## Tratativas e validação de correções

- Run 47971328819 SUCCESS (painéis). Roteador treatment-router.mjs usa funções existentes treatment_topics, treatment_list, treatment_post, submit_correction e review_correction. Sessão ativa, autorização por empresa no SQL, cliente não revisa correções, idempotência por requestId/operationId, hash por escopo e conteúdo, limites de entrada. Integração no runtime; CI configurada. Sem alteração do banco, sem envio de e-mail, sem publicação, sem interface ou teste real de rede. Mensagem informar_correcao não muda automaticamente status: submissão formal separada e validação pelo técnico. Não migrar histórico nem substituir painel original.


## Agenda operacional e acompanhamento de obras

- Run 47971597597 SUCCESS (tratativas). operations-router.mjs integra GET/POST /api/v1/operations/agenda e GET/POST /api/v1/companies/:uuid/worksite-followup com funções existentes agenda_operate e worksite_followup_operate. Exige sessão ativa admin/técnico; criação/cancelamento de tarefa admin, escopo e transições no SQL. Valida prazos, UUIDs, corpo, percentual, fase, estado e revisão; conflito de obra 409 retorna versão e registro central sem sobrescrever dados locais. Obra atual é um acompanhamento por empresa (não múltiplas obras por CNPJ); agenda lista até 300 e status não tem idempotência própria, exigir releitura antes de retry. Sem alteração do banco, sem UI, sem notificações ou publicação. Testes simulados configurados, conexão real pendente.


## Biblioteca técnica e relatórios gerenciais

- Run 47971828519 SUCCESS (agenda/obra). Rotas GET/POST /api/v1/knowledge/models: leitura admin/técnico, publicação explícita somente admin global na nova API (função SQL existente ainda permite técnico), até 20 modelos por lote, paginação 80, versões/conflitos preservados, campos delimitados e filtros básicos para dados pessoais; não substituem revisão humana nem garantem anonimização. Offset mutável não é snapshot e pode repetir/omitir itens durante alterações simultâneas; cliente deve deduplicar por ID e reconciliar. Biblioteca offline original não alterada.
- GET /api/v1/companies/:uuid/reports/weekly|monthly|settings e GET /api/v1/panels/admin/notification-status, admin global. Usa funções SQL existentes e preserva flags currentOpenIsSnapshot, pdfGenerated e deliveryConfigured. Prévia de período encerrado, sem PDF, sem envio, sem alterações nas preferências, exames ou EPI. Testes simulados configurados; runtime integrado, sem deploy, credencial pendente.


## Exportação gerencial em PDF

- Run 47972136434 SUCCESS. GET /api/v1/companies/:uuid/reports/weekly/pdf e monthly/pdf: geração em memória, somente admin global com JWT ativo, dados do periodic_report_preview, empresa e tipo conferidos, download privado sem cache, sem gravar ou enviar o PDF automaticamente. Página A4 em português, distingue resultados do período encerrado de pendências na emissão, valida números e datas; fontes padrão WinAnsi (caracteres não suportados substituídos; nome de empresa muito longo abreviado). Testes de estrutura PDF e autorização configurados; renderização visual, publicação e integração com painel ainda pendentes. Não modifica o relatório de vistoria original nem ativa notificações.


## Preferências de notificações e periodicidade

- Run 47972429941 SUCCESS (PDF). notifications-router.mjs: GET/POST /api/v1/companies/:uuid/notifications/preferences e POST /api/v1/companies/:uuid/reports/settings. Reutiliza treatment_email_preferences e periodic_settings; usuário altera exclusivamente suas preferências, empresa autorizada no SQL, validação de e-mail no banco, opções por perfil, administração global para configuração de periodicidade. Sem editar destinatários arbitrários, sem alertas médicos, sem envio real ou cron. deliveryConfigured=false; dia mensal 29-31 ainda requer regra de execução para meses curtos. Preferências podem alimentar a fila existente após ativação real, não prometem entrega. Testes simulados adicionados; credenciais e publicação pendentes, nenhuma mudança SQL ou produção.


## Acompanhamento de múltiplas obras

- Run 47972624111 SUCCESS. Migração 021 aplicada somente em sst-api-homologacao: tabela worksite_followup_multi_v1 com chave empresa/obra, RLS, sem acesso direto da API; função worksite_multi_v1 valida staff_access e obra sincronizada ativa. Listagem por cursor estável de ID; acompanhamento independente com versão otimista; sem mover o registro legado por empresa. Teste SQL real com duas obras, paginação, conflito, empresa diferente e revogação de acesso, fixtures revertidas. Rotas GET /api/v1/companies/:uuid/worksites e GET/POST /api/v1/companies/:uuid/worksites/:id/followup; testes simulados adicionados. Obras precisam existir em device_records; identificadores até 120 caracteres ASCII. Não migra histórico, não publica nem integra UI. Credenciais continuam pendentes.


## Política piloto de acesso offline

- Run 47972912685 SUCCESS (múltiplas obras). neon_offline_policy_v1.dart: habilitação explícita após refresh online e desbloqueio local; autorização limitada a conta/empresa/dispositivo/origem/epoch, janela piloto de 24 horas, sem senha/JWT persistidos. Modo offline invalida sessão online e não gera transporte; revogação limpa autorização, não dados. Rechecagem em memória de validade/retrocesso do relógio. Testes com store e autenticação simulados, workflow Linux/Windows. Ainda exige armazenamento protegido pelo SO, autenticação local real, segregação e criptografia do banco, integração em todas as operações e ciclo de vida, revogação na recusa online, proteção contra rollback do armazenamento/relógio entre reinícios. Não confundir com login offline completo; nunca fazer fallback em credenciais recusadas. Não altera apps originais nem produção.


## Adaptadores nativos de acesso offline

- neon_offline_native_v1.dart: armazenamento via flutter_secure_storage 9.2.4, chave exclusiva, confirmação de gravação e exclusão, sem fallback em texto aberto, sem deleteAll. local_auth 2.3.0: Android/Windows, autenticação nativa (Windows Hello ou bloqueio do dispositivo), sem fallback manual; falhas negam acesso. Usa versões piloto compatíveis com Flutter 3.29.3, sujeitas a análise de dependências e revisão de segurança antes da produção. Teste simulado no Windows, negação em sistemas não suportados, CI com dependências. Não representa teste real de Keystore/Windows Hello.
- Integração Android exige FlutterFragmentActivity, USE_BIOMETRIC, tema AppCompat, minSdk compatível e exclusão da área segura de backup/restauração. Windows exige sessão de usuário com Hello configurado. Validar aparelhos físicos, bloqueio/revogação, troca de usuário, reinício, backup/rollback, criptografia de dados locais e identidade do aparelho estável; não ativar em produção antes disso. Não altera runners/aplicativos existentes. Documentação: https://pub.dev/packages/local_auth/versions/2.3.0 e https://pub.dev/packages/flutter_secure_storage/versions/9.2.4.


## Entrada de homologação no aplicativo montado

- Run 47973242225 SUCCESS em Linux/Windows. Run 47973480137 Linux SUCCESS, Windows ainda em execução na consulta. Revisado main original e workflow de montagem Android; o app inicia SQLite/Apps Script/SyncCoordinator antes da home. `tools/patch_neon_pilot_entry_v1.py` aplica gate opt-in no main do app Flutter montado, copia quatro fontes isoladas, verifica alterações e reaplicação. Com SST_NEON_PILOT ausente/falso mantém fluxo original; quando true, antes de inicializar SQLite/Apps Script abre app piloto com login individual e empresas autorizadas; configuração inválida não conecta. Origem e epoch via dart-define, sem chave ou senha embutida. Não liga login novo à HomeScreen legado, não acessa banco nem inicia sync. Testes widget e patch sobre override original adicionados à CI. Ainda falta aplicar patch à montagem integral atual, compilar Android/Windows, revisar isolamento de armazenamento e integrar telas operacionais. Não é release, não gera APK, não altera main original, não publica Vercel.


## Validação da montagem integral Android/Windows

- Novo workflow test-neon-assembled-v1.yml deriva da rotina test-checklist-name-search-v1.yml desta branch (Android base consolidada 3.29.203 e Windows 3.30.129, com patches de busca posteriores). Reaproveita as regressões existentes e aplica o gate Neon somente depois de montar e testar a base. Verifica reaplicação, presença das telas originais e ordem da inicialização, executa flutter analyze e teste widget da entrada integrada. Sem credenciais, sem upload de artefatos, sem publicação e sem compilação de instaladores. Workflow longo, resultados dependem da montagem integral passar. Não comprova paridade física ou sincronização real. Não substitui o login antigo, não importa dados e não libera produção.


## Gravação atômica de formulários de vistoria

- Run 47974027519: catálogo SUCCESS, montagens Android/Windows em execução na consulta. Ponte NeonOperationalSync.recordEdits e NeonPilotBinding.recordEdits permite submissão explícita de até 250 registros revisados na mesma transação SQLite, rejeita duplicidade e reverte o formulário e fila inteira em falha de filho. Outbox prioriza pais (empresa, obra, setor, vistoria, resposta, NC, plano), preserva lote já congelado. Ordenação melhora envio, não garante dependências remotas após conflitos; bloqueio/solução de conflitos e mapeamento de outros módulos permanecem pendentes. Teste de vistoria completa com quatro registros e rollback em banco piloto; CI Linux/Windows. Não modifica telas originais nem migra histórico, não ativa produção; integração real depende da montagem e credenciais.


## Publicação explícita de vistoria no portal

- Run 47974248601 Linux SUCCESS; Windows ainda em execução; montagem integral 47974027519 em execução na consulta. POST /api/v1/companies/:uuid/sync/publish-inspection?epoch=... recebe operation_id, recordId, serverVersion, inspection {title,site,inspectedAt}, findings [{recordId,serverVersion,title,description,recommendation,priority,dueAt}]. Reutiliza função SQL publish_synced_inspection (EXECUTE confirmado) com JWT, perfil técnico/empresa, epoch, versão positiva, limite, validação de tipos, idempotência e conflito 409. Publicação explícita: sincronizar não publica automaticamente. A função SQL verifica origem/versão e vínculo de cada NC, mas não obriga inclusão de todas as NC nem compara conteúdo editorial com payload original; revisão humana e seleção integral no cliente pendentes. Reedição de publicação não suportada; PDF/evidências ainda não vinculados ao portal. Testes simulados adicionados, sem deploy, sem alteração do banco, sem importação de histórico.


## Evidências publicadas no painel

- Runs 47974470524 e 47974248601 SUCCESS. Migração 022 apenas em homologação: tabela de vínculos explícitos entre inspeção publicada e mídia privada da mesma inspeção, sem acesso direto; função portal_media_v1 lista, compartilha, revoga e baixa, exige sessão ativa, empresa e permissão relatorios para cliente. Fotos e PDFs somente, assinatura bruta excluída; revisão humana do conteúdo antes de compartilhar (PDF pode conter assinatura/dados pessoais). Teste SQL de compartilhamento, cliente, revogação e assinatura, fixtures revertidas. GET lista/baixa, PUT compartilha, DELETE revoga em /api/v1/companies/:uuid/published-inspections/:uuid/media[/photo|pdf/:assetUuid]. Download privado, verifica hash/MIME/tamanho e assinatura de arquivo; não substitui sanitização de PDF/imagens. Revogação bloqueia downloads futuros, não apaga cópias já baixadas. Limite piloto 3 MiB por arquivo e 100 vínculos por inspeção, sem alterar documentos legados. CI simulada configurada; UI, publicação e conexão real pendentes.


## Cliente Flutter de publicação explícita

- Run 47974823693 SUCCESS (mídia portal). Montagem integral 47974027519 segue em execução. NeonPublication: prepara somente inspeção do banco piloto, exige todas as NCs locais selecionadas e versões confirmadas, bloqueia fila pendente de inspeção/NC/resposta/plano e lote incerto; persiste corpo e operation_id, repete exatamente em falha e registra recibo. Transporte usa sessão/epoch existentes, sem senha, sem publicação automática. Testes simulados de seleção incompleta, versões, falha e retomada. Ainda não chamado pela Ronda Expressa original; não inclui anexos, não resolve conflitos, não reabre publicação nem comprova completude remota. A preparação e o envio não bloqueiam edições concorrentes posteriores; o SQL verifica versões de inspeção/NC, revisão humana e bloqueio do formulário ainda necessários. A tabela piloto nova precisa ser incluída na política de binding antes de integrar. Sem produção ou migração de histórico.


## Publicação vinculada à sessão operacional

- NeonPilotBinding inicializa tabela de publicação no banco piloto, autoriza prepare/send somente na sessão atual com refresh online, serializa publicação e sincronização, espera publicação em close e mantém recibo na reabertura. GuardLocalEdit verifica, na mesma transação de gravação/queue, vistoria e filhos (inclusive vínculo anterior), impede alteração local de inspeção preparada/publicada até revisão explícita futura. Teste de publicação, rollback de edição bloqueada e reabertura. Não congela outros dispositivos nem bloqueia atualização recebida; a API verifica versões de vistoria e NC. Não há cancelamento automático de publicação incerta nem reedição; não usar fluxo em produção ainda. Sem acesso a banco legado, sem tela original modificada. Montagem integral 47974027519 em execução; testes 47975165037 e demais ainda em execução na consulta.


## Integridade da publicação no servidor

- Migração 023 somente sst-api-homologacao: publish_synced_inspection revalida permissão técnica depois de obter lock da empresa e exige que todas as NCs sincronizadas, ativas e vinculadas à vistoria estejam presentes na seleção; mesma trava usada no device_sync_push. Ausência ou versão divergente resulta em SQLSTATE 23514/HTTP 409, sem publicação parcial. Teste SQL com dois dispositivos, NC omitida, versão antiga, rollback, reenvio idempotente, duplicidade e acesso revogado; fixtures revertidas. Não bloqueia edições após publicação em outros dispositivos, nem valida versões de respostas/planos ou rascunhos ainda não sincronizados. Revisão e política de atualização do snapshot publicado ainda pendentes. Sem produção, sem mudança de telas. Runs 47975165037, 47975165049, 47975165066 SUCCESS; jobs 47975165056 concluídos com sucesso; montagem integral em execução.


## Rascunhos operacionais APR/AR/PT/PET

- Runs 47975625422 e 47975354284 SUCCESS. Migração 024 aplicada somente em homologação: tabela operational_drafts_v1 separada, por empresa, autor, tipo e ID; RLS e nenhuma leitura direta pela API. GET/PUT /api/v1/companies/:uuid/operational-drafts/:kind/:id; sessão técnica e associação à empresa, versão otimista, repetição idêntica sem nova versão, fingerprint SHA-256 dos bytes UTF-8 exatos, limite 200 KB/200 documentos por autor/empresa. Mantém esquema JSON original do formulário e status invariável draft/authorizesWork:false. Teste SQL de todos os quatro tipos, conflito, reenvio, isolamento por autor, revogação e rollback; dados de teste revertidos. Ainda não sincroniza armazenamento/settings original nem rubricas, não valida toda semântica dos campos/leituras, não emite PT/PET nem autoriza entrada. PET userId deve ser o subject Neon; migração explícita de identidade necessária. Sem histórico importado, sem produção. CI API configurada, integração Flutter pendente.


## Cliente dos modelos originais APR/AR/PT/PET

- Montagem integral 47974027519 SUCCESS em Android e Windows, catálogo SUCCESS. API de rascunhos 47975950218 SUCCESS. NeonOperationalDrafts usa diretamente SstRiskDocDraft e SstPetDraft originais, sessão Neon por empresa, refresh, GET/PUT com baseVersion, verifica escopo e fingerprint, devolve conflito sem sobrescrever local, restauração explícita. Transporte injetado necessário: precisa aceitar HTTP409 com corpo e usar HTTPS sem redirects; não está montado no runner original nem ligado aos formulários/settings. Não envia assinaturas, não migra IDs legados, não aprova PT/PET. PET decoder original normaliza campos vazios ao restaurar, portanto a rubrica deve ser comparada ao fingerprint exato armazenado, não assumir validade após restauração. CI Linux/Windows de modelos originais configurada; nenhuma alteração em produção.


## Transporte HTTPS dos rascunhos e conferência de rubricas

- Run 48023727988 Linux falhou em teste de fixture: índices pathSegments incorretos (operational-drafts foi lido como tipo). Corrigidos para 5/6. Cliente ganha transporte HTTPS padrão, token de sessão, sem redirects, limites de corpo/resposta e timeout, recebe 409 com corpo. NeonDraftMarks compara conteúdo UTF-8 exato, fingerprint, versão confirmada e consulta atual à Central, depois lê apenas rubricas locais por usuário/empresa/tipo/ID, confirma sessão ao retornar. Mudança de conteúdo/revisão exclui rubrica da seleção, sem apagar dados anteriores. Teste usando modelo original de rubrica e PNG fictício, CI configurada. Não sincroniza imagens ou nomes de signatários, não é certificação/identificação nem autorização de trabalho. Ainda não conectado ao painel original de rubricas; proteção remota não substitui conferência humana, e a consulta não impede atualização posterior em outro dispositivo. Sem produção, sem histórico importado.


## Investigação de acidentes — rascunho textual privado

- Migração 025 em homologação: tipo incident, versão e escopo autor/empresa existentes. Validador dedicado limita campos e nove respostas, rejeita caminhos de fotos e assinaturas, não envia CAT nem publica para cliente. Modelo original não tem ID: integração Flutter precisa de ID explícito. Texto livre pode conter dados pessoais; revisão e minimização antes de uso real. Sem histórico ou produção. API ampliada; testes de banco e CI ainda necessários. Primeiras duas tentativas SQL revertidas.


## Cliente Flutter de investigação

- Migração 025 validada em Neon homologação com gravação, bloqueio de caminhos de assinatura/foto e rollback dos dados QA; zero registros incident após teste. API 48024667491 SUCCESS e documentos/rubricas 48024102003 SUCCESS. NeonOperationalDrafts integra SstFieldDraft original: ID estável explícito por evento, seleção textual com confirmação de revisão de privacidade, exclui caminhos e nome dedicado do técnico, não altera rascunho original. Prévia de recuperação valida fingerprint, ID, tipo, empresa e campos sem normalização silenciosa; não reanexa assinatura/fotos a conteúdo alterado. Conflito devolvido sem substituição automática. Testes adicionados CI Linux/Windows e rota incident. Ainda não conectado ao formulário/settings original: persistir vínculo de ID e revisão por conta/empresa, decisão de restauração e anexos privados necessários. Revisão de privacidade não garante anonimização, sem CAT/nexo/publicação automática. Sem produção.


## CIPA: consulta técnica inicial

- Migração 026 apenas homologação: cipa_staff_overview_v1, GET /api/v1/companies/:uuid/cipa/overview, consulta metadados das eleições (sem votos, credenciais ou resultados) e agrupamento dos vínculos de mandato existentes (não representa cadastro completo), até 100 de cada. Autorização técnica ativa por empresa; não usa módulo EPI, não muda votação nem Minha CIPA. QA SQL de eleição, escopo e revogação, fixtures revertidas. CI API configurada. Cadastro/edição de mandatos, reuniões, atas e plano de trabalho ainda pendentes. Run 48026024058 SUCCESS; run 48026023866 falhou na análise Dart pela duplicação de trecho causada por substituição JS com sequência dólar/apóstrofo. Removido trecho duplicado e restaurada regex; novo CI pendente. Sem produção ou importação histórica.


## CIPA: cadastro e vigência de mandatos

- Migração 027 somente homologação: cipa_mandates_v1, GET /api/v1/companies/:uuid/cipa/mandates e PUT /mandates/:uuid. Registro por empresa e chave explícita de estabelecimento, título, início/fim, estado planned/active/ended, eleição opcional da mesma empresa, notas e revisão. Uma gestão ativa por chave; encerramento explícito, sem encerramento automático nem alteração de vínculos existentes. Repetição idêntica não incrementa revisão; conflito de versão e auditoria. RLS e nenhuma leitura direta. QA SQL de gravação, reenvio, duplicidade, conflito, encerramento e escopo, fixtures revertidas. CI de API configurada. Não define dimensionamento legal nem valida vigência legal, não altera votação, não cria vínculo Minha CIPA nem importa históricos. Chave estabelecimento depende de seleção validada na UI futura; ainda não ligada ao cadastro original. Runs 48039762291 e 48039762299 SUCCESS. Produção preservada; credenciais preview ausentes.


## CIPA: dimensionamento orientativo NR-5

- Mandatos: run 48040403091 SUCCESS. Módulo cipa-dimensioning.mjs transcreve 52 células do Quadro I (fonte MTE nr-05-atualizada-2023.pdf, p.11, conferida em 08/12/2026). Calcula titulares e suplentes por representação, total das duas, cenários SESMT/representante/MEI no regime geral. Para fração de grupo acima de 10 mil, mostra base de grupos completos e exige revisão, não declara resultado definitivo. Regimes rural/CIPATR, construção, prestadoras, sazonal e outros requerem análise específica; não reutilizar resultado geral como obrigação. Grau de risco e efetivo informados pelo técnico; não faz lookup CNAE nem decide enquadramento. POST /api/v1/companies/:uuid/cipa/dimensioning exige acesso técnico, sem persistência ou alteração de mandato/eleição. Testes 104 limites de faixa, casos especiais e acesso, CI configurada. Interface original e persistência de parecer pendentes. Sem alteração em produção, sem histórico importado.


## CIPA: calendário de reuniões por mandato

- Run 48040773723 SUCCESS (dimensionamento). Migração 028 somente homologação: cipa_meetings_v1 com FK empresa/mandato, RLS sem acesso direto, calendário ordinário/extraordinário, presencial/online/híbrido, horário com fuso, local, pauta, link Google Meet informado manualmente, estado agendada/realizada/cancelada, revisão e auditoria. Uma reunião nova começa agendada; não declara realizada antes do término, nem em mandato inativo. Bloqueia sobreposição de agenda do mesmo mandato, horários fora da vigência, link inválido e edição de reunião encerrada/cancelada; retry idêntico não cria revisão. GET /api/v1/companies/:uuid/cipa/mandates/:uuid/meetings e PUT /meetings/:uuid. QA SQL de cadastro, reenvio, conflito, sobreposição, URL, escopo e cancelamento, rollback. API CI configurada. Não cria chamadas no Meet, não envia convites nem registra presença automática; atas, participantes, lembretes, UI original, ajuste de vigência de mandato com reuniões existentes e credenciais Vercel pendentes. Sem produção ou história importada; Minha CIPA por último.


## CIPA: controle individual de presença

- Run 48041211726 SUCCESS. Migração 029 em homologação: cipa_attendance_v1, vínculo de membro existente da mesma empresa/mandato, fotografia lógica do nome/função registrados, presença presencial/remota, ausência ou ausência justificada, justificativa textual sem dados clínicos desnecessários, registro somente após reunião realizada, revisão e trilha de auditoria, RLS sem acesso direto. GET /api/v1/companies/:uuid/cipa/meetings/:uuid/attendance e PUT /attendance/:memberUuid. Lista membros ativos na vigência e registros efetivos; não deduz presença ou ausência por link ou por falta de registro. QA SQL de gravação, retry, conflito, escopo, reunião não realizada, justificativa e correção com rollback. CI API configurada. Vínculos de membros originais precisam ser explicitamente mapeados à nova gestão; ainda não cria acessos Minha CIPA. Lista é base para futuras atas; geração, congelamento da lista após ata, integração de evidência Meet, convidados, interface e credenciais Vercel pendentes. Sem produção/históricos.


## CIPA: validação da presença por membro designado

- Migração 030 homologação: técnico/ADM designa membro ativo do mesmo mandato por reunião (GET/PUT /cipa/meetings/:uuid/attendance-validator), com revisão e troca auditada. Somente membro designado grava presença/ausência; técnico consulta. Membro confirma reunião realizada explicitamente após horário de término via POST /attendance-validator/confirm-held. Escopo pelo subject e vínculo vigente na reunião e no dia atual; sem autodesignação. Troca/revogação retira acesso. Primeira QA falhou por FK de audit_events exigir membership administrativa; corrigido com trilha privada cipa_attendance_audit_v1, sem ampliar permissões do membro. QA SQL com técnico, dois membros, bloqueios, confirmação, validação, troca e cinco eventos de auditoria, rollback. CI API pendente. Não registra presença automática nem concede acesso geral ao Minha CIPA. Interface, distribuição aos membros, cadastro/vínculos explícitos, atas e fechamento da lista pendentes. Sem produção/históricos.


## CIPA: atas elaboradas e validadas pelo membro designado

- Run 48042167378 SUCCESS. Migração 031 em homologação: cipa_minutes_v1 com histórico append-only de versões, autor, horário, rascunho e validação explícita. Membro designado escreve e valida; TST consulta. GET/PUT /api/v1/companies/:uuid/cipa/meetings/:uuid/minutes e POST /minutes/validate. Validação exige reunião realizada, presença registrada do próprio responsável, todos os membros ativos na data da reunião classificados na lista, versão correta e SHA-256 da prévia atual da presença/reunião. Guarda snapshot final e impede alterações de presença ou ata após validação. QA SQL com dois membros e TST sem participar: rascunho, lista incompleta, fingerprint antigo, validação, bloqueio de edição e consulta, rollback. CI API configurada. Limite 100 revisões/ata. Sem assinatura certificada nem comprovação independente de presença; texto digitado, não gera fatos ou assinatura de outros membros. Retificação formal versionada, PDF, assinatura dos participantes, interface e distribuição Minha CIPA pendentes. Sem produção/históricos.


## CIPA: plano de trabalho vinculado à ata validada

- Run 48042918637 SUCCESS. Migração 032 em homologação: cipa_work_actions_v1 e histórico privado de snapshots por revisão. Ação com ata validada e reunião do mesmo mandato/empresa, título, descrição, responsável declarado, prazo, prioridade, andamento e evidência textual. TST ou membro designado da reunião cria; somente membro designado registra andamento e solicita revisão; somente TST/ADM valida tecnicamente, devolve com motivo ou cancela. Estados finais protegidos, revisão otimista, atraso calculado em Fortaleza, RLS sem leitura direta. GET /api/v1/companies/:uuid/cipa/mandates/:uuid/work-actions e PUT /work-actions/:uuid/create|progress|review. QA SQL com dados fictícios: bloqueio de ata não validada, criação, pedido, impedimento de autovalidação, devolução, novo pedido, aprovação e histórico, rollback. Não sincroniza fotos, não cria NC automaticamente, não permite criar ação independente de ata, não oferece edição de título/prazo após criação nem transferência de gestão; limitações piloto. UI original, inspeções, recomendações, anexos, Minha CIPA e credenciais Vercel pendentes. Sem produção/histórico.


## CIPA: vistorias programadas e relatos vinculados

- Run 48043429032 SUCCESS. Migração 033 somente homologação: agenda individual por empresa, mandato e membro, 11 roteiros originais, data até 185 dias dentro da vigência, orientação, criação/cancelamento técnico, envio pelo membro atribuído. Envio atômico cria observação no fluxo existente cipa_member_observations, vincula ID e mantém status submitted separado de validação técnica; repetição idêntica preserva ID. Histórico privado, RLS, escopo atual cipa_member_scope (um vínculo vigente), atraso em Fortaleza. GET /api/v1/companies/:uuid/cipa/mandates/:uuid/inspection-schedules, PUT /inspection-schedules/:uuid/create|cancel|submit. QA SQL com dois membros, isolamento, envio e repetição, retorno do status de análise técnica, cancelamento e histórico; rollback. CI API configurada. Não autoriza acesso a zonas de risco, não declara conformidade nem conclusão automática, não importa histórias. Fotos, envio offline, interface original, distribuição Minha CIPA, revisão completa de recomendações e credenciais Vercel pendentes. Produção preservada.


## CIPA: recomendações e antes/depois textual

- Run 48043793892 SUCCESS. Migração 034 somente homologação: histórico de devolutivas de vistorias programadas, ciência explícita por membro, relato antes/depois textual vinculado a review_id exato, reenvio idempotente, nova orientação exige nova evidência. Validação técnica de observação vinculada a agenda exige expectedEvidenceId atual também na função legada, impedindo bypass pelo endpoint antigo. GET /api/v1/companies/:uuid/cipa/observations/:uuid/recommendation e POST /ack|submit|review. RLS sem leitura direta. QA SQL bloqueou validação sem relato, envio sem ciência, acesso de outro membro e evidência antiga; testou nova orientação, reenvio, validação e histórico, rollback. Não altera fluxo de observações avulsas. Limites: histórico inicia nesta migração, evidência textual não comprova adequação; fotos, UI, validação presencial quando necessária e compatibilidade do cliente legado com expectedEvidenceId pendentes. Não declara eficácia automática. CI API configurada. Sem histórico importado/produção. Minha CIPA por último.


## Minha CIPA: painel individual integrado

- Run 48044198300 SUCCESS. Migração 035 homologação: cipa_member_portal_v2 usa vínculo individual único ativo e mandato novo explicitamente correspondente, em vigência. Reuniões do período do membro, link Meet somente enquanto agendada, validação sinalizada apenas ao designado; ações e metadados de atas apenas da reunião designada, vistorias/observações/devolutivas apenas próprias. Nenhum acesso técnico, voto ou credencial eleitoral. GET /api/v1/cipa/member/dashboard e POST /api/v1/cipa/member/login, JWT Neon verificado e limitador compartilhado de login. Não troca senha/código legado nem concede conta automaticamente. QA SQL de dois membros, atribuição, reuniões e revogação, rollback. CI API configurada. Perfil original exige workerId e representation: fonte Neon ainda não tem esses campos verificados, retorna null em vez de inventar; cliente original de e-mail/código Apps Script não conectado. Próximo passo: cadastro explícito de vínculo de trabalhador/representação e cliente de sessão separado, UI original, acesso às atas por compartilhamento explícito, fotos, notificações, offline e credenciais Vercel. Sem produção/histórico.


## Minha CIPA: vínculo de perfil com trabalhador sincronizado

- Run 48044603187 SUCCESS. Migração 036 homologação: cipa_member_profiles_v1, histórico privado de versões; associa vínculo de membro existente a trabalhador não excluído da mesma empresa, representação explícita e cargo declarado pelo técnico, confirmação obrigatória. Não cria contas nem infere identidade a partir do nome. Uma pessoa/trabalhador por mandato, bloqueio de troca silenciosa de trabalhador, validação de função compatível com contrato original. GET /api/v1/companies/:uuid/cipa/mandates/:uuid/member-profiles e PUT /member-profiles/:uuid. Dashboard v2 passa a fornecer workerId, representation, jobTitle e profileReady quando vínculo confirmado e trabalhador disponível; não inventa valores, mantém perfil incompleto sinalizado quando ausente/excluído. QA SQL de empresa alheia, confirmação, duplicidade, edição, membro não autorizado, painel e exclusão, rollback. CI API configurada. Não provisiona identidades nem altera vínculos antigos; interface Flutter original, cadastro inicial de membros, seleção visual do trabalhador, retificação de vínculo incorreto e distribuição ainda pendentes. Sem produção/histórico.


## Minha CIPA: tela original em modo Neon opt-in

- Run 48045009252 SUCCESS. Adiciona cliente separado NeonCipaMemberApi com login pessoal, sessão em memória, HTTPS sem redirect, perfil confirmado e filtros empresa/mandato/membro, revisão de vistoria e ação, desligamento em 401/403, conflito exige atualização. Reusa CipaMemberPortalScreen, cabeçalho e roteiro original; modo padrão antigo permanece. AUDITAR_MEMBER_NEON_PILOT=true e AUDITAR_MEMBER_NEON_ORIGIN configurados apenas na homologação. Conecta painel, envio de vistoria programada, andamento e ciência da recomendação programada; não simula funções não implementadas. Login piloto por senha individual, não substitui fluxo de código e-mail original. Testes Dart e montagem Android em Linux/Windows configurados. Ainda faltam execução CI, homologação física, provisionamento real de contas, UI de validação presença/atas, compartilhamento, fotos, offline, credenciais Vercel. Sem publicação/produção.


## Minha CIPA: editor de reunião, presença e ata

- Run anterior 48045392223 Ubuntu falhou em flutter analyze por warnings de asserção de nulidade e infos de estilo. Corrigidos getters dos clientes, CI mantém erros/warnings fatais e infos não fatais. Tela original recebe botão/editor inline apenas quando canValidate=true do servidor, ligado à API real de homologação. Confirma realização explicitamente, registra presença individual/ausência/justificativa com revisão, salva rascunho e confirma ata com fingerprint e lista completa; bloqueio server-side permanece. Editor inline desmontado ao sair da sessão, sem modal persistente; logout em revogação. Teste de chamadas e payloads configurado. Não cria assinatura de outros membros nem comprova presença automaticamente. CI e homologação física pendentes; produção intacta. Compartilhamento e PDF de ata, Meet automático, fotos, offline, tela ADM, credenciais Vercel ainda pendentes.


## CIPA: publicação controlada e PDF da ata validada

- Migração 037 em homologação: compartilhamento explicitamente confirmado pelo membro designado ou técnico, revisão e histórico de liberações/revogações. Apenas ata validada; membro destinatário ativo e vigente do mesmo mandato, incluído no roster congelado. Cópia omite justificativas individuais, identificadores pessoais internos e Meet URL; texto livre exige revisão de privacidade humana. Dashboard lista atas liberadas. GET /api/v1/companies/:uuid/cipa/meetings/:uuid/minutes-publication, PUT /share, GET /pdf. PDF A4 multipágina privado, dados da reunião, conteúdo integral, lista de presença, autor, data, revisão e hash da lista; não é assinatura certificada. Caracteres fora de WinAnsi rejeitados (422) para não modificar texto silenciosamente. QA SQL: rascunho bloqueado, acesso antes/depois, confirmação, privacidade, revogação e histórico, rollback. CI API/PDF configurada. Interface de compartilhamento/download e renderização visual do PDF pendentes; não retira cópias previamente baixadas. Sem produção/histórico. Credenciais Vercel pendentes.


## Minha CIPA: consulta, compartilhamento, exportação e ciência individual

- Run 48046436947 SUCCESS API/PDF. Flutter 48045881559 falhou nos dois OS por resposta MockClient Latin-1 com texto português; mock corrigido para bytes UTF-8. Migração 038 aplicada em homologação: recibo individual de ciência da ata compartilhada, vinculado a revisão e hash do conteúdo e da presença, confirmação explícita, timestamp e autor, idempotência. Ciência não prova presença e não é assinatura certificada. Interface original recebe painel de publicação de atas validadas, consulta, privacidade, revogação, recibo e exportação PDF autenticada (sem URL pública, limite 8MiB, sem cache automático). file_picker 10.3.10 selecionado para salvar bytes via diálogo nativo. Cópias exportadas não são revogáveis. CI, QA do recibo, teste físico Android/Windows, assinatura propriamente dita e credenciais Vercel pendentes. Sem produção.


## Minha CIPA: assinatura individual por aceite autenticado

- Migração 039 homologação: aceite explícito da versão da ata (hash SHA-256 do conteúdo e presença), registrado sob identidade individual, nome do participante, data/hora e declaração versionada. Exclusivo a membro ativo do mandato incluído como presente na lista congelada, após ciência da ata compartilhada. Idempotência e RLS; sem edição/exclusão pelo cliente. GET /minutes-publication/signature, POST /sign, GET /signatures (resumo restrito ao técnico/validador). QA SQL: ciência prévia, hash errado, aceite, repetição, ausente impedido, resumo autorizado, revogação; rollback. Interface Minha CIPA inclui confirmação explícita e status dos presentes. Trata-se de aceite eletrônico autenticado, sem certificado digital, assinatura manuscrita ou reautenticação específica; não afirma conformidade jurídica irrestrita. PDF original ainda não incorpora lista de assinaturas, próxima etapa. Run anterior 48047107863 API SUCCESS e Ubuntu Flutter 48047107839 SUCCESS no job Linux, Windows ainda em curso na consulta. CI nova e teste físico pendentes; produção e credenciais Vercel não alteradas.


## CIPA: exportação da ata com aceites individuais

- Migração 040 homologação: cipa_minutes_export_v1 consulta publicação autorizada e inclui em uma consulta a lista de presentes congelada e aceites correspondentes ao hash de conteúdo e presença, com pendências, data/hora e instante de emissão. Sem identificadores internos ou justificativas. PDF multipágina imprime essa posição, não falsifica assinaturas e não muda a ata. Testes CI configurados. Runs anteriores 48047107839 e 48047107863 SUCCESS (Flutter Linux/Windows e API); 48047610665 SUCCESS API. Run Flutter mais recente em curso na consulta. Sem produção/publicação.


## CIPA: fotografias Antes × Depois privadas

- Run 48047903312 SUCCESS (API/PDF com aceites). Migração 041 em homologação: par atômico de JPEG/PNG, até 1 MiB cada, 100 MiB por empresa; vinculado ao relato e versão da orientação, somente membro titular do relato com ciência e confirmação de privacidade pode enviar; TST autorizado e membro próprio consultam. Hash SHA-256, cabeçalho e marcador final do formato, imutabilidade e rejeição de par idêntico; não é validação completa do conteúdo visual, EXIF não removido, não comprova correção. GET/PUT /api/v1/companies/:uuid/cipa/observations/:uuid/corrections/:uuid/photos, GET /before|after com bytes privados, sem cache e hash conferido. QA SQL com PNGs sintéticos: par idêntico rejeitado com rollback, privacidade, gravação/retry, troca bloqueada, membro alheio, leitura correta e orientação superada, rollback. CI API configurada. Fotos opcionais no fluxo técnico; conclusão permanece humana. UI de seleção/compressão/revisão de privacidade, metadados e visualização, gestão de retenção, sincronização offline e publicação ainda pendentes. Sem produção.


## Minha CIPA: tela de evidências Antes × Depois

- Runs 48048397215 API, 48047610695 Flutter SUCCESS. Adiciona painel inline de recomendação vinculada à vistoria, descrição antes/depois, ciência prévia, galeria e câmera Android, raster JPEG novo (orientação normalizada, 1600 px, máximo 1 MiB; não copia EXIF/GPS), visualização e envio privado par, leitura com SHA-256. Exceção de sessão de até 2 min só durante seletor explícito: portal oculto em segundo plano e bloqueado durante seleção, nova verificação de vínculo antes de devolver foto. Não mantém rascunho offline. Fotos não comprovam eficácia automaticamente; revisar rostos/dados visíveis. Envio textual e fotográfico são duas operações; se segunda falhar, relato textual permanece, atualização permite tentar anexar enquanto orientação atual. Dependências e testes configurados, CI e câmera/galeria física pendentes; backend não remove metadados de outros clientes, não é garantia de anonimização. Sem produção/publicação.


## Minha CIPA: foto opcional de perfil

- Migração 042 homologação: foto JPEG privada por empresa, mandato e membro com trabalhador confirmado, revisão e SHA-256, alteração/remoção apenas pelo próprio membro vigente, leitura por membro próprio ou técnico autorizado. Exclusão lógica da foto com bytes nulos, revisão preservada; backups podem manter versões antigas. QA SQL: confirmação, retry, acesso de outro membro, leitura técnica, remoção indevida e versão antiga bloqueadas, revogação; rollback. Fixture JPEG de cabeçalho/terminador, não valida decodificação real. Interface cabeçalho original em piloto, câmera Android/galeria, prévia, raster JPEG novo até 480 px/256 KiB e remoção explícita, sem biometria, sem reconhecimento facial. API com hash e sem cache. Testes CI configurados. Run anterior Linux 48048903791 aprovado no job Ubuntu, Windows em curso na consulta. Teste físico, gestão de retenção/backups, descarte completo de metadados de clientes externos e publicação Vercel pendentes. Sem produção.


## Minha CIPA: central de lembretes individuais

- Migração 043 homologação: wrapper do dashboard autorizado gera lembretes dinâmicos de reunião nos próximos 7 dias, confirmação de reunião encerrada pelo designado, presença/ata pendente, vistoria/tarefa aberta próxima ou atrasada, orientação programada não lida, ata ainda não compartilhada para conferência, ciência ou assinatura de ata compartilhada. Cálculo America/Fortaleza, prioridade, cap 200 com total/truncamento, sem nova tabela de dados pessoais, sem envio externo. QA SQL: dois membros, isolamento, reunião futura e confirmação, ata rascunho/validada, assinatura e ciência de ausente, envio de vistoria e orientação lida, rollback. Tarefas e limites de 200 não exercitados no QA SQL. API usa wrapper, cliente preserva filtro de escopo e UI inclui sino, contador e central priorizada; atualização manual ou recarga do painel, sem push/SMS/e-mail, sem fila de entrega. Runs anteriores 48048903791 Flutter SUCCESS, 48049509270 API SUCCESS; Flutter foto de perfil ainda pendente na consulta. CI nova e teste físico pendentes. Produção/Vercel intocadas.


## Prioridade Painel do Cliente — 08/12/2026

- CIPA pausada por solicitação: docs/RETOMADA_CIPA_20261208.md, commit d4afecec, CI 48050067629 e 48050067573 SUCCESS. Não avançar offline CIPA por enquanto.
- Migração 044 homologação: catálogo dedicado do cliente, exclusivamente identidade ativa legado cliente e memberships ativos client/company_admin; flag all_companies não amplia acesso. Empresa vinculada aparece mesmo sem inspeção publicada (zero somente quando indicador autorizado). Permissões booleanas explícitas, seis chaves existentes, nenhuma concessão nova. Indicadores e listas somente de inspeções publicadas, excluídas arquivadas e rascunhos; pendências abertas separadas de aguardando validação. GET /api/v1/panels/client/companies e /:uuid, JWT e sessão cliente, no-store. Limites 200 com truncamento; paginação futura. QA SQL: empresa alheia, rascunho excluído, contagens, permissões ausentes e string true, revogação, perfil técnico bloqueado; rollback. CI nova configurada. API antiga, histórico, relatórios, telas e sincronização preservados. Próximo: login cliente próprio, adaptar ClientPortal.html original ao catálogo e tratativas/evidências autorizadas; homologação visual e Vercel ainda pendentes. Sem produção.


## Painel do Cliente: login e página inicial integrada

- Run 48050893050 SUCCESS (catálogo 044). Login POST /api/v1/panels/client/login utiliza Neon Auth/JWT com subject verificado, limitador durável compartilhado e catálogo exclusivo de cliente; sem criar contas, sem guardar senha ou cookies. Nova página de homologação /cliente no mesmo projeto central, reutiliza logo original de ClientPortal.html, cores e nomenclatura, sem substituir portal Google Apps Script existente. Token somente em memória, logout local por inatividade, saída/aba oculta, bloqueio de resposta antiga e seleção fora do catálogo. Seletor de empresa, indicadores publicados, consulta de NC com pesquisa e filtros, histórico de visitas publicadas. Permissões exatas, sem métricas simuladas, sem HTML de dados não confiáveis, CSP e no-store. Downloads, evidências, tratativas, ações, treinamentos e documentos explicitamente indisponíveis até integração. Testes de login, sessão, filtros e sintaxe configurados. Sem deploy, login real do provedor e conferência visual/funcional física pendentes; API hosting permanece releaseEnabled:false, credenciais Vercel pendentes. CIPA congelada, legado preservado.


## Correção de escopo: Painel do Cliente atual

Por solicitação do usuário, retirar a página paralela /cliente e trabalhar exclusivamente na publicação original do projeto auditar-sst Vercel, confirmada em docs/PAINEL_CLIENTE_ATUAL_20261208.md. Login e catálogo de homologação preservados para futura integração; transporte em módulo não público. CI anterior 48051430978 SUCCESS. Sem alteração da publicação atual: consulta dos arquivos originais veio truncada, portanto ainda é necessário recuperar a fonte integral. CIPA congelada.
