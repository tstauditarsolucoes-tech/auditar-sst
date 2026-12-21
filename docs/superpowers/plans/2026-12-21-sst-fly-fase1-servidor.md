# Fase 1 — Servidor do Auditar SST empacotado para o Fly.io — plano de implementação

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a API nativa existente (`central_neon`) roda num app Fly.io de homologação, atrás do proxy do Fly, servindo também o site verificado e a página de instaláveis.

**Architecture:** entrada nova e aditiva (`start-fly.mjs`) compõe a configuração validada, o preflight do banco já existente, o runtime nativo já existente, um servidor de pacotes estáticos conferidos por SHA-256 e um adaptador HTTP próprio para o proxy do Fly. Nenhum módulo existente é alterado. Produção (banco novo, identidade, modo `producao`) fica para a Fase 2.

**Tech Stack:** Node 22 (ESM `.mjs`, `node:test`, `node:http`), `pg` e `jose` já fixados em `central_neon/package.json`, Docker (`node:22-bookworm-slim`), Fly.io (`fly.homologacao.toml`), GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-21-sst-producao-fly-design.md` (seções 6.1, 6.2, 6.5, 6.9 e Fase 1 da seção 7).

## Global Constraints

- Somente homologação nesta fase: `SST_ENVIRONMENT=homologacao`; banco = branch Neon `sst-api-homologacao`, aceito apenas por `postgresOptions` de `native-hosting.mjs` (não alterar a lista de hosts).
- Mudanças aditivas: não editar `self-host-*.mjs`, `native-*.mjs`, roteadores, workflows existentes nem nada do app Flutter. Reusar por import.
- App Fly `auditar-sst-homologacao`, região `gru`, origem `https://auditar-sst-homologacao.fly.dev`, `internal_port = 8080`, `force_https = true`, health `GET /api/health` com `X-Forwarded-Proto = "https"`, `auto_stop_machines = "stop"`, `min_machines_running = 0`, VM `shared-cpu-1x` 512 MB.
- IP do cliente só de `Fly-Client-IP`; nunca de `X-Forwarded-For` nem do socket.
- Limites do adaptador atual: corpo até 8 MiB; cabeçalhos de entrada `authorization, accept, content-type, content-encoding, content-length, origin, if-match`; de saída `content-type, content-length, cache-control, content-disposition, x-content-sha256, retry-after, allow, x-content-type-options`; API sempre `Cache-Control: private, no-store`, `X-Content-Type-Options: nosniff`, `Strict-Transport-Security: max-age=31536000`.
- Estáticos com os cabeçalhos de hoje (`deploy/web-original/vercel.json`): `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `X-Frame-Options: DENY`; `Cache-Control: no-cache` em `index.html`, `flutter_bootstrap.js`, `main.dart.js`, `sqflite_sw.js`, `flutter_service_worker.js`, `version.json`.
- Nenhum segredo em código, imagem, log ou teste; mensagens de erro sem detalhe de configuração.
- Estilo do código igual ao de `central_neon` (ESM compacto, testes `node:test` + `assert/strict`).

## Review Focus

1. Health check do Fly chega com `Host` interno: `/api/health` responde 200 sem exigir `Host` (teste na Tarefa 3).
2. Rota de API sem `Fly-Client-IP`, ou com IP inválido, ou com `X-Forwarded-For` forjado: 400 `invalid_peer`, sem cair no IP do socket (teste na Tarefa 3).
3. Site ausente (sem `SHA256SUMS`): o servidor sobe e `/` responde 503 "em preparação"; site corrompido: o servidor não sobe (testes nas Tarefas 2 e 4).
4. Caminhos estranhos (`/%2e%2e/`, `//x`, barra invertida, `%00`): nunca leem fora do pacote; 400 ou 404 (teste na Tarefa 2).
5. Desligamento (`SIGTERM`) com cliente keep-alive aberto: `close()` termina em menos de 2 s e encerra cada pool uma vez só, mesmo chamado duas vezes (teste na Tarefa 4).

---

### Task 1: Configuração do Fly (`fly-config.mjs`)

**Files:**
- Create: `central_neon/fly-config.mjs`
- Test: `central_neon/fly-config.test.mjs`

