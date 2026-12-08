# Painel do Cliente atual — referência confirmada em 08/12/2026

O usuário esclareceu que não deseja criar novo painel. Trabalhar exclusivamente no painel atual da Vercel:
- URL informada: https://auditar-lt4guveq1-auditarsolucoes-3990.vercel.app/
- Projeto verificado: auditar-sst (prj_7mxB3jm7ewv6kgabsc8CrAzJ4HjE).
- Publicação específica: dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa, READY, production.
- Alias do mesmo projeto confirmado na Vercel: https://auditar-sst.vercel.app/ e https://auditar-sst-auditarsolucoes-3990.vercel.app/. O hostname da publicação específica é versionado; futuras publicações devem manter os aliases do projeto, sem criar outro projeto.
- Arquivos da publicação: src/public/index.html, src/public/cliente-original.js, src/public/auditar-transport.js, src/api/legacy.mjs, src/api/health.mjs, src/package.json, src/vercel.json. A consulta retornou conteúdo truncado de index.html, cliente-original.js e legacy.mjs; recuperar cópia integral e conferir hash/diferenças antes de modificar ou publicar.
- A versão ClientPortal.html do Apps Script no repositório não é confirmação de equivalência à publicação Vercel atual. Não substituir às cegas.
- Removida a página paralela /cliente (HTML/CSS/JS, rewrite, link de entrada). Mantidos catálogo 044, login dedicado e módulo de transporte em código não público para aproveitamento futuro, sem ativar nem substituir login original.
- CI anterior 48051430978 aprovado. Validar CI após limpeza. Ambiente produtivo e publicação indicada não modificados. Não alterar CIPA, históricos, banco de produção, credenciais ou projetos distintos.
- Próximo passo: recuperar fonte completa da publicação atual, versionar baseline fiel, testar e integrar melhorias diretamente à interface original; preservar login, relatórios, evidências, tratativas, permissões e navegação.

## Recuperação parcial confirmada

- Quatro arquivos recuperados integralmente e comparados com SHA-1 da Vercel: health, package, transporte e configuração. Referência somente leitura em `reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa`.
- Três arquivos faltam: index.html, cliente-original.js, api/legacy.mjs. Busca GitHub e Library não encontrou baseline idêntica. Não armazenar respostas truncadas.
- `node tools/verify_client_panel_baseline.mjs` exige todos os arquivos; `--partial` confere os quatro existentes sem declarar baseline completa. Nenhum deploy. O health original indica `loginEnabled:false`; integração real ainda precisa ser confirmada. Sem alterar CIPA.

## Melhoria compatível do transporte original

- CI de remoção da página paralela 48052096466 SUCCESS. Criado `feature_sources/client_panel_transport_compat_v1.js` como substituição isolada de `src/public/auditar-transport.js` do painel existente, sem nova página, mantendo o original verificado intocado. Mesmo `AuditarTransport.call(method,args,success,fail)`, POST `/api/legacy`, formato do corpo, login `agUnifiedLogin`, bearer, cookies same-origin. Timeout 120s inclusive leitura do corpo, sem redirecionamento ou cache, falhas amigáveis de conexão/JSON/HTTP e callback único. Nenhum retry automático de POST, pois a gravação pode ter sido concluída. Erros de negócio HTTP 200 preservados para tratamento original. Não muda login, sincronização ou backend. Tempo de espera escolhido provisoriamente; conferir PDF grande e latência real antes da liberação.
- Testes unitários e CI configurados. `tools/stage_client_panel_transport_v1.mjs` só prepara candidato após conferir todos os sete hashes exatos do manifesto; recusa fonte incompleta e não escreve na publicação. Os três arquivos grandes ainda faltam. Sem deploy, sem validação E2E do painel real, sem alteração CIPA ou produção.

## Filtro de não conformidades e importação de relatórios externos

- Migração 045 homologação. Classificações verificadas no Performance: imediata/crítica/grave, alta, média, baixa. Normalização central mantém equivalentes masculino/feminino e inglês, filtro paginado por classificação e situação com contagem das quatro categorias. Apenas NCs não arquivadas de inspeções publicadas da própria empresa, com permissão individual. Relatório externo publicado identificado na listagem.
- PDF externo privado até 2 MiB (piloto), 100 MiB/empresa, hash SHA-256 e duplicidade por empresa, arquivo original restrito a técnico autorizado. Importação começa como rascunho; publicar exige revisão explícita das ocorrências, recomendação, classificação, página, empresa/local/data e privacidade. Publicação transacional gera inspeção e NCs no acompanhamento central sem duplicar em reenvio; arquivo permanece privado. Classificação original no registro de revisão. Não há extração automática, OCR, análise antivírus ou validação estrutural completa de PDF; Word, arquivos maiores, UI de revisão/upload no painel e app e homologação visual pendentes. Não expor PDF no cliente sem autorização específica.
- Rotas GET /api/v1/panels/client/companies/:id/findings?classification=Média&status=open&limit=100&offset=0; GET /api/v1/companies/:id/external-reports; GET/PUT /external-reports/:reportId; GET /file (attachment privado); POST /publish. Reutiliza JWT/isolamento Neon e mantém produção intacta. QA SQL passou: rascunho invisível, permissão, empresa alheia, duplicação, publicação atômica e filtros imediata/média; fixture sintética de cabeçalho PDF, não teste de renderização. CI API configurada. A tela atual Vercel ainda não foi modificada: três fontes originais seguem truncadas. Transporte anterior run 48053172759 SUCCESS.

## Importação externa — interface técnica

Run 48054192807 SUCCESS API 045. Tela integrada ao acesso técnico de homologação existente por empresa. Seleção de PDF até 2 MiB, rascunho privado, lista, revisão manual dos achados com título, descrição, recomendação, classificação e página, confirmação de privacidade e publicação. Retry com ID em memória; revisão não salva é descartada ao sair ou trocar relatório. Sem extração automática, Word, fotos separadas ou prazo na interface desta etapa. Data sem hora registrada à meia-noite de Fortaleza. Original privado, sem visualizador embutido. Testes sessão/Flutter configurados; sem publicação, sem alteração de CIPA ou do site original. Fonte integral do site pendente.

## Permissão exclusiva de relatórios externos

Decisão expressa do usuário: somente administração da Auditar e técnico autorizado, com vínculo ativo à empresa, podem listar, ler, baixar o original privado, importar, revisar e publicar relatórios externos. Cliente comum e administrador da empresa cliente não recebem acesso, mesmo com permissões de relatórios/evidências; permanecem aptos a consultar NCs publicadas conforme permissões existentes. A função SQL 045 já exige simultaneamente papel técnico/administrador Auditar e staff_access; não ampliar. Reforço explícito na sessão Flutter e texto de acesso. QA real Neon de homologação (tools/qa_external_report_roles_v1.sql): técnico e administrador Auditar autorizados, 15 tentativas negadas para cliente, administrador da empresa e técnico de empresa alheia (cinco operações cada), revogação bloqueada, rascunho invisível; rollback. Teste API adicional de rejeição em todas as rotas. Extração automática/IA ainda pendente; nenhum deploy, CIPA pausada.
