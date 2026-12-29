# Minha CIPA no Fly — convite, primeiro acesso e área do integrante (homologação, 28/12/2026)

## O que muda

- **Integrante:** usa a Minha CIPA em `https://auditar-sst-qa.fly.dev/minha-cipa`. É
  o mesmo aplicativo Web original, que abre direto na tela do integrante. Ele
  vê e faz só o que é dele na CIPA da empresa (reuniões que valida, atas,
  vistorias e ações atribuídas, orientações, foto de perfil).
- **Técnico (ou ADM):** na CIPA da empresa → *Consultar Minha CIPA*:
  - **Novo mandato**: título, início, fim e se está em vigor;
  - **Convidar integrante**: trabalhador cadastrado na empresa, e-mail pessoal, função,
    representação e cargo;
  - **Lista de convites** (pendente, vencido, acesso criado) com **cancelamento**.
- **Primeiro acesso:** o integrante abre `/minha-cipa/primeiro-acesso` (ou o botão
  *Primeiro acesso: criar minha senha* na tela da Minha CIPA), recebe o código no e-mail,
  confirma e cria a senha. Ao salvar a senha, o acesso é liberado na hora.
- O convite vale 14 dias e dá acesso **somente** à Minha CIPA daquela empresa e daquele
  mandato. Ele não dá acesso ao Auditar SST, ao Painel do Cliente ou a outra empresa.

## Central (Neon, ramo de homologação `br-snowy-lab-besdjf1f`)

- Migração `central_neon/migrations/20261228-cipa-member-invite.sql`.
  - Reversão: `...-rollback.sql`. Apaga só os convites; os integrantes já aceitos
    continuam.
- Tabela privada `cipa_member_invites_v1` e função `cipa_member_invite_v1(text,uuid,jsonb)`.
  - A função é SECURITY DEFINER e só o papel da API a executa.
- Modos da função:
  - `save`, `list` e `cancel`: equipe da empresa (técnico ou ADM com acesso);
  - `pending`: consulta do servidor no primeiro acesso, sem ator;
  - `accept`: a própria conta do provedor.
- Regras do convite:
  - O mandato precisa estar ativo e em vigor hoje.
  - O trabalhador precisa existir na Central (sincronizado pelo app).
  - Cada e-mail e cada trabalhador só podem ter um convite pendente.
  - Não convida e-mail que já tem conta no sistema nem e-mail com convite de cliente
    pendente.
- Aceite: exige e-mail verificado, senha criada, nenhuma sessão aberta antes da troca de
  senha e o convite pendente e no prazo. O aceite cria:
  - a identidade, com o nome do trabalhador (nunca o do e-mail);
  - o vínculo do mandato e o perfil;
  - um evento de auditoria.
- Verificações locais (Postgres 16) em `tools/cipa_member_invite_v1/`:
  - ciclo migrar → reverter → migrar → reaplicar;
  - mutantes eliminados (sessão aberta, equipe, nome, convite de cliente, prazo, e-mail
    verificado).
- md5 da função testada localmente: `2431089be05ea6cad23be3a8644b5e01`.

## Servidor do Fly (`auditar-sst-qa`)

Interruptores de homologação: `SST_CIPA_MEMBER_QA`, `SST_CIPA_MEMBER_WRITE_QA` e
`SST_CIPA_MEMBER_INVITE_QA`. Valem só no app QA.

- **Primeiro acesso** (`first-access-runtime.mjs`):
  - O convite de cliente vem primeiro; o da CIPA só com o interruptor ligado.
  - O tipo decide a função de aceite.
  - Se o tipo muda depois de criar a conta no provedor, a operação falha fechada.
  - A página da CIPA fica em `/minha-cipa/primeiro-acesso`.
- **Técnico** (`cipa-staff-runtime.mjs`):
  - Rotas novas:
    - `mandates/:m` (PUT);
    - `mandates/:m/member-invites` (GET e POST);
    - `member-invites/:id/cancel` (POST).
  - Cada chamada repete a checagem de equipe na mesma transação.
- **Integrante** (`cipa-member-runtime.mjs`): painel `/api/v1/cipa/member/dashboard` e as
  rotas do integrante.
  - Em cada pedido, o escopo do próprio integrante é relido na mesma transação. Só
    passam:
    - a empresa, o mandato e o perfil dele;
    - os itens atribuídos a ele.
  - O roteador e o SQL originais conferem o resto.
- **Estágio HTTP:**
  - aceita escritas JSON do integrante;
  - deixa sair o PDF da ata e as fotos de correção só depois de conferir o tipo, o
    tamanho e o hash.
- **Sonda de prontidão:** aceita a tabela e a função do convite ausentes, ou presentes
  com permissões privadas.
- Testes do servidor: 231/231 (lista do Dockerfile).
  - O trecho novo da sonda foi executado em Postgres real: ausente → `t`, privado → `t`,
    concessão vazada → `f`, execução pública → `f`.

## App (cadeia Web)

- Patch `tools/patch_original_minha_cipa_fly_v1.py`. Cada âncora deve casar uma vez, e as
  quebras de linha originais são mantidas.
  - `NeonDeviceAuth`: `cipaCreateMandate`, `cipaMemberInvites`, `cipaInviteMember`,
    `cipaCancelMemberInvite`.
  - Tela do técnico: Novo mandato, Convidar integrante e lista de convites com
    cancelamento.
  - `main.dart`: em `/minha-cipa`, a Web abre a entrada do integrante (título
    *Minha CIPA • Auditar*).
  - Entrada do integrante: botão de primeiro acesso.