**Interfaces:**
- Consumes: `selfHostOrigin(value)` de `self-host-http.mjs`; `postgresOptions(value)` de `native-hosting.mjs`.
- Produces: `flyConfig(env) -> {environment:'homologacao', appName:string, origin:URL, host:'0.0.0.0', port:number, db:object}`; lança `Error` com `message` igual ao código: `fly_disabled`, `environment_not_supported`, `native_disabled`, `platform_conflict`, `invalid_app`, `origin_mismatch`, `invalid_port` (os erros de origem e banco vêm das funções reusadas).

- [ ] **Step 1: Escrever o teste que falha**

```js
const env={SST_FLY_ENABLED:'true',SST_ENVIRONMENT:'homologacao',SST_NATIVE_ENABLED:'true',
 FLY_APP_NAME:'auditar-sst-homologacao',SST_FLY_APP:'auditar-sst-homologacao',
 SST_AUTH_ORIGIN:'https://auditar-sst-homologacao.fly.dev',
 SST_DATABASE_URL:'postgresql://auditar_sst_native_login:qa@ep-divine-butterfly-bea0o7k0.c-9.us-east-2.aws.neon.tech/neondb'};
test('homologation config binds behind the Fly proxy on 8080',()=>{
 const c=flyConfig(env);
 assert.equal(c.host,'0.0.0.0');assert.equal(c.port,8080);assert.equal(c.origin.href,'https://auditar-sst-homologacao.fly.dev/');
 assert.equal(c.db.ssl.rejectUnauthorized,true);assert.equal(flyConfig({...env,PORT:'9090'}).port,9090);
});
test('fails closed on anything but the configured homologation app',()=>{
 for(const [patch,code] of [[{SST_FLY_ENABLED:'false'},'fly_disabled'],[{SST_ENVIRONMENT:'producao'},'environment_not_supported'],
  [{SST_NATIVE_ENABLED:'false'},'native_disabled'],[{VERCEL:'1'},'platform_conflict'],[{FLY_APP_NAME:'outro-app'},'invalid_app'],
  [{FLY_APP_NAME:undefined},'invalid_app'],[{SST_AUTH_ORIGIN:'https://outro.fly.dev'},'origin_mismatch'],[{PORT:'80'},'invalid_port']])
  assert.throws(()=>flyConfig({...env,...patch}),{message:code});
 assert.throws(()=>flyConfig({...env,SST_DATABASE_URL:env.SST_DATABASE_URL.replace('ep-divine-butterfly-bea0o7k0','producao')}));
});
```

- [ ] **Step 2: Rodar e ver falhar**

Run: `node --test central_neon/fly-config.test.mjs`
Expected: FAIL, `Cannot find module './fly-config.mjs'`.

- [ ] **Step 3: Implementar `flyConfig(env)` em `central_neon/fly-config.mjs`**

Ordem das verificações igual à do teste. `appName` casa `^[a-z0-9-]{2,63}$` e é igual a `SST_FLY_APP`; o host da origem é exatamente `${appName}.fly.dev`; `PORT` padrão `8080`, inteiro entre 1024 e 65535; `VERCEL` ou `VERCEL_ENV` presentes geram `platform_conflict`.

- [ ] **Step 4: Rodar e ver passar**

Run: `node --test central_neon/fly-config.test.mjs`
Expected: PASS (2 testes).

- [ ] **Step 5: Commit**

```bash
git add central_neon/fly-config.mjs central_neon/fly-config.test.mjs
git commit -m "feat(fly): configuração validada da homologação no Fly.io"
```

### Task 2: Pacotes estáticos conferidos (`fly-static.mjs`)

**Files:**
- Create: `central_neon/fly-static.mjs`
- Test: `central_neon/fly-static.test.mjs`

