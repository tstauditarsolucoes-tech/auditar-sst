# Refinamento visual — entrega 03: plano de ação e formulários de checklist

Data: 29/12/2026. Branch `qa/chatgpt-layout`; base `fd09964f01e7b91238a9dfd5775cd4e03657acd2` (entrega 02, já presente na branch de integração do Claude quando conferida). **Candidato para revisão visual: não publicado e não homologado em Flutter neste ambiente.**

## Escopo e telas

### Novo plano de ação (a partir de uma não conformidade)

Tela `lib/screens/create_action_screen.dart`.

- Limite centralizado de 760 dp para o formulário e cartão de identificação da não conformidade.
- Campos agrupados em cartão com espaçamento uniforme; prioridade e prazo lado a lado quando há largura suficiente, em coluna única em telas estreitas ou com fonte ampliada.
- Botão existente de salvar destacado na largura do conteúdo, sem mudar o texto nem o bloqueio enquanto salva.
- Preservados todos os campos, respectivos controllers, classificação inicial, escolha de data, validação de ação vazia, criação com status Pendente e chamadas de gravação/sincronização. O método de gravação não foi editado.

### Nova pergunta, editar pergunta e adicionar várias perguntas

Tela `lib/screens/checklist_items_screen.dart`.

- Diálogos com largura útil limitada a 540 dp, margens adaptáveis ao celular e conteúdo rolável.
- Pergunta ou campo de múltiplas linhas em largura inteira; Categoria e NR / Referência em duas colunas quando cabem. Prioridade e controle de pergunta ativa preservados.
- Campos, rótulos, exemplos, seleção de prioridade, autofocus, valores iniciais, confirmação, cancelamento, checagem de campo vazio, inclusão em lote de até 100 perguntas, ordem, ativação/desativação, exclusão e duplicação permanecem como antes. A lista de perguntas não mudou. Não se alteraram as respostas nem o formulário de execução da vistoria.

O visual usa o tema existente e o widget original `ResponsiveWrap`. Sem mudança de identidade, textos funcionais, permissões, banco, rede, publicação, Minha CIPA ou outras telas. Não alteramos `home_screen.dart`, `new_inspection_screen.dart`, `checklist_screen.dart`, nem os módulos de documentos/relatórios.

## Montagem

A entrada continua sendo o mesmo patch final `tools/patch_original_layout_v1.py`. Nenhum outro patch, checkpoint ou workflow mudou. Os anchors novos ficam em `tools/layout_v1/form_layout_anchors.py`, importado pelo patch final; os dois arquivos `*.dart.txt` contêm testes apresentados ao Flutter. Trazer os arquivos juntos.

O patch verifica previamente os três alvos e os três testes gerados (Rotina SST da entrega 02 + os dois formulários). Aceita:
- uma montagem limpa com as três telas originais;
- montagem que já tem a entrega 02 integral, preservando-a byte a byte e aplicando só esta entrega;
- montagem já integralmente atualizada como no-op.

Recusa antes de escrever, se existir divergência de fontes, âncora fora do esperado, teste colidindo, alteração ou instalação parcial. Os hashes abaixo correspondem ao TEXTO LF (a leitura normaliza CRLF). O SHA do checkpoint utilizado é `9896df9b62f98258a37cda9934faaa267b7b289b79c374fd1ae618280d19c29a`.

| Tela | SHA-256 original | SHA-256 após patch |
|---|---|---|
| Rotina SST | `2d02a494e4248589630563cfbc21adecc6927a6a985bc0a45212bc52274c60c7` | `1a001bc25d25d30ddd8f2d5492978b56f0895db5d05854d0007323a668646c11` |
| Plano de ação | `f0164c1e8d8128df4506ebc2eff10b3c5cd9d54945b33de46168a4660f1a7e6e` | `4ae2fbd131225b002b0b58ef19acb2207710da72477bf73a0fded84dafecad1d` |
| Checklist (editor) | `6cf5c64d940cedbad5355b87236a3ca24e9728d9d25662a54a3afe44a1eb2583` | `95da69ee6ef6b74223a97d746c2f3217f15844b16c576433b37ada0e6aadbe61` |

