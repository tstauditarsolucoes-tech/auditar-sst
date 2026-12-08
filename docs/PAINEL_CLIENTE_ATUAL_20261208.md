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
