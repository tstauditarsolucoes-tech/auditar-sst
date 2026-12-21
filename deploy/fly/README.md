# Auditar SST — homologação no Fly.io (fase 1)

Mesmo modelo do Auditar Check-in (`PRODUCAO-FLY.md` daquele repositório): servidor próprio no Fly.io, segredos só no Fly, nada sensível no Git.
Desenho: `docs/superpowers/specs/2026-12-21-sst-producao-fly-design.md`. Plano: `docs/superpowers/plans/2026-12-21-sst-fly-fase1-servidor.md`.

## O que esta fase entrega

- App Fly `auditar-sst-homologacao`, região `iad` (ao lado do banco de homologação, que fica nos EUA; a produção ficará em São Paulo, junto do banco novo), endereço `https://auditar-sst-homologacao.fly.dev`.
- A API do SST que já existia em homologação, agora atrás do proxy do Fly (`central_neon/start-fly.mjs`).
- `/api/health` com ambiente, app e impressão digital dos pacotes.
- O site em `/` e os instaláveis em `/download/`, quando houver pacote aprovado em `deploy/fly/site/` e `deploy/fly/download/`.
- Banco e login da homologação atual: Neon `tst`, branch `sst-api-homologacao`, e o Neon Auth dessa branch.

## O que não entrega

- Produção (banco novo, bucket R2, contas reais): fase 2.
- O site compilado para este endereço: fase 1b. Até lá, `/` mostra "Auditar SST — site em preparação.".
- Dados reais: a homologação é só com empresas fictícias.
- Rotas de QA (IA, e-mail, sincronização web, conferências de gestão): continuam desligadas.

## Custo

- O plano gratuito do Fly cobre US$ 5 de uso por mês. A conta é a mesma do Check-in, então os dois somam. Acima disso a conta passa a ser cobrada por uso, sem desligar nada.
- A homologação desliga sozinha quando ninguém usa (`min_machines_running = 0`) e liga no primeiro acesso, alguns segundos depois. Confira o consumo em Billing.

## Passos do responsável (uma vez)

Antes: `flyctl` instalado e `fly auth login` na conta onde está o Check-in. Rode tudo na raiz do repositório, na branch `feature/sst-producao-fly-20261221`.

1. **Criar o app:** `fly apps create auditar-sst-homologacao` (mesma organização do Check-in).
2. **Senha do banco de homologação:**
   - Console Neon → projeto `tst` → branch `sst-api-homologacao` → Roles → `auditar_sst_native_login` → Reset password.
   - Em Connect, escolha o papel `auditar_sst_native_login` e o banco `neondb`, copie a conexão e cole direto no terminal, sem passar por chat, e-mail ou print:
     `fly secrets set -a auditar-sst-homologacao SST_DATABASE_URL='cole-aqui-a-conexão'`
   - A função Neon `auditarsst` usa a mesma senha. Se ela continuar em uso, atualize também o segredo `SST_DATABASE_URL` dela.
3. **Segredo do limitador de login** (gerado no seu terminal, não precisa anotar):
   `fly secrets set -a auditar-sst-homologacao SST_LOGIN_LIMIT_SECRET="$(openssl rand -base64 48)"`
4. **Domínio confiável no Neon Auth:** console Neon → projeto `tst` → branch `sst-api-homologacao` → Auth → domínios confiáveis → adicionar `https://auditar-sst-homologacao.fly.dev`.
5. **Publicar:** `fly deploy -c fly.homologacao.toml --remote-only --ha=false`
6. **Conferir:** `curl https://auditar-sst-homologacao.fly.dev/api/health` deve responder `"ok":true` e `"environment":"homologacao"`.
   Se o deploy parar no health check, `fly logs -a auditar-sst-homologacao` mostra só "inicialização bloqueada": confira os passos 2 a 4.

## Configuração

| Variável | Onde fica |
|---|---|
| `FLY_APP_NAME` | definida pelo próprio Fly |
| `SST_FLY_ENABLED`, `SST_FLY_APP`, `SST_ENVIRONMENT`, `SST_NATIVE_ENABLED`, `SST_AUTH_ORIGIN`, `SST_SYNC_EPOCH`, `PORT` | `fly.homologacao.toml` |
| `SST_AUTH_BASE_URL`, `SST_AUTH_JWKS_URL`, `SST_AUTH_ISSUER`, `SST_AUTH_AUDIENCE`, `SST_AUTH_ALGORITHMS` | `fly.homologacao.toml` (endereços públicos do Neon Auth da homologação; emissor e audiência são a origem do Neon Auth, como diz a documentação do Neon) |
| `SST_DATABASE_URL`, `SST_LOGIN_LIMIT_SECRET` | segredos, só com `fly secrets set` |
| `SST_MANAGEMENT_CHECK`, `SST_MANAGEMENT_DRAFT`, `SST_ORIGINAL_AI_QA`, `SST_ORIGINAL_REPORT_EMAIL_QA`, `SST_WEB_SYNC_QA`, `SST_PDF_TEXT_EXTRACTION` | não definir nesta fase |

O servidor recusa iniciar se o app, a origem, o banco, os pacotes ou o preflight do banco não forem os esperados.

## Pacotes do site e dos instaláveis

- Arquivos em `deploy/fly/site/` (site) e `deploy/fly/download/` (APK, instalador Windows), cada pasta com um `SHA256SUMS` no formato do `sha256sum`.
- O build da imagem confere os hashes e o servidor confere de novo ao iniciar. Arquivo fora do `SHA256SUMS` não é servido; pacote divergente impede a subida.

## Regras

- Nunca colar senha, token ou chave no chat, no Git, em prints ou em mensagens.
- Só empresas fictícias na homologação.
- Produção só depois da fase 2, com app, banco e bucket próprios.
