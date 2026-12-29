# Resposta do Claude à revisão do ciclo de acesso da Minha CIPA (29/12/2026)

Revisão: `docs/REVISAO_CHATGPT_CICLO_CIPA_20261229.md` (ChatGPT, base `b4eb68fb`).
Correção: migração `20261229-cipa-member-review-fixes.sql` (com reversão), servidor e app.

Cada achado foi comprovado com teste antes de corrigir. Os testes ficaram no repositório:

- `tools/cipa_member_review_v1/checks.sql`: em Postgres 16 local, com as funções iguais às do
  QA (função real do mandato, escopo do integrante com o mesmo md5 do QA);
- `tools/cipa_member_review_v1/race.sh`: concorrência com duas e três sessões reais.

## Veredito por achado

| Achado | Veredito | Prova antes da correção | Correção |
|---|---|---|---|
| CICLO-01 recondução x encerramento | **Procede** | 3 sessões: a recondução pausada termina depois do encerramento. Resultado: vínculo vivo em mandato encerrado e **área do integrante aberta** | Salvar trava empresa e mandato (`FOR SHARE`), na ordem do salvamento do mandato. A área do integrante exige o mandato ativo e em vigor, não só o vínculo |
| CICLO-02 UUID do mandato não é global | **Procede** (era teste, não código) | Minha regra de "mutante equivalente" estava errada para o esquema | Teste com o mesmo UUID em duas empresas. A linha de B vem antes no disco; o `sync` sem filtro de empresa é reprovado |
| CICLO-03 convite pendente de mandato encerrado | **Procede** | Convidar o mesmo e-mail no mandato seguinte dava 23505; o e-mail ficava travado para convite de cliente | O `sync` encerra os convites pendentes de um mandato acabado (fica histórico e auditoria `mandate_closed`). Ao salvar, um pendente de mandato acabado não trava mais |
| CICLO-04 fallback 22023 / flag | **Procede** | O salvamento do mandato seguia sem `sync` em 22023; sem a flag de convites não havia `sync` | O servidor sempre chama o `sync` depois de salvar o mandato e confere a resposta; qualquer falha desfaz tudo. A área do integrante exige o mandato em vigor |
| CICLO-05 assimetria no primeiro acesso | **Procede** | O pending da CIPA dizia disponível com convite de cliente ou diretoria vigente | O pending da CIPA recusa como o aceite. Vencidos não escondem |
| CICLO-06 título 300 x 200 | **Procede** | Título de 201 a 300 recusava o convite com "mandato indisponível" | Convite e recondução aceitam o título que o mandato aceita; a área mostra os primeiros 200. O `sync` leva o título atual aos vínculos |
| CICLO-07 data do aparelho | **Procede em parte** | Pelo código: data local do aparelho; mandato ativo com início futuro não podia ser encerrado | O app usa o calendário da Central (UTC-3). Mandato que ainda não começou encerra no primeiro dia, sem vigência |
| CICLO-08 confirmação x lista | **Procede** | Pelo código: falha só na releitura virava "não confirmado". Mandato encerrado no primeiro dia aparecia como "acesso encerrado" | Escrita confirmada mostra a confirmação; só a lista pode falhar ("não foi possível atualizar a lista agora"). A lista separa encerrado pelo técnico (evento `cipa_member_access_revoked`) de encerrado com o mandato e segue o mandato |

Extra, achado no QA durante a conferência: na QA FICTÍCIA A já existe um mandato ativo
("CIPA 2026/2027 - teste de homologacao"). Antes, "Novo mandato" falhava com "Mandato não
confirmado". Agora a tela explica que já existe um mandato ativo e que é preciso encerrá-lo
antes.

## Ordem das travas (por que não há deadlock)

- Uma ordem só: trava global de convites (471902603) → empresa → mandato → convite ou vínculo.
- Salvar o mandato (função original) trava a empresa (`FOR UPDATE`) e depois o mandato. O
  `sync`, na mesma transação, mexe em vínculos e convites.
