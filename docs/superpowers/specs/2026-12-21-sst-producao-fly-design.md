# Auditar SST em produção no modelo do Check-in — desenho

Data: 21/12/2026. Base: `feature/sst-coordenacao-integrada-20261210` (39314322a369b51925ee65e2777fd4511d213edc, 11/12/2026).
Este documento orienta a construção. Não autoriza implantação, mudança de produção ou envio de dados.

## 1. Intenção

O responsável pediu que o Auditar SST tenha "um site online definitivo, com servidor próprio e APK Android para campo, mantendo todas as funções atuais", no **mesmo modelo de infraestrutura e publicação do Auditar Check-in** (conversa de 21/12/2026).

O modelo do Check-in, como está hoje (`tstauditarsolucoes-tech/auditar-check`, branch `deploy/check-android-025`, `PRODUCAO-FLY.md`):

- servidor próprio no Fly.io (`auditar-check.fly.dev`, `/api/health` respondendo `ready`), uma máquina sempre ligada;
- banco Neon de produção separado da homologação (`auditar-check-producao`, São Paulo), com identidade de produção gravada no banco;
- fotos em bucket R2 privado de produção, sem URL pública;
- e-mail pelo Gmail, configurado só no servidor;
- APK assinado com a chave oficial, apontando para o servidor e baixado pelo próprio site;
- homologação separada (Railway) com banco e bucket próprios;
- o servidor recusa iniciar se banco, bucket, URL do painel ou e-mail não forem os de produção.

Leitura do porquê (do responsável e do histórico do repositório): tirar o SST da dependência da Central no Apps Script e ter um sistema estável, num endereço profissional, para técnicos e clientes usarem de verdade.

## 2. Situação atual do SST

- **Produção:** app Flutter Android (`br.com.auditar.auditar_sst`, chave permanente, linha 3.29.205+347 no workflow `build-v329106-client-portal.yml`) e Windows, sincronizando com a Central no Apps Script (`AUDITAR_SYNC_KEY`).
- **Migração (homologação):** API nova em `central_neon/` (40 roteadores, 93 migrações 016–100) rodando como Neon Function `auditarsst` no projeto Neon `tst` (`plain-lake-39845601`, us-east-2), branch `sst-api-homologacao`, quase tudo desligado por flags. O esquema-base 001–015 está em `migration/preparacao-web-20261027`, em `Auditar-SST/web-migration/infra/db/migrations/`.
- **Site:** o app original compilado para web está em homologação em `auditar-sst-web.vercel.app` (projeto `auditar-sst-web`). Login aparece, paridade não comprovada (`deploy/web-original/README.md`).
- **Servidor próprio:** já existe uma entrada (`central_neon/start-self-host.mjs`, `self-host-server.mjs`, `self-host-http.mjs`), restrita à homologação, com TLS direto e sem proxy.
- **Painel do Cliente:** projeto Vercel `auditar-sst` (SSO ativo para todas as implantações). Três arquivos da implantação original (`index.html`, `cliente-original.js`, `api/legacy.mjs`) ainda não foram recuperados inteiros; o conector da Vercel corta o conteúdo (verificado de novo em 21/12).
- **Andamento:** nenhuma das nove prioridades de 09/12 está concluída (`docs/HOMOLOGACAO_NOVE_PRIORIDADES_20261209.md`); última integração em 11/12.

## 3. Metas, não metas e o que seria fracasso

**Metas**
1. Um endereço definitivo do SST, num servidor próprio no Fly.io, entregando: o site (o app original em versão web, para o PC), a API, o Painel do Cliente e o download dos instaláveis.
2. Banco Neon de produção e bucket R2 de produção novos, separados da homologação.
3. APK de campo: o app Flutter atual, mesmo pacote e mesma chave, atualizando por cima da instalação existente, apontado para o novo endereço.
4. Windows atualizado para o mesmo servidor.
5. Todas as funções atuais funcionando no servidor novo antes da virada.

