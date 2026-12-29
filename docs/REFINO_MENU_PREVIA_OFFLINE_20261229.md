# Refinamento do menu e correção da prévia offline — 29/12/2026

Base da integração Claude: `6bef2bfb43cf98d9594d6dd7bd81a39f211d85cc` da branch `qa/sst-fly-painel-completo-20261225`. Inclui o ajuste do menu `67607fc9` integrado por `bc715284`, as correções do teste 3+3+1 e o ensaio de produção documentado. O deploy anterior 2568356 é preservado.

## Mudanças

- Grupo/gestão, somente até 900 px: colunas de no mínimo 160 px, quebra normal entre palavras e largura mínima intrínseca do texto. O rótulo original `Treinamentos e DDS` não é abreviado. O grupo continua com duas linhas e rolagem horizontal interna quando necessário. A coluna do ADM conserva os 116 px; os sete destinos continuam na ordem 3+3+1 a 390 px. O cliente conserva o menu superior em linha única. Não foram alterados destinos, controle de acesso ou ordem.
- CSS: 62.802 bytes (antes 62.872); 1.198 bytes livres no limite de 64.000. Compactação restrita à regra móvel do V48 e remoção de declarações duplicadas já aplicadas pelo próprio V48. Prefixo original e camada desktop continuam idênticos por hash.
- `portal-preview.cjs` já fazia a montagem por `createFullPanelPage`, exatamente como o servidor. A auditoria constatou que o código recuperado referencia `formatCpfCnpj` sem declará-la, inclusive no painel ADM real quando a empresa tem documento. O patch de navegação verificado agora inclui o formatador exclusivamente visual (CPF/CNPJ numéricos, preserva os valores não reconhecidos e já formatados). Não altera dados nem validação.
- A fixture `agGroupRollup` devolvia `ok:true` sem `counts`; o mock agora respeita o contrato do servidor (incluindo `trainingExpired`, lista de unidade, atividades e cobertura). Indicadores sem informação ficam `null`. Nenhuma chamada real sai da prévia. O teste de navegador volta a falhar por qualquer erro JavaScript, sem exceções, e verifica o CNPJ na lista ADM, o comparativo do grupo e os retângulos de cada palavra do menu Treinamentos.

## Verificação local

```sh
node --test central_neon/original-ui-candidate-v1.test.mjs fly_sst_prod/original-panel-runtime.test.mjs fly_sst_prod/original-panel-actions.test.mjs tools/layout_v1/portal-navigation.test.mjs
# 58/58
node --test central_neon/*.test.mjs fly_sst_prod/*.test.mjs tools/layout_v1/portal-navigation.test.mjs
# 256/256 nesta cópia local dos testes do painel/servidor
node tools/layout_v1/portal-preview.cjs feature_sources/panel-professional-v15.css /tmp/portal-refinado
```

As três prévias fictícias e as molduras móveis foram geradas. O teste de contrato executou o mock em VM e conferiu o script servido byte a byte, os três perfis, a proibição de rede e os indicadores da API. O teste do formatador cobre campos vazios, CPF, CNPJ, já formatado e valor não reconhecido.

**Verificação visual pendente:** o executável Chromium não está disponível neste executor (`/usr/lib/chromium/chromium: not found`); a execução do teste interrompeu-se na inicialização do navegador, não no código da página. Não há novas capturas verificadas. No computador do Claude:

```sh
CHROMIUM_PATH=/caminho/do/chrome node tools/layout_v1/portal-menu-order-browser.test.cjs /tmp/portal-refino-390
```

Depois executar a suíte integral da branch de trabalho, conferir as capturas 390/768/900 (cliente, grupo, Central ADM), e só então integrar e publicar em homologação. Também conferir desktop com o mesmo servidor. Não publicar em produção até revisão e aprovação. A largura mínima maior no grupo pode aumentar a rolagem lateral, sem alterar a ordem nem o acesso aos destinos.

A entrega não altera APIs, banco, R2, Fly, app Android/Windows, Minha CIPA nem a Web Flutter. Nenhum workflow disparado manualmente. A aprovação visual do layout da Rotina SST Web continua separada para os apps nativos.

## Continuidade: validação isolada

Na branch de integração `44a7bd06c675308f0326843a02261c9b35f2682b` há três commits posteriores à base, apenas em documentação de produção e workflow nativo. As mudanças deste candidato não conflitam com eles. A branch candidata os incorpora sem alterar a branch do Claude.

Nesta etapa o teste de navegador foi estendido a 1366 px, com capturas em 390, 768, 900 e 1366 px de todos os três perfis, e clique de verificação de navegação em 390 e 1366 px. O teste continua exclusivamente local e fictício. O Chromium deste ambiente ainda não tem executável, e o navegador remoto não tem acesso ao servidor local. Regressão local: 256/256 antes da alteração exclusiva do teste de navegador; os 58 testes direcionados passaram novamente. Não há novas capturas verificadas.

Workflow de validação opcional `.github/workflows/qa-sst-portal-browser-20261229.yml`: somente a branch candidata, somente quando a definição deste workflow é modificada por push sem `[skip ci]`, com permissões `contents: read`, limite de 6 minutos e nenhum deploy/segredo/compilação Flutter. O arquivo foi preparado sem disparar execução, aguardando a autorização de Luan para usar GitHub Actions. O teste também pode ser executado diretamente na máquina do Claude com Chrome instalado.
