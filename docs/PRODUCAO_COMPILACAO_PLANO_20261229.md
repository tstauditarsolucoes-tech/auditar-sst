# Compilação de produção sem liberar: levantamento e plano (29/12/2026)

Decisão do Luan (29/12): **preparar sem liberar**. Montar a compilação de produção (Web, Android com a assinatura atual, Windows), deixar pronta e conferida, sem trocar nada para os usuários.

## O que já existe

- **Web de homologação:** `.github/workflows/prepare-sst-fly-homologacao.yml` gera a release `release/sst-fly-homologacao`, que o servidor Fly de homologação publica.
- **Apps de homologação:** `.github/workflows/build-sst-native-fly-qa.yml`.
  - Assina com a chave de produção (segredos `AUDITAR_ANDROID_KEYSTORE_B64`, `AUDITAR_ANDROID_KEY_ALIAS`, `AUDITAR_ANDROID_KEY_PASSWORD`, `AUDITAR_ANDROID_STORE_PASSWORD`, conferida por `AUDITAR_ANDROID_SIGNER_SHA256`).
  - Isola a identidade: `br.com.auditar.auditar_sst.homolog` vira `br.com.auditar.auditar_sst.flyqa`, rótulo "Auditar SST Fly QA", versão 3.29.203.
- **Fonte:** `source-checkpoint.zip` (artefato 17621877070), com identidade `br.com.auditar.auditar_sst.homolog` e rótulo "Auditar SST Teste".
- **Defines de homologação:** `SST_NEON_ORIGINAL_QA=true`, `SST_NEON_ORIGIN=https://auditar-sst-qa.fly.dev`, `SST_NEON_EPOCH=sst-homologacao-fly-20261223`, `SST_NEON_ORIGINAL_SAVE_QA=true`, `SST_CIPA_MEMBER_INVITE_QA=true`, `SST_TECH_DOCUMENTS_SYNC=true`, entre outros.
- **O app já conhece a produção na Web:** `neonWebRealProductionOrigin='https://auditar-sst-prod.fly.dev'`, época `sst-producao-limpa-20261222`, define `SST_NEON_ORIGINAL_WEB_PRODUCTION`. Ele confere se o servidor responde `service=='auditar-sst-prod'`.
- **Alvo de produção no servidor** (`fly_sst_prod/config.mjs`): app `auditar-sst-prod`, ramo Neon `br-solitary-poetry-be269aeb`, época `sst-producao-limpa-20261222`, bucket `auditar-sst-prod-media`.
- **Produção no Fly hoje:** release v20 (23/12), duas máquinas paradas, banco vazio (0 empresas). Ensaio do banco feito: `docs/ENSAIO_PRODUCAO_20261229.md`.

## Respostas do Luan (29/12)

- Android: os técnicos e clientes instalam por **APK enviado por link ou WhatsApp** (sem Play Store).
- Windows: **instalador enviado por link**.
- Versão instalada hoje: não informada.

Para o APK novo instalar por cima sem perder dados, ele precisa do mesmo `applicationId`, da mesma assinatura e de um `versionCode` maior. O jeito mais seguro de saber esses três valores é ler o próprio APK distribuído hoje (com `aapt` e `apksigner`).

## A levantar antes de montar

1. **Identidade do app que os clientes usam hoje** (depende do Luan):
   - Android: `applicationId`, versão instalada e canal (Play Store ou APK direto).
   - Windows: instalador, canal e versão.

   O app de produção precisa manter a mesma identidade e assinatura e ter versão maior, para atualizar sem perder dados locais.
2. **Defines e patches "QA" nos apps:** quais têm equivalente de produção e onde o app recusa o ambiente errado (Android e Windows).
3. **Web de produção:** o que o build precisa além de `SST_NEON_ORIGINAL_WEB_PRODUCTION`.

## Plano

- Workflows novos e separados, disparados só por branch própria e sem publicar:
  - `prepare-sst-fly-producao.yml`: Web, gerando a release `release/sst-fly-producao`.
  - `build-sst-native-fly-producao.yml`: Android e Windows.
- **Android:** identidade de produção, mesma assinatura (conferida pelo SHA-256), versão acima da atual, rótulo de produção, origem e época de produção.
- **Windows:** versão monotônica, mesma identidade e canal, atualização preservando SQLite e arquivos.
- **Checagens cruzadas:** pacote de produção recusa o servidor de homologação, e o de homologação recusa o de produção.
- **Nada publicado:** artefatos e release ficam prontos para a passagem autorizada (`docs/PLANO_PRODUCAO_SST.md`, seção 4).
