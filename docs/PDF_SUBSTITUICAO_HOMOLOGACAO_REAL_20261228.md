# Substituição de PDF — CI e implantação de homologação de 28/12/2026

Continuação de [PDF_SUBSTITUICAO_CANDIDATA_20261228.md](PDF_SUBSTITUICAO_CANDIDATA_20261228.md) e [R2_PRIMARY_INTERNAL_HOMOLOGACAO_REAL_20261228.md](R2_PRIMARY_INTERNAL_HOMOLOGACAO_REAL_20261228.md). Somente ambiente QA; não constitui aprovação de produção.

## CI aprovado

Execução [52338759186](https://github.com/tstauditarsolucoes-tech/auditar-sst/actions/runs/52338759186), origem de build `9c2292803724eabe59ebda82b74b321d4d17bafb`:
- Build e stage aprovados, 20 testes Dart (9+5+3+3), 23 testes adicionais API e 167 testes na imagem final. Migração/retorno do conjunto de gerenciamento de mídia em PostgreSQL 16 descartável aprovado. A imagem QA foi aceita no alvo QA e rejeitada pelo alvo de produção.
- Fonte original e menu: 17 módulos preservados e um acrescentado; Roboto local com licença. Navegação Chrome com central sintética: biblioteca de checklists, modelos de relatórios, seis etapas da investigação, documentos APR/PT/AR/PET, vistoria, sincronização, fotografia, assinatura, geração/preview PDF com PDF.js local, publicação e compartilhamento.
- Navegação provou cancelamento da substituição, confirmação, solicitação ao servidor, lista, retirada de PDF e foto, preservação dos originais. Logs `ORIGINAL_CLIENT_PDF_REPLACEMENT_OK`, `ORIGINAL_CLIENT_MEDIA_WITHDRAWAL_OK`, `SYNTHETIC_ONLINE_INSPECTION_OK admin`. A central sintética permanece distinta do teste real abaixo.
- Branch `release/sst-fly-homologacao` avançada a `60718ab3b5bf564f719adb5de5dacb8d20c94128`. Comparação confirmou somente Web empacotada, manifesto e configuração QA no commit de stage. Configuração fixa a branch Neon QA, mínimo de zero máquinas e auto-stop/start, sem modificar produção.

## Migração e deploy QA

- Migração aplicada na branch `br-snowy-lab-besdjf1f`, após CI aprovado, com guarda de fixture, corpo original exato, privilégios, owner, search_path e contagem de empresas/vistorias/mídias/recibos/vínculos/auditoria. Corpo md5 antes `d804fbfedab9380e8c2211ec86ada7cf`, depois `04b9a52c7a8268d3293a462b0d4f05de`, SECURITY DEFINER e ACL restrita a owner/API preservados. Conferência independente: 6 mídias, 9 recibos verificados, zero vínculos na vistoria de teste. Nenhum dado real alterado.
- Deploy manual [2563002](https://fly.io/apps/auditar-sst-qa/deployments/2563002/deploy) do SHA acima iniciou no app QA.

## Correção de configuração e segundo deploy

O primeiro deploy mostrou regressão no manifesto gerado: as flags de homologação da interface completa, primeiro acesso e convite de cliente tinham sido omitidas. Corrigidas sem recompilar a Web: `SST_ORIGINAL_FULL_PANEL_QA`, `SST_FIRST_ACCESS_STAGE` e `SST_CLIENT_INVITE_QA` restauradas no manifesto raiz e no template de homologação, com guarda adicionada aos testes de alvo. 7/7 testes de alvo locais aprovados. Commit `e121c1abb83122409403bef9b21245db8e244ee8` na release QA, [deploy 2563025](https://fly.io/apps/auditar-sst-qa/deployments/2563025/deploy) concluído. Nenhuma nova execução do Actions. A máquina existente foi reutilizada.

Verificação no processo implantado: HTTP 200, database ready, R2 ready, homologação, operacional=false, primaryFlag=true, inviteFlag=true, fullPanelFlag=true, firstAccessFlag=true. Candidata Web `9c2292803724eabe59ebda82b74b321d4d17bafb`; SHA-256 do módulo de publicação `926bea12efb83a3b78816245359d653777525a6f89810deea46cd867728c9998`.

## Prova com banco e bucket reais de QA

Script [publication-pdf-replacement-real-qa-smoke.mjs](../central_neon/qa/publication-pdf-replacement-real-qa-smoke.mjs) passou por `node --check` e foi executado em grupos no processo da máquina QA, usando os módulos efetivamente implantados e a configuração de ambiente real. O script não emite nem cria sessão, senha ou token de usuário: usa verificador injetado **somente no processo isolado de teste**, identidades fictícias pré-existentes e as permissões/regras do banco real; não modifica o verificador do serviço HTTP. Não equivale a um login autêntico em navegador. SHA-256 do script executado: `b9fca943b9c9331932ee22938281247f290859569c435d71bbd6090f8552914d`.

25/25 verificações passaram:
- Lista vazia inicialmente, PUT de PDF fictício válido de 603 B (201), reenvio idempotente (200), checksum e tamanho iguais.
- Compartilhamento do PDF anterior (597 B) e foto (86 B); cliente lê ambos pela rota de mídia e pelo método do Painel original, com igualdade binária e checksum.
- Identificador anterior inexistente (409), substituição por cliente (403), IDs iguais (400); lista original preservada; PDF novo não compartilhado (404).
- Substituição (200, changed=true), repetição (200, changed=false), lista autoritativa contém PDF novo e foto, não o PDF antigo.
- Cliente acessa novo PDF pelos dois caminhos (200), PDF antigo deixa de estar disponível (404), foto permanece acessível e íntegra. Técnico lê tanto o PDF anterior quanto o novo, ambos íntegros.
- Retirada do PDF novo e da foto (200), cliente não pode mais ler nenhum dos dois (404), lista final vazia.

Conferência independente no Neon após os testes: 7 mídias (antes 6), 10 recibos verificados (antes 9), zero vínculos de compartilhamento na vistoria fictícia. Os quatro arquivos dessa vistoria (PDF anterior 597 B, foto 86 B, assinatura 111 B e PDF substituto 603 B) mantêm os checksums esperados, tamanhos R2 exatos e `data IS NULL` no PostgreSQL. Total desta fixture: 1397 B no R2. Nenhum arquivo original foi removido.

## Limites e próximos passos

- Fluxos de navegação foram comprovados em Chrome com central simulada; a prova real acima cobre os módulos implantados, banco e R2, **não a autenticação genuína no navegador**. Ainda é necessária a sessão real de ADM/técnico/cliente, teste de isolamento em navegação, e homologação integral em Android, Windows e Minha CIPA.
- Restam publicação automática/atualização controlada das vistorias, demais mídias das plataformas nativas, paridade de sincronização dos documentos/relatórios e demais itens do roteiro.
- Nenhuma mudança na produção, credencial real, plano de cobrança ou aplicativo nativo. Não aprovar publicação definitiva com base somente nesta etapa.