**Não metas**
- Reescrever o SST no formato do Check-in (servidor Python com HTML próprio).
- Criar outro app, outra home, outra biblioteca ou outro painel.
- iOS nativo.
- Alterar Gestão EPI/EPI Campo.

**Fracasso, mesmo que tecnicamente funcione**
- Técnico perder dados locais ao atualizar o APK.
- Virada com alguma função atual faltando ou pior que hoje.
- Desligar o Apps Script antes da validação, ou sem caminho de volta.
- Histórico antigo enviado automaticamente para a base nova.
- Segredo em repositório, imagem, APK, log ou chat.

## 4. Restrições (decididas pelo responsável)

- Diretriz de 08/12/2026 (`docs/DIRETRIZ_MIGRACAO_SISTEMA_EXISTENTE.md`): preservar layout, navegação, identidade e funções; não criar substituto; manter os 5 usuários (1 ADM, 3 técnicos, 1 cliente), permissões e vínculos, sem importar senhas antigas.
- **Dados:** a base operacional nova começa sem histórico antigo; arquivos, planilhas, registros locais e a infraestrutura antiga ficam como backup; nada é apagado nem enviado automaticamente. Exceção só com autorização explícita. Em 21/12 foi oferecida a exceção "empresas e pendências abertas"; vale a decisão registrada até o responsável autorizar outra coisa.
- Nova versão do APK e do Windows é permitida: preservar identidade do pacote, dados locais e modo offline; testar atualização sobre instalação existente com cópia de segurança; manter Apps Script até a validação; prever reversão segura.
- Núcleo protegido do app (`lib/database.dart`, serviços de sync, auth, Drive, mídia, IA e os `.gs`) não é alterado sem autorização expressa. Melhorias são aditivas e isoladas.
- Painel do Cliente e Minha CIPA estavam pausados por ordem do responsável; entram depois do núcleo de campo.
- Mesmo modelo de publicação do Check-in (decisão de 21/12).

## 5. Abordagens consideradas

| Abordagem | A favor | Contra | Situação |
|---|---|---|---|
| **Servidor próprio no Fly.io com a API que já existe** (`central_neon`), servindo também o site e os downloads | Igual ao Check-in; reaproveita API, testes e migrações; site e API na mesma origem (o transporte web exige origem igual) | Precisa de entrada nova para rodar atrás do proxy do Fly e de um modo produção explícito | **Escolhida** |
| Manter Vercel + Neon Functions (decisão de 08/12) e só "promover" | Já tem implantação de homologação | Não é servidor próprio; diverge do pedido; Vercel Hobby não permite uso comercial | Descartada |
| Reescrever como o Check-in (Python + HTML) | Mesmo código-base do Check-in | Viola a diretriz de não criar substituto; perderia funções | Descartada |
| APK como WebView do site, igual ao Check-in | Um só front-end | Perde o offline e telas nativas; troca de pacote perde dados locais | Descartada |

## 6. Desenho

### 6.1 Endereços e serviços

| | Produção | Homologação |
|---|---|---|
| App Fly | `auditar-sst` (região `gru`, São Paulo) | `auditar-sst-homologacao` (região `iad`, junto do banco de homologação em us-east-2; desliga sozinho quando ocioso) |
| Endereço | `https://auditar-sst.fly.dev` (domínio próprio depois, com `fly certs add`) | `https://auditar-sst-homologacao.fly.dev` |
| Banco | Neon novo `auditar-sst-producao` (aws-sa-east-1) | Neon `tst`, branch `sst-api-homologacao` (existente) |
| Arquivos | R2 privado novo `auditar-sst-prod` | bucket de homologação existente |
| Dados | só reais, a partir da virada | só fictícios |

Os nomes `auditar-sst` e `auditar-sst-homologacao` são propostas: o app Fly só existe quando o responsável o cria.

### 6.2 Servidor

