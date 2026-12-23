# Revisão do PR #115 e homologação no Fly — 23/12/2026

Branch deste registro: `qa/sst-fly-homologacao-20261223`, criada sobre o PR #115
(`70bace2`). Nada foi publicado, migrado ou alterado em produção. Nenhum push foi
feito em `integration/sst-fly-producao-20261222`, que é a branch ligada ao app
de produção no Fly.

## 1. Revisão do PR #115

Revisado: os 2 commits do PR (`c71600c`, `70bace2`) e a base de publicação
textual (`f927077`, 20 commits sobre `4e6785e`): migrações, rota de
compartilhamento, servidor, patches da Web original e testes.

### Evidências

| Verificação | Resultado |
|---|---|
| CI 51368177609 — publicação textual, compilação e navegador (`f927077`) | aprovado |
| CI 51378219603 — API e PostgreSQL descartável (`c71600c`) | aprovado |
| CI 51379013559 — UI de foto e PDF (`70bace2`; no PR constava "em execução") | aprovado |
| Local, sem Actions: 17 arquivos de teste Node do PR | 89/89 |
| Local, PostgreSQL 16 descartável: suítes finalizada, projeção e mídia | 3/3 |

R2, identidade e central são simulados nesses testes. Ainda não houve teste
com Neon, R2 e contas reais (ver parte 2).

### Achados

Importantes (resolver antes da produção):

1. **Cota de arquivos.** Fotos, assinaturas e PDFs das vistorias ficam no Neon
   (`private_media_pilot_v1`, coluna bytea), com cota de 30 MiB por empresa; os
   recibos R2 têm a mesma cota por empresa e 512 MiB no total; cada branch Neon
   tem limite de 1 GiB. Com até 3 MiB por arquivo, uma empresa esgota a cota em
   poucas vistorias. Proposta: R2 como armazenamento principal e Neon só com
   metadados e recibos, com cotas revistas. É o ponto central do item 4 do
   roteiro (limite de 3 MB sem expor o armazenamento).
2. **PDF repetido.** Cada PDF gerado de novo recebe outro identificador (derivado
   do conteúdo) e vira outro compartilhamento. Sem lista e sem retirada na
   interface, o cliente acumula versões e a cota é consumida. Fazer: lista dos
   arquivos compartilhados, retirada pela interface (a API já existe) e opção
   de substituir o PDF anterior.
3. **Retorno.** A migração substitui o corpo de `publish_synced_inspection`, uma
   função existente. Não há script de retorno; preparar antes de aplicar em
   produção.
4. **Publicação manual e única.** Depois de publicada, a vistoria não pode ser
   atualizada (`inspection already published`). A publicação automática do item
   3 do roteiro ainda não existe e precisa de regra para atualizar sem
   sobrescrever ações já concluídas pelo cliente.

Menores:

5. Ao atingir 100 arquivos numa vistoria, a mensagem exibida é "fotografia ainda
   não confirmada" (o erro 23514 é genérico).
6. `20261223-publication-media-share.sql` não está numa transação. Falha parcial
   deixa a função sem permissão; o servidor bloqueia (seguro), mas exige
   reaplicar.
7. Defesa extra: conferir também que o checksum da linha em
   `private_media_pilot_v1` é igual ao hash verificado no R2.
8. Só fotos tiradas na Web podem ser compartilhadas; as do Android e do Windows
   dependem do item 6 do roteiro.

Conclusão: o código é consistente, fechado por padrão e isola empresas e
papéis. Apto para a homologação real; não para produção antes dos itens 1 a 4.

## 2. Homologação no Fly

### Situação encontrada

- O app `auditar-sst-qa` existe e responde como homologação, mas roda o servidor
  antigo de diagnóstico, sem API.
- O servidor definitivo (`fly_sst_prod`) e a Web original estavam fixados apenas
  em produção: app, origem, branch Neon, Neon Auth, época e bucket. Por isso a
  "homologação" das evidências acima foi feita em CI com central sintética.
- Já existiam para homologação: a branch Neon
  `sst-clean-schema-verification-20261222`, cujo Neon Auth confia em
  `https://auditar-sst-qa.fly.dev`, e o bucket R2 `auditar-sst-qa-media`.

### O que esta branch prepara

- **Servidor:** dois alvos fixos em `fly_sst_prod/config.mjs`. O de homologação
  só é usado dentro do app `auditar-sst-qa`; fora do Fly e em produção nada
  muda. Cada alvo recusa a configuração, o banco e o bucket do outro.
- **Armazenamento:** ponte R2 própria da homologação
  (`createFlyHomologationCloudflareMediaBridges`, bucket `auditar-sst-qa-media`),
  com segredos de nomes diferentes dos de produção.
- **Configuração Fly:** `fly_sst_prod/fly.homologacao.toml`, com publicação e
  compartilhamento de mídia ligados, primeiro acesso e cadastro Web desligados.
- **Web original:** `tools/patch_original_web_target_v1.py`, aplicado por último.
  Mesma build de produção, fixada em `https://auditar-sst-qa.fly.dev` e na época
  `sst-homologacao-fly-20261223` quando compilada com
  `SST_NEON_WEB_TARGET=homologacao`; o padrão continua produção. A cadeia de
  patches foi reproduzida aqui e os hashes conferidos. Teste Dart incluído.
- **Empacotador:** `--target homologacao` com identidade própria; um pacote de
  homologação é recusado como produção e vice-versa.
- **Workflow** `prepare-sst-fly-homologacao.yml`: só roda com push na branch
  `qa/sst-fly-homologacao-build-20261223`. Compila e testa as duas variantes,
  empacota, testa a imagem e cria `release/sst-fly-homologacao` (somente avanço).
