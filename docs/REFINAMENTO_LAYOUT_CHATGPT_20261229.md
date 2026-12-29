# Refinamento visual — entrega 01: navegação dos painéis

Data: 29/12/2026. Base: `de56aab9ea8c1784e9da1c48f6af57bd4e369b20` (qa/sst-fly-painel-completo-20261225). Branch exclusiva: qa/chatgpt-layout. **Candidato de revisão, ainda não homologado visualmente.**

## Escopo

Uma única área: navegação do painel original servido por `createFullPanelPage` em `/cliente`, nos perfis Cliente, Central ADM e Diretoria/Grupo. O patch visual é o bloco V48, acrescentado ao fim de `feature_sources/panel-professional-v15.css`. 

- Desktop: espaçamento dos itens, legibilidade, alvos de 44 px de altura, estado ativo destacado com a cor verde existente e foco de teclado interno ao botão.
- Largura de até 900 px: menu compacto de duas linhas com rolagem horizontal dentro do menu, rótulos capazes de quebrar linha e indicador ativo inferior. A ordem do DOM, os botões, ícones, alertas e o acesso por perfil continuam os mesmos.
- Não altera HTML, scripts, rotas, nomes dos módulos, regras de visibilidade, cores da identidade, fonte, logo, formulário, publicação, autenticação, banco ou APIs.
- Nenhuma alteração em Minha CIPA, no checkpoint Flutter, nos patches existentes ou nos workflows. O app técnico será uma entrega separada (novo patch final); antes de mexer na home ou tela compartilhada avisar o Claude.

## Evidência local

Original: 59.245 bytes, blob Git `1bf69299a9cba1b37f7cd72ed57a734eb8b1e6af`. Novo CSS: 61.000 bytes, ainda abaixo do teto de 64.000 bytes do carregador. Testes:

```sh
node --test central_neon/original-ui-candidate-v1.test.mjs \
  fly_sst_prod/original-panel-runtime.test.mjs \
  fly_sst_prod/original-panel-actions.test.mjs \
  tools/layout_v1/portal-navigation.test.mjs
```

Resultado 55/55 (21 de UI/runtime, 31 de ações, 3 de layout); os três novos testes confirmam original preservado, tamanho, escopo das regras e bytes idênticos de HTML e scripts servidos antes/depois. Não equivalem a uma homologação visual.

## Captura antes/depois pendente — não integrar sem revisar

A execução local não tem binário Chromium utilizável; o navegador remoto recusou o URL de arquivo local. Não foram obtidos prints verificados. Não usar imagens simuladas como evidência. O gerador abaixo montou as prévias HTML offline com o HTML e JavaScript reais, CSS de cada versão e respostas fictícias (a renderização em navegador **não** foi validada). Não contém contas, credenciais, arquivos ou dados reais. Não faz parte do build, nem deve ser publicado.

Na cópia local do Claude:

```sh
git show de56aab9ea8c1784e9da1c48f6af57bd4e369b20:feature_sources/panel-professional-v15.css > /tmp/layout-antes.css
node tools/layout_v1/portal-preview.cjs /tmp/layout-antes.css /tmp/layout-antes
node tools/layout_v1/portal-preview.cjs feature_sources/panel-professional-v15.css /tmp/layout-depois
```

Abrir localmente os arquivos `cliente.html`, `admin.html`, `grupo.html` e seus equivalentes `-mobile.html` em ambas as pastas; confirmar que o perfil correto carregou e tirar prints no mesmo tamanho. Caso a fixture não represente o perfil corretamente, usar o servidor local com contas fictícias. Validar em 1366×850, 768×1024 e 390×844 (também 320 px quando possível). Salvar as imagens e conferir:

- Cliente: painel inicial, plano de melhorias, treinamentos, relatórios, módulos habilitados; não expor módulos desligados.
- ADM: itens/menu administrativo, seleção de empresa e navegação de volta.
- Diretoria: menu e unidades permitidas; sem ação de escrita.
- Todos: rolagem do menu em tela pequena sem rolagem horizontal do documento, todos os itens alcançáveis via toque e teclado, foco perceptível, ativo correto, textos completos, logout remove menu, barra inferior existente permanece funcional.
- Confirmar que nenhuma tela nem função desapareceu. Se algum caso reprovar, ajustar somente nesta branch antes de integrar.

Rollback: retirar somente o último bloco V48 ou reverter o commit desta entrega. Não há migração ou mudança de configuração. Não houve publicação, Actions, alteração de produção ou integração na branch do Claude.