- Compilação com `SST_CIPA_MEMBER_ORIGINAL_QA=true` e `SST_CIPA_MEMBER_INVITE_QA=true`.
- Checagem rápida (`check-minha-cipa-fly.yml`), execução 52374396249: análise sem erros
  e 12 testes aprovados (3 novos e 9 da sincronização).

## Publicado na homologação (28/12/2026)

- Compilação Web 52374807353 (sucesso): release `dbecad69` a partir de `98e13c82`.
- Deploy Fly 2564097 (`auditar-sst-qa`, release `dbecad69`): saúde 200, banco e R2 prontos.
  - `/minha-cipa` e `/minha-cipa/primeiro-acesso` respondem 200 (HTML).
  - O painel do integrante sem token responde 401.
- Migração aplicada no ramo QA depois do deploy, numa transação.
  - md5 da função `2431089be05ea6cad23be3a8644b5e01` (igual ao testado localmente).
  - SECURITY DEFINER; só a API executa; tabela privada com RLS; 0 convites.
- A saúde continua 200 depois da migração.

### Conferência no servidor publicado (28/12, noite)

- Pela cadeia real (estágio, identidade, primeiro acesso, SQL), no navegador:
  - um e-mail sem convite em `/minha-cipa/primeiro-acesso` recebe "Primeiro acesso não
    disponível...";
  - nada é enviado ao provedor.
- `/minha-cipa` mostra a entrada original do integrante com o tema Auditar e o botão de
  primeiro acesso.
- No servidor QA, com o técnico de teste (verificação de token simulada; banco real):
  - listar convites → 200;
  - convidar sem mandato ou trabalhador válido → 403;
  - cancelar convite inexistente → 409;
  - painel e rota de integrante para quem não é integrante → 403.
- Leitura direta da tabela de convites pelo papel do servidor → permissão negada (a
  tabela só é acessível pela função).

## App Android do integrante (Minha CIPA)

- App separado: pacote `br.com.auditar.minhacipa.flyqa`, nome "Minha CIPA".
  - Projeto Flutter limpo, só com o módulo original da Minha CIPA, a marca e o tema
    originais.
  - Nenhum código do técnico: banco local, sessão do aparelho e sincronização ficam de
    fora; o script de montagem confere isso.
- Aponta para `https://auditar-sst-qa.fly.dev`. Tem o botão de primeiro acesso. Os
  rascunhos ficam fora do backup na nuvem.
- Montagem: `tools/stage_minha_cipa_android_fly_v1.py`. Workflow:
  `build-minha-cipa-android-fly-qa.yml` (branch `qa/minha-cipa-android-fly-20261228`).
- Execução 52425515385 (sucesso):
  - análise sem erros; teste da tela aprovado;
  - APK release de 56,4 MB, assinado com o certificado de homologação (impressão digital
    conferida);
  - o endereço do Fly e a página de primeiro acesso estão no binário.
  - Artefato: `android-minha-cipa-flyqa-assinado` (14 dias).

## Gestão pelo técnico nos apps Android e Windows

- Os apps nativos de homologação do técnico já tinham a tela *Consultar Minha CIPA*. Ela
  entra pela mesma integração QA (`patch_neon_original_entry_qa_v1`).
- O patch agora roda também com `--staff-only`: só a sessão do técnico, a tela de
  consulta e o teste.
  - Com isso entram Novo mandato, Convidar integrante e a lista de convites, como na
    Web.
  - A entrada e o login nativos não mudam.
- `build-sst-native-fly-qa.yml`:
  - aplica o patch depois dos documentos técnicos;
  - roda `sst_minha_cipa_fly_v1_test.dart`;
  - liga `SST_CIPA_MEMBER_INVITE_QA=true` nas compilações Android e Windows (debug e
    release).
- Execução 52430011414 (branch `qa/sst-native-fly-20261228`, commit `8d658add`): sucesso.
  - O patch aplicou nos dois apps, sem erro de análise.
  - O teste da Minha CIPA passou no Android e no Windows (3 de 3 em cada).
  - APK release assinado, com a impressão digital conferida.
  - Artefatos: `android-flyqa-release-assinado` e `windows-flyqa-release-completo` (mais as
    versões de depuração).

## Roteiro de teste (homologação)

1. Entrar no Auditar SST Web com o técnico, na empresa **QA FICTÍCIA A**:
   - cadastrar um trabalhador de teste;
   - sincronizar.
2. CIPA da empresa → **Consultar Minha CIPA** → Consultar mandatos:
   - usar o mandato de teste ou criar um em **Novo mandato**;
   - selecionar o mandato.
3. Em **Integrantes** → **Convidar integrante**:
   - escolher o trabalhador;
   - informar um e-mail seu que não tenha conta no sistema;
   - escolher a função;
   - marcar a conferência e registrar.
4. Abrir `https://auditar-sst-qa.fly.dev/minha-cipa/primeiro-acesso` com esse e-mail:
   - enviar o código;
   - confirmar;
   - pedir o código da senha;
   - criar a senha.
5. Abrir `https://auditar-sst-qa.fly.dev/minha-cipa` e entrar com o e-mail e a senha.

## Pendências

- Instalar o app Android da Minha CIPA num celular e repetir o passo 5 do roteiro nele.
- Atualizado em 29/12 (`MINHA_CIPA_CICLO_ACESSO_20261229.md`): encerrar acesso, encerrar
  mandato, recondução e convite vencido estão feitos.
- Ainda falta o lado do cliente da regra entre tipos de convite (tarefa do ChatGPT,
  CIPA-01/05 em `original_client_invite_v1`):
  - hoje o convite de cliente não recusa um e-mail com convite pendente da CIPA;
  - se os dois ficam pendentes, o primeiro acesso recusa os dois até um ser cancelado ou
    vencer. Nenhum perfil é escolhido pela pessoa.
