# Fotos no R2 na produção: versão por empresa liberada (29/12/2026)

## Por quê

- Hoje, na produção, as fotos das vistorias ficam no banco (`private_media_pilot_v1`, migração 017), com limite de 30 MiB por empresa. O R2 guarda só uma cópia conferida.
- Na homologação, a migração `20261228-r2-primary-internal.sql` grava a foto só no R2 e deixa no banco os dados da foto. Ela e o servidor aceitam apenas a empresa fictícia B. Por isso não pode ir para a produção (`docs/PLANO_PRODUCAO_SST.md`, "Bloqueio especial").

## Decisões do Luan (29/12)

- Liberar por empresa, começando por uma piloto: **Blocos** (confirmar o cadastro na produção antes de liberar).
- Limite de **1 GiB por empresa** e **9 GiB no total** no R2 da produção. O grátis do R2 é 10 GB na conta inteira, contando a homologação (512 MiB).

## Desenho

### Banco: `central_neon/migrations/20261229-r2-primary-companies.sql`

Um arquivo só, gerado por `tools/r2_primary_companies_v1/build.py` a partir de `20261228-r2-primary-internal.sql`, para não haver duas cópias divergentes.

- Funciona nos dois estados: sem a 20261228 (produção) e com ela (homologação). Pode ser aplicado de novo sem mudar nada.
- Cria a coluna `r2_size_bytes` e a regra `private_media_storage_v1` só se ainda não existirem.
- `auditar_sst.r2_primary_companies_v1`: empresas liberadas, com `quota_bytes` (de 1 MiB a 1 GiB), data, quem liberou e observação. Sem acesso pela API.
- `auditar_sst.r2_primary_settings_v1`: uma linha com o limite total (até 9 GiB). Começa em 512 MiB. A produção sobe para 9 GiB no passo de liberação da piloto.
- Homologação: a empresa fictícia B entra na lista com 30 MiB. O comportamento atual da homologação não muda.
- `r2_primary_internal_v1`: a lista libera só a criação de uma foto nova no R2. Repetir um envio já reservado, confirmar a verificação e fotos antigas no banco seguem como hoje. Limites: o da empresa (lista) e o total (configuração). Ordem de travas: trava global, empresa, linha da lista.
- `r2_primary_internal_restore_v1`: sem a empresa fictícia. Só administrador, e funciona mesmo para empresa que saiu da lista, porque é o caminho de volta.
- `r2_primary_enabled_v1(c)`: diz ao servidor se a empresa usa o R2 primário. Responde só para quem tem acesso à empresa.
- As oito funções que a 20261228 redefine entram copiadas sem mudança.

### Volta: `20261229-r2-primary-companies-rollback.sql`

Leva ao estado anterior à 20261228, em qualquer ambiente. Exige que nenhuma foto esteja só no R2: primeiro tirar todas as empresas da lista, depois trazer cada foto de volta ao banco com `r2_primary_internal_restore_v1`. Restaura as oito funções da volta da 20261228 e remove as três funções novas, a coluna, a regra e as duas tabelas. Nunca apaga objetos do R2.

### Servidor

- O envio vai ao R2 primário quando `r2_primary_enabled_v1` diz que a empresa está liberada; senão segue o caminho de hoje.
- O bucket vem do alvo do app (`config.mjs`): `auditar-sst-qa-media` na homologação e `auditar-sst-prod-media` na produção.
- Nova chave `SST_R2_PRIMARY_COMPANIES` para a produção. A chave `SST_R2_PRIMARY_INTERNAL_QA` continua só na homologação.
- A conferência de prontidão passa a exigir as três funções e as duas tabelas sem acesso público.

## Testes

