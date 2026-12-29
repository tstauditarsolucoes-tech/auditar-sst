# Minha CIPA — ciclo de acesso do integrante (29/12/2026)

## O que faltava

- O técnico não tinha como encerrar o acesso de um integrante antes do fim do mandato.
  - Só o convite gravava o vínculo (`cipa_member_links`), e nada o desativava.
  - Era o achado CIPA-02 da revisão do ChatGPT.
- Quem já tinha conta não entrava no mandato seguinte: o convite recusava conta
  existente. Isso quebrava a renovação anual da CIPA.
- Um convite pendente vencido travava um novo convite para o mesmo e-mail ou trabalhador
  (CIPA-05).
- Faltava a regra entre tipos de convite (CIPA-01, lado da CIPA):
  - ao salvar, o convite da CIPA não recusava convite pendente da diretoria;
  - o convite de cliente vencido ainda travava;
  - ao aceitar, nada recusava um convite de outro tipo criado depois.

## O que mudou

- Migração `20261229-cipa-member-access-lifecycle.sql`, com reversão. Ela troca só a função
  `cipa_member_invite_v1`: mesma assinatura e nenhuma tabela nova.
  - **Encerrar acesso** (`revoke`):
    - feito pelo técnico ou pela ADM da empresa, para um integrante com vínculo ativo
      naquele mandato;
    - o vínculo fica inativo e o evento `cipa_member_access_revoked` é auditado;
    - a área do integrante fecha na hora, porque toda função do integrante passa por
      `cipa_member_scope()`;
    - presenças, assinaturas e registros continuam guardados.
  - **Recondução** (`save` com e-mail que já tem conta):
    - vale só para conta de integrante da CIPA desta empresa, com o mesmo trabalhador;
    - a conta não pode ter acesso ao SST, de cliente ou de diretoria; precisa ser
      verificada, não bloqueada e não pode estar no mesmo mandato;
    - não pode haver vínculo vigente em outra empresa;
    - cria o vínculo e o perfil do novo mandato na hora, sem novo primeiro acesso;
    - o vínculo anterior que se sobrepõe termina na véspera do novo mandato;
    - fica registrada como convite aceito e auditada com `renewal: true`.
  - Convite pendente vencido do mesmo e-mail ou trabalhador vira cancelado. O registro fica
    como histórico.
  - Ao salvar e ao aceitar, a função recusa e-mail com convite pendente e no prazo de
    cliente ou da diretoria.
  - A lista mostra a situação de cada integrante: `active`, `scheduled`, `ended` ou
    `revoked`.
  - **Vínculos acompanham o mandato** (`sync`):
    - o servidor chama logo depois de salvar o mandato, na mesma transação;
    - mandato encerrado: os vínculos terminam na véspera, e o integrante perde o acesso na
      hora (um vínculo que começou hoje fica inativo);
    - datas alteradas: os vínculos ficam dentro do novo período;
    - prorrogação de mandato em vigor: estende os vínculos que não foram seguidos por um
      vínculo posterior da mesma pessoa na empresa.
- Servidor (`cipa-staff-runtime.mjs`):
  - nova rota `POST /api/v1/cipa/staff/companies/:c/mandates/:m/members/:id/revoke`;
  - o corpo é exatamente `{}`, mandato e integrante vêm do endereço;
  - roda depois da checagem de escopo do técnico, na mesma transação;
  - conflito vira 409 `member_unavailable`;
  - ao salvar um mandato (`PUT mandates/:m`), chama o `sync` num ponto de salvamento. Se a
    função ainda for a antiga (código 22023), o mandato é salvo sem o `sync`; qualquer
    outro erro desfaz tudo.
- App do técnico (Web, Android e Windows), tela *Consultar Minha CIPA*:
  - botão **Encerrar acesso** com confirmação nos integrantes com acesso;
  - botão **Encerrar mandato** com confirmação no mandato ativo:
    - encerra hoje, ou na data de fim se ela já passou;
    - só pode haver um mandato ativo por estabelecimento, então o mandato atual precisa
      ser encerrado antes de criar o seguinte;
  - situação de cada um: acesso ativo, a partir do início do mandato, mandato encerrado ou
    acesso encerrado;
  - mensagem de recondução;
  - o método novo se chama `cipaEndMemberAccess`. O app original já tinha um
    `cipaRevokeMemberAccess`, uma ferramenta só para ADM com o código digitado à mão, que
    continua como está.

