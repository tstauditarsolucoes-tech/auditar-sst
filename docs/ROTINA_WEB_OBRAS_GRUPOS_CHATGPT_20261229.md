# Rotina SST Web e sincronizações do técnico — 29/12/2026

Base: `qa/sst-fly-painel-completo-20261225` / `67deb8daedf0ff3bbf4eb225d758d416fe02b85e`.
Branch de entrega: `qa/chatgpt-rotina-obras-grupos-20261229`.
Escopo: desenvolvimento e testes com fixtures, sem publicação, GitHub Actions, banco remoto, dados de clientes ou mudança na branch de integração.

## 1. Rotina SST

- `tools/patch_original_layout_v1.py` produz `lib/screens/routine_hub_screen.dart` com o padrão web (com `kIsWeb`, injetável nos testes).
- Apenas na Web: DDS com assinaturas, APR/PT e equipamentos/máquinas ficam no cartão inicialmente recolhido **Ferramentas de campo**, com “Em campo, use o app Android”. A UI mantém agenda e acidentes/incidentes visíveis, e os sete contadores (agenda, ações, treinamentos, NCs e verificação de equipamentos) intactos. As rotas e os callbacks são os mesmos.
- Android/Windows: os cinco atalhos conservam a sequência e a disposição responsiva anterior; não há cartão adicional. Não foram gerados nem publicados binários.
- O patch gera `test/auditar_routine_layout_v1_test.dart` com cinco tamanhos/escalas nativos, estado vazio e três cenários Web (320, 390 com escala 2, 1366). Confere recolher/expandir, navegação e ausência de overflow, quando executado no Flutter.

## 2. Decisão técnica: organização do app ≠ autorização do painel

`business_groups` e `business_units` sustentam a hierarquia consumida pelo painel de grupos/diretoria; `central_neon/migrations/20261229-original-director-access.sql` utiliza seus vínculos para autorização. O agrupamento/contagem do painel usa essa hierarquia (ver `fly_sst_prod/original-panel-groups.mjs`). O contrato `feature_sources/CompanyGroupsSync_v1.gs` não administra hierarquia nem permissões: guarda nome de grupo textual, tipo, apelido e revisão por ID de empresa; favoritos são locais.

**Decisão:** armazenamento próprio `auditar_sst.technician_company_groups_v1`, por empresa, sem escrita em `business_groups`/`business_units`, sem criação de grupo de diretoria ou alteração do painel. Não há sincronização cruzada com a hierarquia do painel. Qualquer unificação futura deve ser decidida/validada separadamente pelo Luan, pois alteraria a semântica e poderia afetar o controle de acesso.

## 3. Contratos e segurança

| Ação HTTP POST em /api/v1/technician/legacy/ | Função SQL | Estado |
|---|---|---|
| worksite_followup_sync_v1 | technician_worksite_followup_v1(text,jsonb) | versionado por empresa; read/default ou save |
| company_groups_sync_v1 | technician_company_groups_v1(jsonb) | lote atômico versionado por empresa; leitura com changes=[] ou ausente |

- Ambas verificam sessão assinada, identidade ativa, papel legado admin/tecnico e `staff_access(actor, company)`; empresa é resolvida exclusivamente por `companies.legacy_id` ativo e inequívoco. O ator gravado vem de `actor_id()`, não da carga enviada; a obra devolve o ID legado do autor. A organização devolve somente os campos do contrato e empresas no escopo.
- Tabelas privadas, RLS habilitada, sem privilégios diretos para API/PUBLIC; funções SECURITY DEFINER com search_path fixo, EXECUTE somente para o papel API (além do proprietário).
- Obra: registro vazio retorna versão zero e record null; gravação com revisão correta incrementa, conflito WORKSITE_CONFLICT devolve estado corrente sem sobrescrever. Fases/situações e tipos do diário do GS; progresso inteiro 0–100; diário até 80 registros, nota 1–800 caracteres, datas válidas, limites de texto, campos desconhecidos descartados. A validação evita coerções de tipos do GS (o cliente Dart já envia tipos corretos). O teto de 84.000 caracteres considera a representação JSONB PostgreSQL, que inclui espaços e pode ser ligeiramente mais conservadora que JSON.stringify; HTTP até 300.000 bytes.
- Grupos: até 250 empresas por lote, tipo permitido, grupo normalizado (80 caracteres, sem '*'), apelido até 120, versões inteiras não negativas e duplicidades recusadas. Validação completa e locks em ordem de UUID antes de escrever; revisão divergente causa GROUP_CONFLICT e retorna somente itens autorizados, sem escrita parcial. Limpar o grupo mantém a linha versionada. HTTP até 512.000 bytes. Revisão limitada a inteiro seguro do JavaScript.
- Ambas usam lock de linha da empresa, inclusive na primeira gravação; checam acesso antes e após locks. Recusas SQL e do runtime das novas ações usam JSON {ok:false,code,message} em português. Erros pré-processados no adaptador também usam o envelope nas novas rotas (sem mudar ações antigas).
- Runtime ACTIONS e allowlist Dart incluem as novas ações; limites de agenda/tratativas não mudaram. O patch de cliente usa a origem da sessão assinada na Central nova, mantendo o endereço antigo fora de neonOriginalQa. Tokens antigos são removidos antes do envio. Estado e conflitos permanecem na UI antiga.
- As duas tabelas e assinaturas novas são opcionais nos quatro totais fixos de `fly_sst_prod/server.mjs`. As duas verificações adicionais aceitam ausência integral de cada módulo ou presença completa, privada e protegida, mas bloqueiam estado parcial/inseguro. Gate existente continua restrito à homologação.

