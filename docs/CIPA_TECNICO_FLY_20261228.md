# Gestão da CIPA pelo técnico na homologação do Fly (28/12/2026)

## Situação antes

A Web do técnico (candidata `9b0efadb`) já chama `/api/v1/cipa/staff/companies/{empresa}/...` para listar mandatos, integrantes, reuniões, ações e inspeções da CIPA. O Fly respondia `503 operational_api_disabled` para todas essas rotas, então o módulo CIPA da Web não carregava dados.

## O que mudou

- Novo estágio só de homologação: `SST_CIPA_STAFF_QA=true` (leitura) e `SST_CIPA_STAFF_WRITE_QA=true` (gravação). Fora do app `auditar-sst-qa` e do ambiente `homologacao` o servidor não sobe.
- Usa a mesma tabela de rotas do piloto Neon (`central_neon/cipa-staff-hosted-v1.mjs`, agora exportada como `cipaStaffHostedRoute`) e o roteiro original `cipa-staff-router.mjs`.
- Diferença para o piloto: não há empresa/mandato fixos. Cada pedido confere, na mesma transação, que quem chama é técnico ou ADM daquela empresa (`cipa_staff_overview_v1`). As funções SQL originais aplicam o resto das regras.
- Continuam fechadas: ativação/revogação de conta de integrante (as funções `cipa_member_account_prepare_v1` e `cipa_member_access_revoke_v1` não existem no banco de homologação) e validação de fotos de correção.
- Camada HTTP: rotas da CIPA aceitam GET, PUT e POST em JSON até 32 KB; demais rotas fechadas seguem fechadas.
- Arquivos: `fly_sst_prod/cipa-staff-runtime.mjs` (+ teste), `identity-runtime.mjs`, `stage-http.mjs`, `server.mjs`, `fly.toml`, `fly_sst_prod/fly.homologacao.toml`, testes de alvo e da imagem.

## Publicação e conferência

- Commit `729c97e6`, deploy Fly 2563563. Saúde 200; flags CIPA, R2 primário e convite ativas.
- Sem token: `401 authentication_required` (antes `503`). Rota desconhecida: `503` na camada HTTP.
- Mandato fictício criado para a empresa **QA FICTÍCIA A** pela função original, como ADM: "CIPA 2026/2027 - teste de homologacao", ativo de 01/12/2026 a 30/11/2027, chave `matriz`.

## Falta

- Teste com login real do técnico A na Web: abrir CIPA da empresa A, ver o mandato, cadastrar integrante, agendar reunião.
- A Web não tem tela para **criar** mandato (só lista); hoje o mandato precisa ser criado por função. Avaliar com o usuário de onde ele deve nascer (eleição no app ou Central ADM).
- Minha CIPA: convite e primeiro acesso do integrante (mesmo modelo do convite de cliente), ativação das contas e página/app do integrante.