- **Verificação do R2:** `fly_sst_prod/verify-r2.mjs`, para rodar uma vez na
  máquina e criar o marcador de diagnóstico do bucket.

Testes locais: 96/96 Node (89 do PR e 7 novos), 79/79 da lista da imagem e
autoteste do empacotador. A compilação Flutter só roda no workflow (pub.dev não
é acessível neste ambiente).

### Passos do responsável (uma vez)

1. No painel do Fly, app `auditar-sst-qa`: ligar à branch
   `release/sst-fly-homologacao`, do mesmo modo que a produção está ligada, ou
   publicar com `fly deploy` a partir dela.
2. Segredos do app `auditar-sst-qa` (no painel do Fly ou `fly secrets set`):
   - `SST_DATABASE_URL`: conexão do papel `auditar_sst_native_login` na branch
     `sst-clean-schema-verification-20261222` (host
     `ep-round-credit-bei9u7i6-pooler.c-9.us-east-2.aws.neon.tech`, banco
     `neondb`). Gerar antes uma senha nova para esse papel nessa branch: a branch
     copiou as senhas da produção quando foi criada.
   - `SST_LOGIN_LIMIT_SECRET`: texto aleatório com 32 ou mais caracteres.
   - `SST_R2_QA_MEDIA_ACCESS_KEY_ID` e `SST_R2_QA_MEDIA_TOKEN`: token R2 com
     leitura e escrita apenas no bucket `auditar-sst-qa-media`.
3. Depois da primeira publicação:
   `fly ssh console -a auditar-sst-qa -C "node fly_sst_prod/verify-r2.mjs"`.

Nenhum segredo deve ser colado no chat nem gravado no repositório.

### Passos que dependem de aprovação

1. Rodar o workflow uma vez (estimativa de 10 a 15 minutos de Actions; as
   builds equivalentes do PR levaram cerca de 7 minutos). O checkpoint da
   fonte original (artefato 17621877070) expira em 30/12/2026.
2. Aplicar na branch de verificação, nunca na produção, as migrações do PR #115:
   `20261223-publication-finalized-guard.sql`,
   `20261223-publication-source-projection.sql` e
   `20261223-publication-media-share.sql`.
3. Criar duas empresas fictícias com ADM, técnico e cliente.
4. Validar pela interface original: login, vistoria, fotos, assinaturas, PDF,
   publicação, compartilhamento seletivo, Painel do Cliente e isolamento.

## 3. Outros pontos observados

- A branch Neon `production` não está protegida.
- O app de produção publica a partir de `integration/sst-fly-producao-20261222`:
  qualquer push nela pode publicar produção.
- Itens 3 a 10 do roteiro seguem abertos; os achados 1 a 4 acima alimentam os
  itens 3, 4, 9 e 10.

## 4. Execução autorizada em 23/12/2026

### Migrações na branch de verificação (não na produção)

Branch Neon `sst-clean-schema-verification-20261222` (`br-snowy-lab-besdjf1f`),
numa única transação:

- Antes: conferido que `publish_synced_inspection` era a versão da instalação
  limpa (md5 de `pg_get_functiondef` `b722ab085e5c067a3964f7df6945d279`), que as
  funções novas não existiam e que havia 151 funções.
- Aplicado o estado final das três migrações. A versão intermediária da guarda
  de `publish_synced_inspection` não foi gravada porque a migração de projeção a
  substitui em seguida; o resultado é o mesmo de aplicar os três arquivos em
  ordem (conferido localmente).
- Depois, ainda na transação: corpo de cada função idêntico ao dos arquivos
  revisados (md5 do corpo), dono `neondb_owner`, `search_path` fixo, `SECURITY
  DEFINER`, execução só pelo papel da API, tabela de links fechada, 154 funções.
  A verificação do servidor continua vendo 151 funções.
- Dados inalterados: 3 empresas e 4 vistorias publicadas, todas fictícias.

### Retorno

`central_neon/migrations/20261223-publication-rollback.sql`, gerado da
definição anterior exata. Testado localmente na instalação limpa real
(PostgreSQL 16): migrar → retornar (149 funções, md5 original, permissões
mantidas) → migrar de novo. Antes de usar em produção, conferir o md5 dela.

### Compilação da homologação

- Execução 51407772956: compilação e testes aprovados; o envio final foi
  recusado pelo GitHub, porque criar a branch de publicação a partir do
  workflow exige uma permissão que o token do Actions não tem.
- Correção: a branch `release/sst-fly-homologacao` foi criada por mim no commit
  de compilação `c24197c`, cujo `fly.toml` já aponta para o app de homologação.
  O workflow só avança essa branch.
- Execução 51409073859, aprovada:
  - checkpoint da fonte conferido; todos os patches aplicados, inclusive o de
    alvo;
  - testes Dart: 8, mais 3 no alvo de produção e 3 no alvo de homologação;
  - Web compilada para `https://auditar-sst-qa.fly.dev` e época
    `sst-homologacao-fly-20261223`; pacote verificado (46 arquivos);
  - imagem do servidor: 79/79 testes, Web de homologação carregada pelo alvo
    de homologação e recusada pelo alvo de produção.
- `release/sst-fly-homologacao` em `c5f5c5e`: só `fly.toml`,
  `fly_sst_prod/technician-web` e o manifesto mudam em relação a `c24197c`.

Falta, para publicar: os passos do responsável da parte 2 (ligar o app
`auditar-sst-qa` a essa branch e cadastrar os segredos).