A montagem Web atual da branch principal de homologação já chama o patch final depois dos demais. Os nove patches anteriores da Web foram conferidos na branch do Claude e os dois do checkpoint foram conferidos localmente: nenhum contém referência a essas duas telas. Nas montagens nativas históricas, conferir os hashes antes de aplicar; não forçar se houver divergência.

Após TODOS os patches existentes, no ambiente local do Claude:

```sh
python3 tools/patch_original_layout_v1.py original-app
cd original-app
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test test/auditar_routine_layout_v1_test.dart \
  test/auditar_action_layout_v1_test.dart \
  test/auditar_checklist_form_layout_v1_test.dart
```

O workflow atual já chama o teste da Rotina SST; acrescentar os dois testes de formulários quando Claude revisar e compilar. Para Android e Windows, executar o patch final na cópia montada com `$APP_DIR` / `$env:APP_DIR` respectivamente; nenhuma alteração de workflow foi feita por ChatGPT.

## Testes locais executados

```sh
python3 tools/layout_v1/test_patch_original_layout_v1.py /caminho/source-checkpoint.zip -v
node --test central_neon/original-ui-candidate-v1.test.mjs \
  fly_sst_prod/original-panel-runtime.test.mjs \
  fly_sst_prod/original-panel-actions.test.mjs \
  tools/layout_v1/portal-navigation.test.mjs
```

- **16/16 Python**: origem exata, âncoras, reaplicação sem alterações, atualização da entrega anterior, proteção contra instalação parcial; comparação do conteúdo não visual do plano, do salvamento/validação e dos métodos e ações do editor de checklist.
- **55/55 Node**: regressão dos painéis.
- Montagem Web local anterior de 316 arquivos: patch em cópia limpa alterou somente as três telas e criou os três testes; sem remoções. Em outra cópia, apliquei o patch REAL da entrega 02 e depois este: somente dois formulários e seus dois testes mudaram; o conjunto final bate byte a byte com a aplicação limpa. Segunda execução não modificou nada.
- 15 novos testes Flutter de apresentação preparados (5 de plano inicial e 10 do checklist nos modos individual e lote, incluindo 320/390/768/1366 dp e escala de texto 2). Os seis anteriores da Rotina SST foram mantidos. **Nenhum destes testes Flutter foi executado por mim nesta entrega**: SDK indisponível aqui. Os testes não substituem o teste de persistência real, que depende da montagem QA.

## Antes/depois e aceite visual — pendentes

Não há prints verificados desta entrega, pois não foi possível renderizar Flutter no ambiente local. Não usar imagens fictícias em seu lugar. Claude deve capturar em duas cópias da mesma montagem: uma com o patch da entrega 02 e outra com esta versão. Usar a mesma empresa/NC/checklist exclusivos de homologação, mesmo zoom/escala, sem dados reais. Capturar nas larguras 390×844, 768×1024, 1366×850 (também 320 e escala de fonte 2).

- Plano de ação: capturar aberto e preenchido, selecionar prioridade e prazo e salvar; confirmar ação vinculada exatamente à NC, responsável/local, prazo e status. Campo obrigatório vazio continua recusado; botão não duplica durante o salvamento.
- Nova pergunta: captura com campos, prioridade e controle ativo; salvar, cancelar, editar e verificar dados e posição preservados.
- Adicionar várias: captura com texto em várias linhas; confirmar o mesmo comportamento de inclusão/validação, limite de 100 e manter a ordem e a categoria/NR/prioridade.
- No celular, conferir teclado e rolagem até o último campo e botões; no desktop, a ordem pelo teclado, campos completos e largura centralizada; fonte ampliada sem sobreposição/overflow.
- Conferir captura depois de voltar à lista, sem mudança na lista em si. Não integrar antes da revisão visual e teste de Flutter. Próxima área: execução de vistoria/checklist, coordenando previamente qualquer arquivo já presente em patches do Claude.

Rollback: voltar ao commit da entrega 02 e recompor a cópia local. Sem migração, banco, configuração, produção, build ou publicação pelo ChatGPT.
