# Refinamento visual — entrega 02: Rotina SST (app do técnico)

Data: 29/12/2026. Branch `qa/chatgpt-layout`. Entrega anterior: `eb74b0482741831b6de5d87dd2d72a4d279ed3c3`. Candidato isolado, **não publicado nem homologado visualmente**.

## Tela e comportamento

A única tela Flutter afetada é `lib/screens/routine_hub_screen.dart`, aberta a partir da home, da ficha da empresa, da linha do tempo da empresa e da central de inteligência de campo. Os chamadores não são alterados. O resumo conserva os sete contadores, calculados pelo mesmo método da base, e todas as cinco ferramentas conservam os respectivos textos, ícones, cores, tipo e empresa enviados para o destino:

- Agenda SST (`AGENDA`);
- DDS (`DDS`);
- APR / PT (`APR_PT`);
- Acidentes e incidentes (`INCIDENTE`);
- Equipamentos e máquinas (`EQUIPAMENTO`).

Melhorias propostas: largura máxima de 1.120 dp centralizada para evitar cartões muito largos no computador; ferramentas em uma, duas ou três colunas conforme a largura e escala do texto; cartões de resumo em até quatro colunas, sem reticências que escondam os rótulos; descrições maiores e espaçamento coerente com o tema existente; rolagem sempre disponível, inclusive quando os conteúdos cabem no monitor e o usuário quer atualizar. Nenhuma nova dependência nem alteração de cor, logo, fonte, permissões, login, persistência, regras de publicação, documentos técnicos, CIPA, relatórios ou destinos.

A separação da apresentação em `RoutineHubContent` permite verificar o layout com dados fictícios sem abrir banco. `_load`, `_open`, `companyId`, cálculo da base e o indicador de atualização original são mantidos.

## Patch final

`tools/patch_original_layout_v1.py` é novo. Não houve alteração de patches antigos, checkpoint ou workflows. Aplique somente após TODOS os patches existentes do respectivo alvo. Cada âncora tem de casar uma vez; o arquivo de origem e o resultado têm SHA-256 conhecidos. Mudança de conteúdo, duplicação, instalação parcial ou colisão com o teste são recusadas antes da gravação. Reaplicar em uma instalação completa é no-op. O teste gerado faz parte da montagem, não do código de produção.

Checkpoint web usado no teste: SHA-256 `9896df9b62f98258a37cda9934faaa267b7b289b79c374fd1ae618280d19c29a`. Tela original (LF): `2d02a494e4248589630563cfbc21adecc6927a6a985bc0a45212bc52274c60c7`. Tela transformada (LF): `1a001bc25d25d30ddd8f2d5492978b56f0895db5d05854d0007323a668646c11`. O patch aceita diferença CRLF/LF, mas não divergência de conteúdo. Conferi que os nove scripts atuais da montagem Web em `tools/patch_original_*` e os dois scripts Web do checkpoint não citam a tela Rotina SST.

O Claude deve inserir o comando abaixo, **por último**, após `patch_original_minha_cipa_fly_v1.py`, antes da análise/testes e build Web:

```sh
python3 tools/patch_original_layout_v1.py original-app
cd original-app
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test test/auditar_routine_layout_v1_test.dart
```

Para Android usar `python3 tools/patch_original_layout_v1.py "$APP_DIR"`; para Windows usar `python tools/patch_original_layout_v1.py "$env:APP_DIR"` e conferir `$LASTEXITCODE`, exatamente depois do último patch da Minha CIPA (staff-only). Rodar o mesmo teste Flutter nas cópias nativas. A composição nativa é uma montagem histórica diferente; **não** se presume que os hashes coincidem sem conferência. Se o patch recusar, comparar a fonte montada e revisar as âncoras na branch isolada; não desativar as checagens.

## Resultados executados (sem Actions)

```sh
python3 tools/layout_v1/test_patch_original_layout_v1.py /caminho/source-checkpoint.zip -v
node --test central_neon/original-ui-candidate-v1.test.mjs \
  fly_sst_prod/original-panel-runtime.test.mjs \
  fly_sst_prod/original-panel-actions.test.mjs \
  tools/layout_v1/portal-navigation.test.mjs
```

- 9/9 testes Python: checkpoint exato, somente arquivos previstos, funções de estado e rotas preservadas, reaplicação, CRLF, rejeição de alterações/duplicatas, arquivo faltante, instalação parcial e colisão de teste.
- Aplicação adicional em cópia de uma montagem Web local anterior (316 arquivos): somente a tela foi alterada e o teste criado, zero arquivos removidos; segunda aplicação byte a byte idêntica.
- 55/55 Node (regressão dos painéis da entrega 01).
- 6 testes Flutter **preparados, não executados**: 320, 390, 768 e 1366 dp, texto com escala 2, resumo vazio, 7 contadores, disposição de colunas, cinco callbacks, área de toque, ausência de exceções de layout. Flutter/Dart não estão instalados aqui.
- Não se fez build, deploy, Actions, escrita no banco, alteração na produção nem alteração na Minha CIPA.

## Prints e aceite visual — obrigatórios antes de integrar

Não há capturas de tela verificadas nesta entrega: o ambiente não dispõe de Flutter para renderizar o app e o navegador remoto não permite abrir arquivos locais. Não apresentar simulação como print verdadeiro.

Na cópia local do Claude, conservar duas montagens da mesma base e com o mesmo tema: **antes** sem V1 de layout, **depois** com o patch final. Abrir Rotina SST com a mesma empresa e registros fictícios (ou mesmo estado vazio), em 390×844, 768×1024 e 1366×850. Tirar prints antes/depois, preferencialmente de toda a área visível no mesmo tamanho, com zoom/escala idênticos. Confirmar que:
1. Os 7 contadores e os 5 destinos aparecem, sem corte, tanto na Web quanto no Android/Windows.
2. Os rótulos de resumo ficam completos, inclusive com fonte ampliada.
3. Cada ferramenta abre a mesma tela e a mesma empresa de antes; retornar e atualizar continua correto.
4. Sem rolagem horizontal, sobreposição ou overflow; no monitor largo a tela mantém o limite de largura e as colunas.
5. Usar teclado para navegar/acionar os itens no desktop; checar toque no móvel.
6. Capturar e comparar também quando o tamanho da fonte estiver ampliado.

Rollback: não aplicar este novo patch ou reverter o commit da entrega e recompor a cópia local. Nunca editar o checkpoint ou alterar condições das migrações. Próximo trabalho separado: formulários; qualquer edição de home ou área alterada por Claude requer coordenação prévia.