1. Banco local (PostgreSQL 16), nos dois estados de partida: aplicar, aplicar de novo, conferir os limites, a lista, a volta e a reaplicação. Mutantes para cada regra nova.
2. Concorrência com duas sessões: liberar/tirar empresa durante um envio e dois envios no limite.
3. Servidor: testes Node do envio, da escolha do caminho e da prontidão.
4. Homologação: aplicar, conferir hashes e acessos, envio real da empresa fictícia B e de uma empresa fora da lista.
5. Verificador de pré-produção e plano de produção atualizados com os novos hashes.

## Produção (só com autorização do Luan)

1. Inventário e cópia de segurança, como no plano de produção.
2. Aplicar a migração (lista vazia: nada muda).
3. Publicar o servidor com `SST_R2_PRIMARY_COMPANIES=true`.
4. Liberar a piloto: limite total 9 GiB e Blocos com 1 GiB.
5. Acompanhar por alguns dias antes de liberar as outras empresas.

## Feito em 29/12

| Etapa | Resultado |
|---|---|
| Migração e voltas | `6548d6ca`, segurança por linha nas duas tabelas em `5f536985` |
| Testes locais | `run.sh` 26/26 (duas baterias de comportamento, partida de produção e de homologação, reaplicação, travas, as duas voltas); mutantes 15/15; corrida em duas sessões 4/4; mutantes de trava 2/2 |
| Servidor | `af8a99f6` (lista de empresas, bucket do alvo, prontidão própria); testes Node 590/590 |
| Homologação: banco | Promoção aplicada no ramo `br-snowy-lab-besdjf1f`, sem o bloco só de produção (a 20261228 já estava aplicada). Hashes `ea7811b8…`, `583534c3…`, `d125512e…`; dono `neondb_owner`; API executa, público não; tabelas fechadas e com segurança por linha; lista com a empresa fictícia B (30 MiB); total 512 MiB; `original_publication_media_v1` posterior mantida |
| Homologação: conferência viva (revertida) | Empresa listada reserva, repete e verifica; acima de 1 MiB recusa (54000); restauração com bytes errados recusa (23514); fora da lista, foto nova recusada (42501) e a reservada segue |
| Homologação: servidor | Deploy 2568439 (`b4abb94f`): prontidão "ready" com a chave atual, "ready" com a chave por empresa e "blocked" com as duas |

### Incidente corrigido

Entre a promoção no banco (~12:58) e o deploy 2568439 (13:08), a prontidão da homologação ficou "blocked": ela confere um número fixo de tabelas (91) e de funções, e as duas tabelas e a função nova entraram na contagem. Correção em `247a5b8c`: as tabelas e as três funções opcionais do R2 primário ficam fora da contagem nos dois apps. Conferido na homologação: 91 tabelas e 151 funções. Na produção, a mesma regra vale antes e depois da promoção.

### Pendente

- Verificador de pré-produção completo na homologação, como dono (50 linhas).
- Primeiro envio real pela chave por empresa: no piloto da produção, ou na homologação se o Luan quiser trocar a chave lá.
- Passo 4.1 do plano de produção, só com autorização.

## Inventário da produção (29/12, somente leitura, autorizado pelo Luan)

Verificador de pré-produção no ramo de produção `br-solitary-poetry-be269aeb`, em transação `READ ONLY`, sem gravar nada:

- Homologação, para comparação: 50/50 OK (rodado pelo servidor da homologação, também só leitura).
- Produção: 50 linhas, 7 OK e 43 pendentes. Os 7 OK são os papéis do banco (login → API), as duas funções base da CIPA e quatro tabelas base. As 43 pendências são o esperado: nenhuma das 20 migrações foi aplicada lá (31 FALTA, 12 DIFERENTE: funções e a coluna `data` ainda na versão anterior).
- Banco de produção limpo: 0 empresas ativas, 0 fotos no banco, 0 recibos no R2. A Blocos ainda não está cadastrada.

Consequência para o piloto: a Blocos precisa ser cadastrada na produção antes do passo 4.1. Até lá, toda empresa nova segue o caminho de hoje (30 MiB no banco, cópia no R2).