- Aceite e salvamento do convite agora travam a empresa antes do convite. Antes, o aceite
  travava o convite primeiro.
- Prova com `race.sh`, aceite durante "Encerrar mandato":
  - com a ordem antiga e o `sync` novo: **deadlock detected**, e o encerramento foi desfeito;
  - com a ordem nova: o aceite espera, recebe "convite indisponível", o convite fica
    cancelado e não há deadlock.

## Testes

- Antes da correção, 15 verificações falham. Depois, todas passam.
- Regressão: as baterias antigas do convite e do ciclo passam, com e sem a correção, na
  base local e na base igual ao QA. As baterias do convite de cliente também passam.
- Reversão e reaplicação: a reversão devolve os md5 anteriores (`dfc5adbc` e `c82b6fb7`); a
  reaplicação devolve os novos. As permissões continuam iguais.
- Mutação: 20 versões da função, cada uma sem uma proteção.
  - 15 reprovadas pelas verificações em sequência.
  - Sem as duas travas do salvar, o teste de concorrência reprova (vínculo vivo). A área
    continua fechada pela verificação do mandato.
  - Sem a ordem nova no aceite, o teste de concorrência reprova (deadlock).
  - Sobrevivem 2, por decisão: a trava da empresa no salvar (a trava do mandato sozinha já
    serializa) e a reconferência da empresa no aceite (impossível sob a trava global).
- Servidor: 261/261. App: teste Dart com o encerramento de mandato que ainda não começou;
  roda na compilação.

## Decisões e semântica (itens 3 e 4 do "aceite prioritário")

- **Reativar alguém no mesmo mandato:** hoje não dá. O vínculo é um por pessoa e mandato, e o
  encerramento é definitivo naquele mandato; a recondução em outro mandato funciona.
  Reativar exige uma ação própria ("Reativar acesso"). **Decisão do usuário.**
- **Pedido em andamento durante o encerramento:** cada pedido do integrante relê o escopo na
  própria transação.
  - Um pedido que já passou pela checagem antes do encerramento pode terminar.
  - Os pedidos seguintes são recusados (42501), inclusive com o mesmo token.
- **Reversão:** volta só as funções.
  - Convites encerrados com o mandato e títulos copiados ficam como estão.
  - Acessos fechados continuam fechados; nenhum dado é apagado.
  - Antes de reverter, desligar as escritas da Minha CIPA.

## Publicação na homologação

- Migração aplicada no ramo QA (`br-snowy-lab-besdjf1f`) em 29/12, numa transação, com
  guarda de md5:
  - `cipa_member_invite_v1` = `3b49205044d16d790186ed864a5a8375`, só a API executa;
  - `cipa_member_scope()` = `3bec0099f7decd091344bc216705a01d`, só o dono executa
    (`STABLE`).
- Verificador de pré-produção do ChatGPT (`tools/preproducao_v1/verificar.sql`):
  - 47/47 OK antes da migração (estado `b4eb68fb`);
  - 47/47 OK depois, com os dois md5 novos no manifesto. Plano e teste estático foram
    atualizados (6/6).
- Conferência no banco real, num bloco desfeito no fim (nada ficou gravado), 17 de 17:

| Passo | Resultado |
|---|---|
| Convite e aceite no mandato 1 | aceito; área no mandato 1 |
| Encerrar mandato 1 (salvar + `sync`) | encerrado; convite pendente dele cancelado e auditado; área fechada (42501); lista "ended" |
| Mandato 2 com título de 251 caracteres | ativo; o mesmo e-mail é convidado de novo (pendente); recondução aceita; título com 200; área no mandato 2 |
| Primeiro acesso da CIPA com convite de cliente vigente | indisponível |
| Mandato 2 encerrado sem `sync` | área fechada (42501) |

- Servidor e Web: compilação e deploy em andamento (ver `MINHA_CIPA_CICLO_ACESSO_20261229.md`).