## Testes

- SQL em Postgres 16 local:
  - a bateria antiga do convite passa com a função nova;
  - a bateria nova (`tools/cipa_member_lifecycle_v1/checks.sql`) cobre encerrar,
    reconduzir, convite vencido, regra entre tipos de convite, reversão e reaplicação;
  - a bateria nova falha na função antiga, como esperado;
  - mutação: 16 versões da função, cada uma sem uma proteção, todas reprovadas pelos testes;
  - mutação do `sync`: 4 versões reprovadas. A versão sem o filtro de empresa no mandato
    passa, mas é equivalente na prática: o id do mandato é único e as atualizações dos
    vínculos já filtram a empresa.
- Servidor: 261/261 (lista do Dockerfile), com os testes novos da rota e do `sync` depois
  de salvar o mandato.
- App: testes Dart de recondução, de encerrar acesso e de encerrar mandato, com recusa de
  pedidos inválidos antes de sair do aparelho.
- Compilação Web 52444798595 falhou: o nome do método colidiu com o do app original.
  Corrigido em `c346b878` e recompilado.

## Publicação

- Compilação Web 52445125035 (sucesso): release `05c64e5f` a partir de `c346b878`
  (encerrar acesso e recondução, ainda sem o `sync` e sem Encerrar mandato).
- Deploy Fly 2566254 (`auditar-sst-qa`): saúde 200, banco e R2 prontos, sonda pronta.
- Migração aplicada no ramo QA (`br-snowy-lab-besdjf1f`) depois do deploy, numa transação:
  - md5 da função `dfc5adbcced6f9ec555a024acfe0d055`, igual ao testado localmente;
  - SECURITY DEFINER; só a API executa; execução pública negada; tabela privada;
  - 0 convites e 0 vínculos na homologação naquele momento.
- Conferência no servidor publicado, depois da migração:
  - encerrar acesso sem token → 401; com token inválido → 401;
  - técnico de teste na empresa A: lista do mandato → ok;
  - encerrar integrante inexistente → recusado (23505, 409 na rota);
  - `sync` de mandato inexistente → ok, sem mudança;
  - sem ator → 42501 (encerrar e `sync`); modo desconhecido → 22023.
- Compilação Web 52446513893 (sucesso): release `5e81931f` a partir de `641d0f95`, com o
  `sync` no servidor e o botão Encerrar mandato. Teste Dart da Minha CIPA: 5 de 5.
- Deploy Fly 2566283 (`auditar-sst-qa`, release `5e81931f`):
  - saúde 200, banco e R2 prontos, sonda pronta;
  - manifesto e candidato Web `641d0f95`;
  - o servidor tem a rota de encerrar acesso e o `sync`;
  - a Web do técnico tem Encerrar acesso e Encerrar mandato;
  - `/` e `/minha-cipa` respondem 200.

### Ciclo completo no banco real da homologação, desfeito no fim

Num único bloco SQL no ramo QA, com as funções publicadas e o técnico de teste da empresa
TESTE ISOLADO - A. O bloco termina com um erro de propósito, então nada fica gravado.
Depois dele, a contagem de convites, vínculos, mandatos, trabalhadores de teste, contas de
teste e eventos da CIPA continuou 0.

| Passo | Resultado |
|---|---|
| Mandato 1 ativo (começou há 30 dias) e 2 convites | ativo; 2 pendentes |
| Consulta do primeiro acesso | disponível, com o nome do trabalhador |
| Aceite das 2 contas (e-mail verificado, senha, sem sessão aberta) | aceitos; o integrante entra no mandato 1 |
| Lista do técnico | os 2 com acesso ativo |
| Encerrar acesso do integrante 1 | encerrado; repetir → recusado (23505); o integrante 1 fica sem acesso (42501) |
| Encerrar mandato 1 hoje + `sync` | encerrado; o integrante 2 perde o acesso na hora (42501) |
| Lista do mandato 1 | integrante 1 `revoked`, integrante 2 `ended` |
| Mandato 2 a partir de hoje, mesmo estabelecimento | ativo; um terceiro mandato ativo no mesmo estabelecimento → recusado (23505) |
| Recondução dos 2 no mandato 2 | aceitos com `renewed: true`, sem novo primeiro acesso; os 2 entram no mandato 2 |
| Prorrogar o mandato 2 em 30 dias + `sync` | os vínculos do mandato 2 acompanham a nova data |

