# Integração do refinamento visual do ChatGPT (29/12/2026)

## Entrega

- Branch `qa/chatgpt-layout`, base `de56aab9`.
- `eb74b048`: navegação dos painéis (bloco V48 em `feature_sources/panel-professional-v15.css`), com `tools/layout_v1/portal-navigation.test.mjs` e a prévia offline `tools/layout_v1/portal-preview.cjs`.
- `fd09964f`: Rotina SST do app do técnico, pelo patch `tools/patch_original_layout_v1.py`, que instala `test/auditar_routine_layout_v1_test.dart`.

## Integração

| Passo | Resultado |
|---|---|
| Merge na branch de trabalho | `b5f32bf0` |
| Workflow da Web: patch de layout por último, depois de `patch_original_minha_cipa_fly_v1.py`, e teste Flutter da Rotina SST | `4c11456a` |
| Compilação da Web | run 52518532509, sucesso |
| Release da homologação | `cef0067e` (merge na branch de trabalho: `34589628`) |
| Deploy no `auditar-sst-qa` | 2568218 |

Os apps Android e Windows ainda não levam o layout. O workflow nativo só recebe o patch depois da aprovação visual do Luan na Web.

## Conferências

- Testes Node: 578/578 (`central_neon`, `fly_sst_prod`, `fly_sst_qa`, `tools/layout_v1`). Navegação do painel 3/3. Linha de testes do servidor do workflow da Web 23/23.
- Patch Flutter na cadeia local de patches: aplica uma vez e reaplicar não muda nada. Só altera `lib/screens/routine_hub_screen.dart` e instala o teste.
- A tela mantém os mesmos textos e destinos. `_open` continua na tela e passa para `RoutineHubContent` como `onOpen`; cada atalho chama `onOpen(type)`.
- Flutter no CI: Rotina SST 6/6 (320, 390, 768 e 1366 dp; escala de texto 2.0; resumo vazio com os sete contadores e todas as rotas). Minha CIPA 5/5.
- Prints antes e depois, feitos com o Chrome local sobre a prévia offline do ChatGPT: cliente, ADM e grupo em 1366, 768 e 390 px.
  - Os erros de script da prévia (`formatCpfCnpj`, `trainingExpired`) aparecem iguais antes e depois. Eles vêm da prévia offline, que não carrega os patches do servidor.
  - A rolagem horizontal de 2 px a 390 px é a borda do iframe da prévia, igual antes e depois.

## Publicação conferida (deploy 2568218)

- `/api/live` 200 (homologacao) e banco "ready".
- `main.dart.js` servido (8,8 MB) com o mesmo sha256 do manifesto da compilação `4c11456a`.
- `/panel-professional-v15.css` 200, com o bloco V48; `/cliente` 200 e carrega esse CSS; `/minha-cipa` 200.

## Limite do CSS do painel

`feature_sources/panel-professional-v15.css` está com 61.000 bytes. O servidor recusa o CSS acima de 64.000 bytes (`central_neon/original-ui-candidate-v1.mjs`, `professional_css_invalid`). Sobram cerca de 3 KB para as próximas etapas. Passar disso exige compactar regras antigas ou mudar o limite com teste.

## Observações para a próxima etapa do layout

1. No celular, o menu de cima virou duas linhas com rolagem lateral (`grid-auto-flow: column`). A leitura por linha fica 1,3 / 2,4. No Painel do Cliente aparece "Início, Meus relatórios" em cima e "Meu plano de ação, Histórico de atendimento" embaixo.
2. No Painel do Cliente, no celular, o menu de cima ficou mais alto e repete a barra de baixo (Início, Ações, Relatórios, Histórico).

Decisão do Luan (29/12): pedir o ajuste ao ChatGPT. No celular, a ordem de leitura por linha tem de seguir a ordem do menu, e no Painel do Cliente o menu de cima fica em uma linha só. Nada foi alterado na entrega até o ajuste chegar.

Os apps Android e Windows continuam aguardando a aprovação visual da Rotina SST na Web. O ajuste do menu é só do painel no servidor e não muda os apps.

## Ajuste do menu do celular (29/12)

Entrega do ChatGPT: `67607fc9` (trazido sozinho para a branch de trabalho como `bc715284`). O commit anterior da branch dele, `ab28edbc` (formulários), fica para quando for anunciado.

O teste de navegador do ChatGPT (`tools/layout_v1/portal-menu-order-browser.test.cjs`) rodou aqui com o Chrome local e encontrou dois problemas, corrigidos na integração:

1. A Central ADM tem **sete** botões, não seis: Agenda geral também aparece (`central_neon/original-panel-priority-v1.mjs`). Com três por linha, ficam três linhas (3+3+1), todas visíveis e sem rolagem. O teste passou a esperar isso. Quatro por linha deixaria a Agenda geral escondida à direita, sem sinal de rolagem.
2. O teste exigia página sem erro, mas a prévia offline tem dois erros próprios (`formatCpfCnpj`, `trainingExpired`), iguais antes e depois do CSS, porque não carrega os patches do servidor. O teste ignora só esses dois.

Resultado a 390 px: cliente em uma linha com rolagem; ADM em 3+3+1; grupo em duas linhas com rolagem (13 destinos, 7+6). Teste de navegador 1/1, testes Node 579/579. CSS com 62.872 bytes (sobram cerca de 1,1 KB do limite de 64.000).

Para o ChatGPT: no grupo, "Treinamentos e DDS" quebra no meio da palavra por causa de `overflow-wrap:anywhere`; e a prévia offline deveria carregar os patches do servidor para não ter erros próprios.