**Interfaces:**
- Produces:
  - `loadStaticPackage(root:string) -> Promise<null | {digest:string, files:Map<string,{body:Buffer,type:string,sha256:string}>}>` — lê `root/SHA256SUMS` (formato do `sha256sum`: 64 hex, dois espaços, caminho relativo); `null` se o arquivo não existe; lança `Error('package_invalid')` se uma linha, caminho (absoluto, `..`, `\`, NUL, duplicado) ou hash não confere. Chaves do mapa: `'/'+caminho`. `digest` = SHA-256 do próprio `SHA256SUMS`.
  - `createStaticHandler({site, downloads}) -> (request:Request) => Response|null` — `null` para caminhos `/api/...`.

- [ ] **Step 1: Escrever os testes que falham**

Fixture em diretório temporário (`fs.mkdtemp`) com `index.html`, `main.dart.js`, `assets/logo auditar.png` e o `SHA256SUMS` gerado no teste; pacote de downloads com `Auditar-SST.apk`.

```js
test('verified site serves index, assets and cache rules',async()=>{
 const h=createStaticHandler({site:await loadStaticPackage(siteDir),downloads:null});
 const r=h(new Request('https://x.fly.dev/'));assert.equal(r.status,200);assert.match(r.headers.get('content-type'),/^text\/html/);
 assert.equal(r.headers.get('cache-control'),'no-cache');assert.equal(r.headers.get('x-frame-options'),'DENY');
 assert.equal(r.headers.get('referrer-policy'),'no-referrer');assert.equal(r.headers.get('etag'),`"${sha('index.html')}"`);
 assert.equal(h(new Request('https://x.fly.dev/assets/logo%20auditar.png')).headers.get('content-type'),'image/png');
 assert.equal(h(new Request('https://x.fly.dev/',{headers:{'if-none-match':`"${sha('index.html')}"`}})).status,304);
 assert.equal(h(new Request('https://x.fly.dev/nao-existe.js')).status,404);
 assert.equal(h(new Request('https://x.fly.dev/',{method:'POST'})).status,405);
 assert.equal(h(new Request('https://x.fly.dev/api/v1/qualquer')),null);
});
test('strange paths never leave the package',async()=>{
 const h=createStaticHandler({site:await loadStaticPackage(siteDir),downloads:null});
 for(const p of ['/%2e%2e/SHA256SUMS','/SHA256SUMS','/%5C..%5Cetc','/a%00b','//index.html'])
  assert.ok([400,404].includes(h(new Request('https://x.fly.dev'+p)).status),p);
});
test('missing site answers 503, corrupted package refuses to load',async()=>{
 assert.equal(await loadStaticPackage(emptyDir),null);
 assert.equal(createStaticHandler({site:null,downloads:null})(new Request('https://x.fly.dev/')).status,503);
 await fs.appendFile(path.join(siteDir,'main.dart.js'),'x');
 await assert.rejects(loadStaticPackage(siteDir),{message:'package_invalid'});
});
test('downloads list files with SHA-256 and force attachment',async()=>{
 const h=createStaticHandler({site:null,downloads:await loadStaticPackage(downloadDir)});
 const page=await h(new Request('https://x.fly.dev/download/')).text();
 assert.match(page,/Auditar-SST\.apk/);assert.match(page,new RegExp(sha('Auditar-SST.apk')));
 const f=h(new Request('https://x.fly.dev/download/Auditar-SST.apk'));
 assert.equal(f.headers.get('content-type'),'application/vnd.android.package-archive');
 assert.equal(f.headers.get('content-disposition'),'attachment; filename="Auditar-SST.apk"');
 assert.equal(createStaticHandler({site:null,downloads:null})(new Request('https://x.fly.dev/download/')).status,404);
});
```

- [ ] **Step 2: Rodar e ver falhar**

Run: `node --test central_neon/fly-static.test.mjs`
Expected: FAIL, módulo inexistente.

- [ ] **Step 3: Implementar `loadStaticPackage` e `createStaticHandler` em `central_neon/fly-static.mjs`**

Tipos por extensão: `.html` `text/html; charset=utf-8`, `.js`/`.mjs` `text/javascript; charset=utf-8`, `.json` `application/json`, `.wasm` `application/wasm`, `.png` `image/png`, `.ico` `image/x-icon`, `.svg` `image/svg+xml`, `.ttf` `font/ttf`, `.otf` `font/otf`, `.woff2` `font/woff2`, `.apk` `application/vnd.android.package-archive`, `.exe` `application/vnd.microsoft.portable-executable`, `.zip` `application/zip`, `.txt` `text/plain; charset=utf-8`; o resto `application/octet-stream`. `SHA256SUMS` nunca é servido. Caminho decodificado com `decodeURIComponent` (falha de decodificação, `\` ou NUL → 400); busca só por chave exata no mapa. `/` → `/index.html`. Estáticos fora da lista `no-cache` usam `public, max-age=3600`. HEAD responde sem corpo. Página `/download/` em HTML com o título "Auditar SST — instaláveis", uma linha por arquivo (nome, tamanho em MB, SHA-256) e o aviso "Confira o SHA-256 antes de instalar."; nomes escapados. Site ausente: 503 em HTML, "Auditar SST — site em preparação.".

- [ ] **Step 4: Rodar e ver passar**

Run: `node --test central_neon/fly-static.test.mjs`
Expected: PASS (4 testes).

- [ ] **Step 5: Commit**

```bash
git add central_neon/fly-static.mjs central_neon/fly-static.test.mjs
git commit -m "feat(fly): pacotes estáticos conferidos por SHA-256 e página de instaláveis"
```

### Task 3: Adaptador HTTP atrás do proxy do Fly (`fly-http.mjs`)

**Files:**
- Create: `central_neon/fly-http.mjs`
- Test: `central_neon/fly-http.test.mjs`

**Interfaces:**
- Consumes: `selfHostOrigin` (Tarefa 1 já usa); o handler estático da Tarefa 2.
- Produces: `createFlyHttp({origin:string, health:()=>object, api:(request:Request)=>Promise<Response|null>, statics:(request:Request)=>Response|null, peers:WeakMap<Request,string>, maxBody?:number}) -> (req, res) => Promise<void>`.

Regras, nesta ordem: `GET|HEAD /api/health` responde `health()` em JSON 200 com `no-store`, sem olhar `Host`; depois exige `Host` igual ao da origem, `X-Forwarded-Proto: https` e URL sã (começa com `/`, não `//`, sem `\` nem CR/LF), senão 400 `invalid_request`; `/api/v1/*` segue as regras do adaptador atual (métodos, `Origin`, corpo, cabeçalhos) e exige `Fly-Client-IP` válido (`isIP`), senão 400 `invalid_peer`, gravando o IP em `peers` para a requisição criada; outros `/api/*` → 404 `not_found`; o resto vai para `statics` numa `Request` só com método, URL e `if-none-match`, e a resposta ganha HSTS. Exceção → 503 `central_unavailable`.

- [ ] **Step 1: Escrever os testes que falham**

Servidor `node:http` na porta 0 com o adaptador e um `api` falso que confere `peers.get(req)` e devolve bytes binários; `statics` falso que responde 200 em `/`.

```js
test('health answers without Host, API needs Fly-Client-IP, statics get HSTS',async()=>{
 assert.equal((await send('/api/health',{headers:{host:'10.0.0.5:8080'}})).status,200);
 const ok=await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7'}});
 assert.equal(ok.status,200);assert.deepEqual([...ok.body],[255,216,1,255,217]);
 assert.equal(ok.headers['cache-control'],'private, no-store');assert.equal(ok.headers['set-cookie'],undefined);
 assert.equal(seenIp,'203.0.113.7');
 assert.equal((await send('/api/v1/qa',{headers:{'x-forwarded-for':'198.51.100.1'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'nao-e-ip'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7','x-forwarded-proto':'http'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7',host:'outro.fly.dev'}})).status,400);
 assert.equal((await send('/api/v1/qa',{headers:{'fly-client-ip':'203.0.113.7',origin:'https://outro.example'}})).status,403);
 assert.equal((await send('/api/v1/qa',{method:'POST',body:'x'.repeat(65),headers:{'fly-client-ip':'203.0.113.7'}})).status,413);
 assert.equal((await send('/api/outra')).status,404);
 const site=await send('/');assert.equal(site.status,200);assert.equal(site.headers['strict-transport-security'],'max-age=31536000');
});
```

`send()` usa por padrão `host: auditar-sst-homologacao.fly.dev` e `x-forwarded-proto: https`; `maxBody: 64` no teste.

- [ ] **Step 2: Rodar e ver falhar**

Run: `node --test central_neon/fly-http.test.mjs`
Expected: FAIL, módulo inexistente.

- [ ] **Step 3: Implementar `createFlyHttp` em `central_neon/fly-http.mjs`**

Derivar de `self-host-http.mjs` (comentário no topo citando a origem); a única troca na API é a fonte do IP.

- [ ] **Step 4: Rodar e ver passar**

Run: `node --test central_neon/fly-http.test.mjs central_neon/self-host-http.test.mjs`
Expected: PASS (novo teste e os existentes do adaptador atual).

- [ ] **Step 5: Commit**

```bash
git add central_neon/fly-http.mjs central_neon/fly-http.test.mjs
git commit -m "feat(fly): adaptador HTTP atrás do proxy do Fly com IP de Fly-Client-IP"
```

### Task 4: Servidor e entrada (`fly-server.mjs`, `start-fly.mjs`)

**Files:**
- Create: `central_neon/fly-server.mjs`, `central_neon/start-fly.mjs`
- Test: `central_neon/fly-server.test.mjs`

**Interfaces:**
- Consumes: `flyConfig` (T1), `loadStaticPackage`/`createStaticHandler` (T2), `createFlyHttp` (T3), `checkNativeDatabase` de `native-preflight.mjs`, `createNativeRuntime` de `native-runtime.mjs`.
- Produces: `startFlyServer({env, Pool, jose, siteRoot:string, downloadRoot:string, listenPort?:number}) -> Promise<{server:http.Server, close:()=>Promise<void>}>`; `listenPort` padrão `config.port` (só o teste passa `0`). `health()` devolve `{ok:true, service:'auditar-sst', environment:'homologacao', app, site:digest|null, downloads:digest|null}`.

Ordem: configuração → pacotes → preflight (`ok:false` lança `database_preflight_failed`) → pool → runtime → servidor (`requestTimeout 30000`, `headersTimeout 10000`, `keepAliveTimeout 5000`, `maxHeaderSize 16384`, `maxConnections 32`) → `listen(port, '0.0.0.0')`. Falha depois do pool: encerra o pool antes de relançar. `close()` é idempotente: `server.close` + `closeAllConnections` + `pool.end()` uma vez. `start-fly.mjs` segue `start-self-host.mjs`: importa `pg` e `jose`, usa `/app/site` e `/app/download`, registra só "Auditar SST: homologação no Fly iniciada." ou "Auditar SST: inicialização bloqueada. Confira configuração, pacotes e preflight do banco.", define `process.exitCode=1` na falha e fecha em `SIGTERM`/`SIGINT`.

- [ ] **Step 1: Escrever os testes que falham**

`Pool` falso no padrão de `native-preflight.test.mjs` (linha com todas as chaves `true` para a consulta do preflight), contando instâncias criadas e `end()` por instância; `jose` falso com `jwtVerify` e `createRemoteJWKSet`; env da Tarefa 1 mais `SST_AUTH_BASE_URL:'https://auth.qa.example'`, `SST_AUTH_JWKS_URL:'https://auth.qa.example/jwks'`, `SST_AUTH_ISSUER`, `SST_AUTH_AUDIENCE`, `SST_AUTH_ALGORITHMS:'EdDSA'`, `SST_LOGIN_LIMIT_SECRET` de 32 bytes fictícios e `SST_SYNC_EPOCH:'sst-homologacao-20261208-v1'`; `listenPort:0`.

```js
test('starts after preflight, serves health and site, closes once with a keep-alive client',async()=>{
 const app=await startFlyServer({env,Pool,jose,siteRoot:siteDir,downloadRoot:missingDir,listenPort:0});
 const h=await get(app,'/api/health');assert.equal(h.status,200);
 assert.deepEqual(Object.keys(JSON.parse(h.body)).sort(),['app','downloads','environment','ok','service','site']);
 assert.equal((await get(app,'/',{agent:keepAliveAgent})).status,200);
 const started=Date.now();await Promise.all([app.close(),app.close()]);assert.ok(Date.now()-started<2000);
 assert.equal(openPools(),0);assert.ok(pools.every(p=>p.ends===1));
});
test('refuses to start on failed preflight or corrupted site, ending every pool',async()=>{
 await assert.rejects(startFlyServer({env,Pool:FailingPreflightPool,jose,siteRoot:siteDir,downloadRoot:missingDir,listenPort:0}),{message:'database_preflight_failed'});
 await assert.rejects(startFlyServer({env,Pool,jose,siteRoot:corruptedDir,downloadRoot:missingDir,listenPort:0}),{message:'package_invalid'});
 assert.equal(openPools(),0);
});
```

- [ ] **Step 2: Rodar e ver falhar**

Run: `node --test central_neon/fly-server.test.mjs`
Expected: FAIL, módulo inexistente.

- [ ] **Step 3: Implementar `startFlyServer` e `start-fly.mjs`**

- [ ] **Step 4: Rodar a suíte do Fly e as existentes do servidor**

Run: `node --test central_neon/fly-*.test.mjs central_neon/self-host-http.test.mjs central_neon/native-hosting.test.mjs central_neon/native-preflight.test.mjs central_neon/native-infrastructure.test.mjs`
Expected: PASS, 0 falhas. `node --check central_neon/start-fly.mjs` sem saída.

- [ ] **Step 5: Commit**

```bash
git add central_neon/fly-server.mjs central_neon/start-fly.mjs central_neon/fly-server.test.mjs
git commit -m "feat(fly): servidor de homologação com preflight, pacotes e encerramento seguro"
```

### Task 5: Imagem, `fly.homologacao.toml` e CI de contêiner

**Files:**
- Create: `central_neon/package-lock.json` (gerado), `central_neon/.gitignore` (`node_modules/`), `deploy/fly/Dockerfile`, `.dockerignore`, `fly.homologacao.toml`, `deploy/fly/site/.gitkeep`, `deploy/fly/download/.gitkeep`, `.github/workflows/sst-fly-container-qa.yml`

**Interfaces:**
- Consumes: `central_neon/start-fly.mjs` (T4).
- Produces: imagem que inicia com `node central_neon/start-fly.mjs` como UID 10001, com `/app/site` e `/app/download`.

- [ ] **Step 1: Gerar o lockfile**

Run: `cd central_neon && npm install --package-lock-only --ignore-scripts`
Expected: `package-lock.json` criado; versões diretas iguais às de `package.json` (`pg 8.23.1`, `jose 6.2.19`, `pdfjs-dist 6.5.438`, `nodemailer 10.6.5`).

- [ ] **Step 2: Escrever `deploy/fly/Dockerfile`, `.dockerignore` e `fly.homologacao.toml`**

Dockerfile: `node:22-bookworm-slim`, `WORKDIR /app`, `npm ci --omit=dev --ignore-scripts` só com `package.json` e lockfile, `useradd --create-home --uid 10001 app`, cópia de `central_neon/`, `deploy/fly/site/` → `/app/site`, `deploy/fly/download/` → `/app/download`, `sha256sum -c` em cada pasta que tiver `SHA256SUMS`, `ENV NODE_ENV=production`, `USER app`, `EXPOSE 8080`, `CMD ["node","central_neon/start-fly.mjs"]`.
`.dockerignore`: tudo excluído menos `central_neon/` e `deploy/fly/`; excluir `central_neon/node_modules/`.
`fly.homologacao.toml`: os valores da seção Global Constraints; `[build] dockerfile = "deploy/fly/Dockerfile"`; `[env]` com `SST_FLY_ENABLED="true"`, `SST_FLY_APP="auditar-sst-homologacao"`, `SST_ENVIRONMENT="homologacao"`, `SST_NATIVE_ENABLED="true"`, `SST_AUTH_ORIGIN="https://auditar-sst-homologacao.fly.dev"`, `SST_SYNC_EPOCH="sst-homologacao-20261208-v1"`, `PORT="8080"`; `[http_service.concurrency]` `type="requests"`, `soft_limit=20`, `hard_limit=32`; `[[http_service.checks]]` `grace_period="30s"`, `interval="30s"`, `timeout="5s"`. Comentário no topo: segredos só com `fly secrets set`.

- [ ] **Step 3: Escrever `.github/workflows/sst-fly-container-qa.yml`**

Dispara em push na branch `feature/sst-producao-fly-20261221` com `paths` dos arquivos desta fase e em `workflow_dispatch`; `permissions: contents: read`; `actions/checkout` com `persist-credentials: false`. Job `unit` (Node 22): comando do Step 4 da Tarefa 4. Job `image`: `docker build -f deploy/fly/Dockerfile -t sst-fly:qa .`; `docker run --rm sst-fly:qa node --test central_neon/fly-config.test.mjs central_neon/fly-static.test.mjs central_neon/fly-http.test.mjs central_neon/fly-server.test.mjs`; `test "$(docker run --rm sst-fly:qa id -u)" = 10001`; iniciar sem configuração deve sair com código diferente de 0 em até 20 s e imprimir só a mensagem de bloqueio.

- [ ] **Step 4: Validar localmente o que roda sem Docker**

Run: `python3 -c "import tomllib;tomllib.load(open('fly.homologacao.toml','rb'))" && python3 -c "import yaml,sys;yaml.safe_load(open('.github/workflows/sst-fly-container-qa.yml'))"` e `cd central_neon && npm ci --omit=dev --ignore-scripts && cd .. && env -i PATH="$PATH" node central_neon/start-fly.mjs; echo "exit=$?"`
Expected: os dois arquivos carregam sem erro; a entrada imprime a mensagem de bloqueio e `exit=1`. O build da imagem roda no CI (sem daemon Docker neste ambiente).

- [ ] **Step 5: Commit**

```bash
git add central_neon/package-lock.json central_neon/.gitignore deploy/fly fly.homologacao.toml .dockerignore .github/workflows/sst-fly-container-qa.yml
git commit -m "build(fly): imagem, configuração de homologação e CI de contêiner"
```

### Task 6: Roteiro do responsável (`deploy/fly/README.md`)

**Files:**
- Create: `deploy/fly/README.md`

- [ ] **Step 1: Escrever o roteiro em português, no formato do `PRODUCAO-FLY.md` do Check-in**

Seções: o que esta fase entrega e o que não entrega; custo (plano gratuito do Fly com US$ 5 de uso por mês, somado ao Check-in; acima disso cobrança por uso); passos do responsável — criar o app (`fly apps create auditar-sst-homologacao`), redefinir a senha do papel `auditar_sst_native_login` no branch `sst-api-homologacao` pelo console Neon e colar a conexão direto em `fly secrets set SST_DATABASE_URL=...` (e atualizar o mesmo segredo da função Neon de homologação, se ela continuar em uso), definir `SST_AUTH_BASE_URL`, `SST_AUTH_JWKS_URL`, `SST_AUTH_ISSUER`, `SST_AUTH_AUDIENCE`, `SST_AUTH_ALGORITHMS`, `SST_LOGIN_LIMIT_SECRET` (32 bytes aleatórios gerados no próprio terminal), incluir `https://auditar-sst-homologacao.fly.dev` nos domínios confiáveis do Neon Auth da homologação, `fly deploy -c fly.homologacao.toml --remote-only --ha=false`, conferir `curl https://auditar-sst-homologacao.fly.dev/api/health`; regras: nunca colar senha, token ou chave no chat, no Git ou em prints; só empresas fictícias.

- [ ] **Step 2: Conferir nomes contra o código**

Run: `grep -ohE "env\.(SST|FLY)_[A-Z_]+" central_neon/fly-*.mjs central_neon/native-runtime-core.mjs | sort -u`
Expected: toda variável listada aparece no roteiro (como segredo ou em `fly.homologacao.toml`).

- [ ] **Step 3: Commit**

```bash
git add deploy/fly/README.md
git commit -m "docs(fly): roteiro do responsável para a homologação no Fly.io"
```

## Depois desta fase (planos próprios)

- **Fase 1b — site para a origem do Fly:** entrada `workflow_dispatch` de origem e epoch no passo de build web da montagem integral (padrões iguais aos de hoje) e transferência do pacote aprovado para `deploy/fly/site/` com `SHA256SUMS`.
- **Fase 2 — produção:** modo `producao` (identidade no banco, host fixado, bucket, epoch, lista de rotas), banco do zero, Neon Auth, R2, backup, `fly.toml` de produção.
