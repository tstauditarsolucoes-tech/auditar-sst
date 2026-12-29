# Ajuste de menu móvel dos painéis — pedido de Luan, 29/12/2026

Branch: `qa/chatgpt-layout`; base `ab28edbc0bb91fe4ff16d39f3b86fb49dc9d780f`. **Candidato não publicado; capturas reais e teste em navegador aguardam revisão local do Claude.**

## CSS de produção: somente menu a até 900 px

- Cliente (classe de perfil existente `nc32-client-mode`): menu superior em **uma única linha**, flex sem quebra e com rolagem horizontal interna. Mantidos todos os destinos habilitados, textos, eventos e barra inferior; nenhum módulo fica oculto por este CSS.
- Central ADM (classe existente `v57-admin-central`): grade de **três colunas, duas linhas, preenchimento por linha**; ordem dos seis botões acompanha a ordem do DOM: Visão geral, Empresas, Validações / Grupos, Acessos, Arquivados.
- Grupo e contexto de gestão: grade com preenchimento por linha, de uma a oito colunas, conforme o total de botões visíveis. Seletores `:nth-child() of` contam apenas os destinos sem as classes de ocultação já existentes. Para N destinos, colunas = teto(N/2), dentro dos 16 destinos originais. Assim a ordem visual da esquerda para a direita de cada linha coincide com o DOM (não 1,3 / 2,4); não são criadas mais de duas linhas. Se não couber, rolagem horizontal dentro do menu. A grade não usa ordem CSS nem preenchimento denso.
- Mantidos altura mínima de 44 px, indicador ativo, foco, cores, textos e permissões. Acima de 900 px não muda nada.

Único arquivo de execução alterado: `feature_sources/panel-professional-v15.css`, dentro da media query móvel do V48. O CSS anterior ao V48 e o restante do V48 fora da media query móvel permanecem idênticos. Antes: 61.000 bytes, blob `7f80b5651c05f2f161edb086e31988e4dc93166d`. Depois: **62.831 bytes** (1.169 livres até o limite 64.000), blob `55c691aab51b7650e826141de91d6f47dc12b911`. HTML, JS, regras de perfil, destinos e eventos não foram modificados.

## Testes efetuados

```sh
node --test central_neon/original-ui-candidate-v1.test.mjs \
  fly_sst_prod/original-panel-runtime.test.mjs \
  fly_sst_prod/original-panel-actions.test.mjs \
  tools/layout_v1/portal-navigation.test.mjs
python3 tools/layout_v1/test_patch_original_layout_v1.py /caminho/source-checkpoint.zip
```

- **56/56 Node**, incluindo 4 de navegação. Testes conferem orçamento de bytes, identidade do HTML/JS servido, identidade da parte desktop, flex de uma linha no cliente, três colunas no ADM, fluxo por linha sem CSS `order` nem `dense`, contagem de até 16 botões visíveis e leitura lógica equivalente à ordem do DOM.
- **16/16 Python** de regressão do patch Flutter anterior.
- Gerador `portal-preview.cjs` executado com sucesso, produzindo os arquivos offline fictícios dos três perfis, incluindo molduras de 390 px. Não houve acesso a sistemas reais.

## Capturas de 390 px e teste visual de geometria — pendentes

O executável do Chromium do Playwright não está instalado neste executor. Tentativa de abrir o browser local falhou antes de renderizar o primeiro painel. Também não há servidor gráfico local utilizável, então **nenhum PNG real foi capturado**. Não apresentar mockups ou imagens inventadas como prints.

Foi acrescentado o teste executável `tools/layout_v1/portal-menu-order-browser.test.cjs`, que invoca o gerador offline original. Em uma máquina do Claude com Chromium/Playwright instalado:

```sh
node tools/layout_v1/portal-menu-order-browser.test.cjs /tmp/portal-390
```

Se necessário, indicar o Chromium local com `CHROMIUM_PATH`. O teste abre somente os HTMLs locais gerados por `portal-preview.cjs`, usando a fixture fictícia, e bloqueia tráfego externo. Mede as posições reais dos botões (390, 768 e 900 px), ordena as coordenadas por linha e por posição horizontal, compara com a ordem dos botões no DOM e verifica uma linha no Cliente / duas no ADM e Grupo. Confere os 4 destinos do cliente e a barra inferior a 390 px, a sequência de seis destinos do ADM e, no grupo, muda somente a visibilidade na fixture local para exercitar 1..N destinos, preservando a ordem. As capturas a 390×844 antecedem as alterações sintéticas; saídas esperadas:

- `cliente-390.png`
- `admin-390.png`
- `grupo-390.png`
- `menu-order.json` (ordem real por linhas, criado somente após todos os casos passarem).

Para comparação com o antes, gerar cópias offline separadas:

```sh
git show ab28edbc0bb91fe4ff16d39f3b86fb49dc9d780f:feature_sources/panel-professional-v15.css > /tmp/portal-anterior.css
node tools/layout_v1/portal-preview.cjs /tmp/portal-anterior.css /tmp/portal-antes
node tools/layout_v1/portal-preview.cjs feature_sources/panel-professional-v15.css /tmp/portal-depois
```

Abrir `cliente-mobile.html`, `admin-mobile.html` e `grupo-mobile.html` em cada pasta no navegador local. Verificar o perfil carregado, a barra inferior existente, a rolagem e o foco; a prova visual real ainda não foi obtida neste ambiente e o novo teste de navegador **não foi executado até o fim**. Se houver falha de fixture, corrigir a fixture local, nunca os controles de produção. Claude revisa, valida e captura os prints antes de publicar.

## Rollback

Reverter este commit isolado. Não há migração, infraestrutura, alteração de produção, deploy nem GitHub Actions executado pelo ChatGPT. Nenhum arquivo da Minha CIPA ou patch Flutter foi alterado.
