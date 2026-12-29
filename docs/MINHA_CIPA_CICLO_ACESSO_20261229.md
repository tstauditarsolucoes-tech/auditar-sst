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
- Servidor (`cipa-staff-runtime.mjs`):
  - nova rota `POST /api/v1/cipa/staff/companies/:c/mandates/:m/members/:id/revoke`;
  - o corpo é exatamente `{}`, mandato e integrante vêm do endereço;
  - roda depois da checagem de escopo do técnico, na mesma transação;
  - conflito vira 409 `member_unavailable`.
- App do técnico (Web, Android e Windows), tela *Consultar Minha CIPA*:
  - botão **Encerrar acesso** com confirmação nos integrantes com acesso;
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
  - mutação: 16 versões da função, cada uma sem uma proteção, todas reprovadas pelos testes.
- Servidor: 260/260 (lista do Dockerfile), com o teste novo da rota.
- App: teste Dart de recondução e de encerrar acesso, com recusa de pedidos inválidos antes
  de sair do aparelho.
- Compilação Web 52444798595 falhou: o nome do método colidiu com o do app original.
  Corrigido em `c346b878` e recompilado.

## Publicação

(preenchido abaixo depois das compilações e da migração)

## Roteiro de teste do usuário (homologação)

1. No Auditar SST (Web, Android ou Windows), como técnico da **QA FICTÍCIA A**:
   - abrir CIPA → *Consultar Minha CIPA*;
   - usar o mandato em vigor ou criar um em **Novo mandato**.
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
   - criar um **Novo mandato** em vigor;
   - em **Convidar integrante**, escolher o mesmo trabalhador e o mesmo e-mail;
   - a tela deve dizer que o integrante foi reconduzido;
   - no app, ele entra com a mesma senha e vê o novo mandato.
