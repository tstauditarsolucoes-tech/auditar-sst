# Integração da entrega do ChatGPT — convite de cliente (29/12/2026)

Entrega: branch `qa/chatgpt-convites`, commit `f873e2c9`, base `378b068f`. Descrição do
ChatGPT em `docs/CHATGPT_CONVITE_CLIENTE_20261229.md`.

## O que a entrega faz

- Troca só a função `original_client_invite_v1(text,uuid,jsonb)`: mesma assinatura,
  SECURITY DEFINER, search_path e permissões. Nenhuma tabela nova.
- Regra entre tipos de convite, lado do cliente (CIPA-01):
  - salvar recusa (23505 `invitation conflict`) e-mail com convite pendente e no prazo da
    Minha CIPA ou da diretoria;
  - a consulta do primeiro acesso não mostra o convite de cliente nesse caso;
  - o aceite é recusado nesse caso, mesmo para registros anteriores à migração.
- Convite vencido (CIPA-05, lado do cliente):
  - ao salvar o mesmo e-mail, o vencido vira `cancelled` e fica como histórico, e um
    convite novo é criado com outro ID;
  - antes, o vencido era reaproveitado no lugar.
- Salvar e cancelar pegam a trava compartilhada 471902603 antes das travas de linha, na
  mesma ordem das outras funções.
- A reversão restaura a função anterior byte a byte e não reabre vencidos já substituídos.

## Revisão

- O diff da função é pequeno e focado. A reversão é idêntica à função de 20261228 (md5
  `95caaaf962d07091ab28a9ad32bc6004`).
- Ordem das travas: `original_registration_lock_scope_v1` já pega a trava 471902603 antes
  das linhas. A trava explícita no salvar é redundante, mas não inverte a ordem. No
  cancelar, a trava passou a vir antes da linha, como no salvar.
- A tabela tem índice único de e-mail pendente. A limpeza dos vencidos roda antes da
  inserção, então o índice continua satisfeito.
- **Achado (corrigido pelo Claude):** o painel ADM não conhecia `invitation conflict` e
  mostrava "Limite atingido ou operação já registrada". Agora mostra "Este e-mail já tem um
  convite pendente da Minha CIPA ou da diretoria. Cancele o outro convite ou use outro
  e-mail." (`fly_sst_prod/original-panel-actions.mjs`, com teste que falhou antes da
  correção).
- **Decisão mantida:** sem ID, um convite vencido de empresa fora do escopo do ADM é
  encerrado como histórico ao salvar o mesmo e-mail. Com o ID explícito, o escopo é
  exigido. É o comportamento documentado pelo ChatGPT. O vencido já não podia ser aceito,
  e nada dele é mostrado.

## Testes (Postgres 16 local)

- Bateria do ChatGPT (`tools/client_invite_conflicts_v1/checks.sql`): passa como entregue
  (CIPA de 20261228) e também com a função atual da CIPA (`dfc5adbc…`).
- Baterias da Minha CIPA (`cipa_member_invite_v1` e `cipa_member_lifecycle_v1`), com a
  tabela real da diretoria: passam antes e depois da migração do cliente.
- Checagens novas do Claude (`tools/client_invite_conflicts_v1/claude-checks.sql`):
  - diretoria pendente esconde o convite de cliente e barra o aceite;
  - CIPA ou diretoria vencidas não escondem nem barram;
  - convite em empresa fora do escopo do ADM não é movido nem trocado pelo ID; sem o ID, o
    vencido é encerrado como histórico;
  - editar um convite vivo, com ou sem o ID, mantém o mesmo ID e pendente;
  - ID vencido salvo com outro e-mail é encerrado e substituído;
  - convite de cliente criado pela função nova barra o convite da Minha CIPA.
  - Elas falham na função antiga, como esperado.
- Mutação: 19 versões da função, cada uma sem uma proteção.
  - A bateria do ChatGPT reprovou 11. Com as checagens do Claude, 17.
  - Sobrevivem 2, aceitas: sem a trava explícita no salvar (equivalente, a mesma trava vem
    logo depois) e sem a trava no cancelar (só aparece com concorrência).
- Concorrência real, com duas sessões no mesmo e-mail:
  - CIPA primeiro, cliente depois: o cliente espera a trava cerca de 2 s e recebe 23505;
  - cliente primeiro, CIPA depois: a CIPA espera e recebe 23505;
  - no fim, só o primeiro convite de cada caso existe.
- Servidor: 261/261 (lista do Dockerfile); testes indicados pelo ChatGPT: 13/13.

## Publicação na homologação

- Merge `30c3662b` e ajuste `b4eb68fb` na branch `qa/sst-fly-painel-completo-20261225`.
- Antes da migração, no ramo QA: função do cliente com o md5 anterior esperado; 0 convites
  de cliente, da CIPA e da diretoria.
- Migração aplicada no ramo QA (`br-snowy-lab-besdjf1f`), numa transação:
  - md5 `b769c9bedc3b59e3cc1a51a945f2665b`, igual ao da entrega;
  - SECURITY DEFINER; só a API executa; execução pública negada; tabela privada;
  - função da CIPA inalterada (`dfc5adbcced6f9ec555a024acfe0d055`).
- Conferência no banco real, num bloco desfeito no fim (nada ficou gravado):

| Caso | Resultado |
|---|---|
| Convite da CIPA, depois convite de cliente no mesmo e-mail | cliente recusado (`invitation conflict`) |
| Convite de cliente, depois convite da CIPA no mesmo e-mail | CIPA recusada (`invitation conflict`) |
| Convite de cliente vencido salvo de novo | ID novo; o antigo fica `cancelled` |
| Cliente e diretoria pendentes no mesmo e-mail | primeiro acesso indisponível; aceite recusado |
| Depois de cancelar a diretoria | aceite do cliente funciona |

- Deploy Fly 2567673 (`auditar-sst-qa`, commit `b4eb68fb`, só o servidor mudou):
  - saúde 200, banco e R2 prontos; a sonda de prontidão aceita a função nova;
  - a mensagem nova do conflito está no servidor publicado;
  - Web do técnico inalterada (`641d0f95`), com Encerrar acesso e Encerrar mandato;
  - `/minha-cipa` e `/primeiro-acesso` respondem 200.

## Pendências

- Nenhuma da entrega. A regra entre tipos de convite agora vale nos três lados: cliente,
  Minha CIPA e diretoria.
- Produção: nada publicado.