Vínculos no fim: mandato 2 dos dois de hoje até +394 dias, ativos; mandato 1 do integrante 2
até ontem; mandato 1 do integrante 1 inativo.

### Apps do técnico (Android e Windows)

- Execução 52445540568 (`6e8b767a`, sem Encerrar mandato): sucesso; teste da Minha CIPA
  4 de 4 no Android e no Windows.
- Execução 52446517817 (branch `qa/sst-native-fly-20261228`, commit `b4d6cd76`): sucesso.
  - Os arquivos do app da Minha CIPA são idênticos aos da Web publicada.
  - Teste da Minha CIPA 5 de 5 no Android e no Windows, com recondução, encerrar acesso e
    encerrar mandato.
  - APK release assinado com o certificado de homologação; o workflow conferiu a impressão
    digital.
  - Artefatos: `android-flyqa-release-assinado` (61 MB) e `windows-flyqa-release-completo`
    (22 MB), mais as versões de depuração. Disponíveis até 11/01.
- App Minha CIPA do integrante: sem mudança. Continua o APK da execução 52425515385
  (`android-minha-cipa-flyqa-assinado`, disponível até 11/01).

## Pendências

- Teste do usuário pelo roteiro abaixo, na Web e nos apps (Android e Windows do técnico e
  Minha CIPA do integrante).
- ~~Lado do cliente da regra entre tipos de convite~~: feito pelo ChatGPT (`f873e2c9`),
  integrado e publicado na homologação em 29/12. Ver
  `INTEGRACAO_CHATGPT_CONVITE_CLIENTE_20261229.md`.
- Produção: nada foi publicado. A Minha CIPA continua só na homologação até a homologação
  completa e a autorização.

## Roteiro de teste do usuário (homologação)

1. No Auditar SST (Web, Android ou Windows), como técnico da **QA FICTÍCIA A**:
   - cadastrar um trabalhador de teste e sincronizar. Na Central essa empresa ainda não
     tem trabalhador, e o convite só aceita trabalhador sincronizado;
   - abrir CIPA → *Consultar Minha CIPA*;
   - selecionar o mandato que já existe, "CIPA 2026/2027 - teste de homologacao" (ativo
     desde 01/12). Só pode haver um mandato ativo; para começar do zero, tocar em
     **Encerrar mandato** nele e depois criar o novo em **Novo mandato**, começando hoje.
     (Corrigido em 29/12: a versão anterior deste roteiro mandava criar um novo mandato
     direto, o que a Central recusa.)
2. **Convidar integrante**:
   - escolher um trabalhador;
   - usar um e-mail seu que não tenha conta;
   - registrar.
3. No celular, instalar o app **Minha CIPA** (APK de homologação) ou abrir
   `https://auditar-sst-qa.fly.dev/minha-cipa`.
   - Fazer o **Primeiro acesso**: código por e-mail e criação da senha.
   - Entrar e conferir a área do integrante.
4. De volta à tela do técnico, o integrante aparece com **Acesso ativo**.
   - Tocar em **Encerrar acesso** e confirmar.
   - No app, a próxima ação do integrante deve ser recusada.
5. Recondução:
   - no mandato atual, tocar em **Encerrar mandato** e confirmar. Só pode haver um mandato
     ativo por estabelecimento. Quem ainda tinha acesso perde na hora;
   - criar um **Novo mandato** que comece hoje;
   - em **Convidar integrante**, escolher o mesmo trabalhador e o mesmo e-mail;
   - a tela deve dizer que o integrante foi reconduzido;
   - no app, ele entra com a mesma senha e vê o novo mandato.