- Node 22 (`central_neon/package.json`), imagem própria (`deploy/fly/Dockerfile`), usuário sem privilégios, sem segredos na imagem.
- Entrada nova e aditiva, `central_neon/start-fly.mjs`, que:
  - escuta HTTP em `0.0.0.0:8080` (o Fly termina o TLS);
  - aceita só `Host` igual à origem configurada e `X-Forwarded-Proto: https`;
  - usa como IP do cliente somente `Fly-Client-IP`, e só quando `FLY_APP_NAME` corresponde ao app configurado (no Check-in: `AUDITAR_PROXY_IP_HEADER=Fly-Client-IP`);
  - mantém as regras do adaptador atual: limite de corpo 8 MiB, cabeçalhos permitidos, `Origin` igual, sem cache em API, HSTS;
  - roteia `/api/health` (saúde própria, com ambiente e versão, sem segredos), `/api/v1/*` (runtime nativo existente) e arquivos estáticos verificados: `/` (site), `/cliente/` (Painel do Cliente, quando os arquivos originais estiverem disponíveis), `/download/` (instaláveis e SHA-256).
- **Ambientes:** `homologacao` (o atual) e `producao` (novo). O modo produção:
  - só liga pela entrada do Fly, com `SST_ENVIRONMENT=producao` e app Fly de produção;
  - exige host do banco de produção fixado na configuração e identidade `producao` gravada no banco (como o Check-in), papel restrito `auditar_sst_native_login`;
  - exige bucket de produção, epoch de produção, origem HTTPS e segredo do limitador;
  - liga apenas as rotas homologadas, por lista explícita; tudo o mais responde 503;
  - recusa iniciar quando qualquer item falta ou diverge (falha fechada, sem detalhe de segredo no log).
- A trava atual `SST_ENVIRONMENT==='homologacao'` em `native-runtime-core.mjs` passa a aceitar `producao` somente com a configuração validada pela entrada do Fly. As flags de QA (`*_QA`, `allowWebSync` preso ao branch de homologação) não valem em produção.
- `fly.toml` (um por ambiente): `internal_port=8080`, `force_https`, health check `/api/health` com `X-Forwarded-Proto=https`, `min_machines_running=1` em produção e `auto_stop_machines="stop"` com mínimo 0 na homologação, VM `shared-cpu-1x` com 512 MB (a medir; o Check-in usa 256 MB).

### 6.3 Banco

- Projeto Neon novo, vazio, em São Paulo, só para o SST.
- Construído do zero com as migrações em ordem (001–015 do esquema-base + 016–100), conferido pelo preflight `native-preflight.mjs` e comparado com a homologação por esquema exportado (`pg_dump --schema-only` das duas bases, normalizado). Diferença não explicada bloqueia a produção.
- Papéis: `auditar_sst_api` (NOLOGIN) e `auditar_sst_native_login` (LOGIN, NOINHERIT, só `SET ROLE auditar_sst_api`), como na homologação. Senha definida pelo administrador e colocada direto nos segredos do Fly.
- Neon Auth de produção. Os 5 usuários são criados nele com acesso individual; nenhuma senha antiga é importada.
- Backup: `pg_dump` diário cifrado (`tools/backup_sst_server_v1.py`) fora do Neon, com teste de restauração antes da virada. O Neon gratuito guarda 6 h de histórico.

### 6.4 Arquivos

- Bucket R2 privado, sem domínio público, chave restrita ao bucket, criada pelo responsável e colocada direto nos segredos do Fly.
- O servidor entrega arquivos só dentro de respostas autenticadas, com SHA-256 e escopo por empresa (módulos `cloudflare-r2-*` existentes).

### 6.5 Site

- O app original compilado para web pela montagem integral do CI, com `SST_NEON_ORIGIN` igual ao endereço do servidor e epoch do ambiente.
- Pacote sem source maps, com manifesto SHA-256 (como `release/sst-web-homologacao-648045d`); o servidor confere o manifesto ao iniciar e não serve pacote divergente.

### 6.6 APK de campo

