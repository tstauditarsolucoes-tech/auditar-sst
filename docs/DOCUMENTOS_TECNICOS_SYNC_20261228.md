# Documentos técnicos entre os aparelhos do técnico (homologação, 28/12/2026)

## O que muda para o técnico

APR, PT, AR, PET NR-33, relatórios de campo (NR-10, NR-12, NR-18, NR-35 e
investigação de acidente), as assinaturas desenhadas e o plano de atividade
passam a acompanhar a conta do técnico entre a Web, o Android e o Windows:

- Rascunho começado num aparelho continua no outro, ao abrir a mesma tela.
- Documento arquivado num aparelho aparece no histórico dos outros.
- Fotos e assinaturas vão junto (R2 privado), sem duplicar envios.
- Nada é publicado para o cliente; outro técnico não vê os documentos.

Regras de segurança dos dados:

- A cópia local continua sendo a fonte das telas. A sincronização só grava nas
  chaves locais **antes de a tela abrir**; nunca enquanto o técnico edita.
- Conflito (o mesmo rascunho editado em dois aparelhos): vale a edição mais
  recente. A versão substituída fica guardada — na Central
  (`previous_value`) ou no aparelho (`sst_doc_sync_backup_v1`).
- Documento arquivado é imutável na Central.
- Sem rede, o aparelho trabalha com o que tem e envia depois.

## Central (Neon, ramo de homologação `br-snowy-lab-besdjf1f`)

- Migração `central_neon/migrations/20261228-technical-documents.sql`
  (reversão: `...-rollback.sql`, que apaga os documentos sincronizados).
- Tabelas privadas `technical_documents_v1` e `technical_document_media_v1`;
  função `technical_document_v1(text,uuid,jsonb)` SECURITY DEFINER, só o papel
  da API executa. Modos: `pull`, `push`, `media_register`, `media_read`.
- Escopo: técnico verificado (ou ADM) com acesso à empresa; o documento precisa
  citar a mesma empresa (id legado ou central) e, quando cita usuário, o próprio
  técnico. Referências de mídia só valem se já registradas pelo mesmo técnico.
- Limites: 400 kB por documento, 20 por envio (950 kB), 5000 documentos e 3000
  imagens (2 GiB) por técnico e empresa; imagens até 1,4 MB (as respostas do
  app têm no máximo 2 MB); páginas de leitura de 900 kB.
- Aplicada em 28/12/2026 depois do servidor; md5 da função
  `ed39bbc81f31b6c4fbbe8a4201d398ec` (igual ao testado localmente).

## Servidor do Fly (`auditar-sst-qa`)

- `fly_sst_prod/technical-documents-runtime.mjs`, ligado só com
  `SST_TECH_DOCUMENTS_QA=true` (e o estágio de mídia). Rotas fechadas:
  - `GET /api/v1/technical-documents/companies/:c/entries?since=N[&limit=L]`
  - `POST .../entries` `{entries:[{key,baseRevision,editedAt,value}]}`
  - `POST .../media` `{sha256,mime,base64}` (grava no R2, depois registra)
  - `GET .../media/:sha256` (lê do R2 e confere o hash)
- Chave no R2: `companies/<empresa>/technical-documents/<técnico>/<sha256>.(png|jpg)`.
- Prontidão: aceita os objetos ausentes, ou presentes com permissões privadas.
- Publicado: deploy 2563804 (commit `72a80b1a`), saúde 200, banco e R2 `ready`.
- Web com a sincronização: run 52367648528 (build `28272456`, 9 testes do
  motor), release `8382d51e`, deploy 2563885. `main.dart.js` servido confere
  com o manifesto e contém o cliente dos documentos técnicos.

## App original (patch `tools/patch_original_technical_documents_sync_v1.py`)

- Motor `sst_document_sync_v1.dart` e ligação `sst_document_sync_app_v1.dart`.
- `AppDatabase.setSetting` avisa o motor depois de gravar; envio 3 s depois.
- Sincroniza antes de abrir: editor de APR/PT/AR, PET, guia de atividade e
  relatório de campo de cada tipo.
- Textos corrigidos: o arquivamento de visita e o painel de assinatura diziam
  que nada saía do aparelho.
- Inerte sem `--dart-define=SST_TECH_DOCUMENTS_SYNC=true` e sem sessão da Central.
- Web: imagens no armazenamento do navegador do relatório Web (cota de 30 MiB
  por empresa). Android/Windows: arquivos na pasta privada dos relatórios.

## Evidências

- SQL (Postgres 16 local): checks de acesso, escopo, conflitos, imutabilidade,
  mídia, paginação, texto exato; migração → reversão → reaplicação; 5 mutantes
  mortos.
- Servidor: 209/209 testes da imagem.
- App: run 52365913549 — análise sem erros (Web e nativo), 34 testes (Web) e
  9 (nativo) passando.
- Integração no Fly QA com a conta fictícia `fixture-technician` (empresa
  `TESTE ISOLADO - A`): upload e download no R2, deduplicação, envio e leitura
  com texto exato, conflito, mídia não registrada e outra empresa recusadas.

## Pendências

- Homologar pelo técnico: abrir uma APR no celular, continuar no PC, arquivar
  uma visita com foto e conferir no outro aparelho.
- Android e Windows: compilação nativa de homologação apontando para o Fly QA
  (`.github/workflows/build-sst-native-fly-qa.yml`, ramo
  `qa/sst-native-fly-20261228`, pacote `br.com.auditar.auditar_sst.flyqa`, ao
  lado dos apps instalados). Run 52370019314 em andamento.