## 4. Migrações e volta

Arquivos em `central_neon/migrations/`:
- 20261229-technician-worksite-followup.sql / 20261229-technician-worksite-followup-rollback.sql
- 20261229-technician-company-groups.sql / 20261229-technician-company-groups-rollback.sql

Somente para revisão futura: depois de validar em PostgreSQL local e Flutter, a cadeia de homologação poderá aplicar ambas as migrações antes de liberar o runtime/cliente, com a autorização do Luan. A volta remove a função/tabela somente se vazia; se houver registros, aborta a transação para preservar histórico (exportação e plano de preservação devem preceder qualquer remoção). A volta é repetível quando não há registros. Nenhum SQL foi aplicado em ambiente remoto. Não foi feita importação/migração de registros antigos.

## 5. Verificação local

Executados com sucesso:
- `node --test fly_sst_prod/server.test.mjs fly_sst_prod/stage-http.test.mjs fly_sst_prod/technician-legacy-runtime.test.mjs` — **45/45**; mocks e HTTP local, autenticação sintética, limites, envelope de refusas, conflito, allowlist e prontidão; nenhum banco remoto.
- `python tools/layout_v1/test_patch_original_layout_v1.py SOURCE-CHECKPOINT.zip -v` — **9/9**, incluindo hash/reaplicação/âncoras e diferenças esperadas.
- `python tools/technician_legacy_fly_v1/test_worksite_groups_patch.py SOURCE-CHECKPOINT.zip -v` — **1/1**, aplica as novas âncoras aos dois arquivos Dart originais e confere que o endpoint antigo permanece.
- `python tools/technician_shared_sync_v1/mutants.py --anchors-only` — **13/13 âncoras de mutação**, não equivale a mutantes mortos em banco.
- SHA256 do ZIP fonte usado: `9896df9b62f98258a37cda9934faaa267b7b289b79c374fd1ae618280d19c29a`.

Pendentes de execução por ausência de PostgreSQL local (initdb/pg_ctl/psql) e Flutter/Dart no ambiente:
- `tools/technician_shared_sync_v1/run.sh worksite` e `tools/technician_shared_sync_v1/run.sh groups` — tentados, saída 77 (initdb indisponível). Usam as fixtures da agenda, inicializam um cluster descartável local, Unix socket privado, sem TCP; verificam grants/RLS, IDs, limites, escopo, versão, conflitos, atomicidade e volta protegida contra remoção com dados.
- `python tools/technician_shared_sync_v1/mutants.py` — executar em máquina com PostgreSQL (só conta uma mutação como morta quando um check comportamental falha, não falha de setup). Validação contábil de readiness foi mockada; a execução SQL real, concorrência e compatibilidade efetiva com o schema real continuam não homologadas.
- Na árvore Flutter preparada pela cadeia original: `flutter test test/auditar_routine_layout_v1_test.dart test/sst_technician_legacy_fly_v1_test.dart`. O teste Flutter foi preparado, não executado. Revisar também comportamento Web com login fictício em homologação futura autorizada.

Não promover nem considerar concluída a homologação integral antes de executar os testes pendentes. Não houve deploy, alteração de dados reais, merge ou disparo manual de Actions.