- Pacote `br.com.auditar.auditar_sst`, chave permanente (segredos `AUDITAR_ANDROID_*` já existentes no repositório `auditar-sst`), `versionCode` maior que o instalado, origem e epoch de produção.
- Workflow manual (`workflow_dispatch`) que falha sem os segredos e confere o certificado contra `AUDITAR_ANDROID_SIGNER_SHA256` (`tools/verify_android_apk_certificate_v329123.py`).
- Distribuído por `/download/` com SHA-256 e impressão digital do certificado, como no Check-in.
- Antes da virada, só APKs de homologação com outro pacote (`.homolog` ou `.neonqa`) circulam, e só em aparelhos de teste.
- **Reversão:** o caminho Apps Script continua no código do app. Se a virada precisar voltar, publica-se uma versão com `versionCode` maior apontada para o Apps Script, sem desinstalar.

### 6.7 Windows

- Mesmo app, mesma origem do servidor, instalador e portátil distribuídos por `/download/` depois do Android.

### 6.8 Virada

1. Todas as funções aprovadas na homologação, com os critérios de aceite de `deploy/web-original/README.md` e da diretriz, em Android, Windows e web.
2. Backup do sistema antigo e dos aparelhos.
3. Um aparelho piloto atualiza e trabalha uma semana; depois os demais.
4. O Apps Script fica no ar só para consulta. Desligar só com autorização, depois do aceite.
5. Pela decisão de dados: os aparelhos mantêm o histórico local; a base nova só recebe o que for feito depois da virada (epoch de produção). NCs e planos em aberto seguem no sistema antigo até fechar ou são recadastrados.

### 6.9 Custos

- Fly: o plano gratuito cobre US$ 5 de uso por mês; acima disso passa a cobrar por uso, sem desligar. Com o Check-in na mesma conta, o SST tende a passar desse valor. Liberação do custo é do responsável.
- Neon: plano gratuito por projeto (1 GB por branch nesta conta). R2: 10 GB gratuitos no Standard.

## 7. Fases

| Fase | Entrega | Aceite |
|---|---|---|
| 1 | Servidor empacotado para o Fly (entrada, ambientes, estáticos, saúde, imagem, `fly.toml`, CI de contêiner, roteiro do responsável) | Testes Node e de contêiner aprovados; homologação sobe no Fly com o banco de homologação |
| 2 | Banco de produção do zero, identidade, papéis, Neon Auth, bucket R2, backup com restauração testada | Esquema igual à homologação; preflight 22/22; restauração conferida |
| 3 | Núcleo de campo no servidor: login, empresas, Ronda, Vistoria, NC, Plano de Ação, fotos, PDFs e sincronização, em Android, Windows e web | Roteiro de homologação com empresas fictícias, três plataformas |
| 4 | Painel do Cliente original servido pelo servidor | Os 7 arquivos com SHA-1 iguais aos registrados; login de cliente |
| 5 | Minha CIPA | Roteiros CIPA aprovados |
| 6 | E-mail (Gmail) | Envio controlado ao próprio remetente |
| 7 | IA original | Política de custo e privacidade aprovada; testes com dados fictícios |
| 8 | Virada | Piloto aprovado; demais aparelhos; Apps Script só consulta |

## 8. Fica para o construtor

- Nomes finais de arquivos e módulos, desde que aditivos.
- Medir memória real e ajustar a VM.
- Como empacotar o site e o APK na imagem (pacote no repositório ou anexo de release com SHA-256 fixado).
- Lista exata de rotas liberadas em produção, por fase.

## 9. Riscos

- O repositório `auditar-sst` é público. Nunca versionar segredo; endereços de banco não são segredo, mas a configuração de produção deve continuar sem credenciais.
- Minutos de GitHub Actions: as montagens Flutter são pesadas; o repositório privado `auditar-sst2` já teve falha de alocação de executor.
- O app depende de flags de QA no transporte Neon. Ativar produção exige revisar cada caminho de rede (`docs/DIRETRIZ_MIGRACAO_SISTEMA_EXISTENTE.md`, "Entrada na interface original").
- Uma máquina só pode ter interrupção em reinício (o Check-in aceita o mesmo).
