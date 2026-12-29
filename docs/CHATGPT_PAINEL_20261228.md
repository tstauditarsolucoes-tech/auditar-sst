# Auditar SST — entrega do painel original para integração (28/12/2026)

**Continuação:** a implementação de arquivos e registros manuais para ADM global na homologação está descrita em [CHATGPT_GRUPOS_ARQUIVOS_20261228.md](CHATGPT_GRUPOS_ARQUIVOS_20261228.md). Os estados abaixo registram a primeira entrega, anterior a esse complemento.

**Branch exclusiva:** `qa/chatgpt-painel`. Base: `97278c3222d5067b61335643f6fd2eca4dfbe442` (Claude).
Esta entrega não é publicação: o Claude integra, compila, executa as migrações e publica somente na homologação. Não houve push na branch de build, release ou produção, execução de Actions, mudança de dados, configuração de Fly ou migração por ChatGPT. As consultas ao Neon se limitaram a definições, constraints e permissões de funções na branch QA `br-snowy-lab-besdjf1f`, sem consultar registros de empresas.

## Código

- **Cancelar convite:** botão na listagem original da Central ADM, exclusivamente em convite pendente (inclusive vencido). Confirmação, bloqueio durante envio e atualização da lista. A ação `clientPortalAdminCancelClientInvite` aceita somente identificador `convite:UUID`; chama a função existente `original_client_invite_v1('cancel',...)`. Não desativa usuários existentes nem convites aceitos.
- **Excluir registro de gestão:** botão na lista de agenda, documentos, ocorrências e solicitações, exclusivo da ADM; pede confirmação. A ação `clientPortalAdminDeleteManagementRecord` exige empresa, id do registro, tipo e revisão `updatedAt` original. A migração `20261228-original-panel-management-archive.sql` guarda `archived_at/archived_by`, não apaga o conteúdo nem altera o autor/data da última edição. Exclusão repetida é idempotente; edição posterior e registro de outra empresa são recusados, revisão desatualizada retorna conflito. O limite diário de solicitações continua contando as arquivadas. A reversão desativa novas exclusões sem reexpor ou apagar histórico.
- **Grupos e unidades:** cadastro e edição originais (`agSaveGroup`, `agSaveUnit`) ligados às funções já existentes, com booleano normalizado, CNPJ e vínculo validados. `agGroupRollup`: usa catálogo administrativo e painéis ativos/visíveis; exige ADM global, limita 200 unidades, agrega somente empresas vinculadas, mantém indicadores sem fonte como desconhecidos (—), não confunde data de sincronização com data da vistoria. Atividades recentes cobrem até 12 inspeções por unidade, não todo o período. Os contadores de ocorrências/solicitações ficam desconhecidos se a lista atingiu seu limite ou se a situação livre não for reconhecida. `agUnitPortalData`: valida unidade existente e vínculo, retorna dados da empresa com `agUnitId` e configurações/registros normais; unidade sem vínculo tem visualização sem dados do app. Painel arquivado/inativo não pode ser reaberto como atalho por grupo.
- `agUnitCompanyLogo`: valida a unidade e usa as iniciais; a central não tem armazenagem de logotipo por unidade.
- PDF externo publicado da empresa: `agUnitPublishedPdfList`, `agUnitPublishedPdfFile`, `agGetPanelPdf` verificam ADM global, unidade ativa/vínculo, inspeção publicada e id do arquivo, checksum e assinatura PDF. Reutilizam o acesso de equipe a relatórios externos. **A biblioteca R2 do aplicativo continua exclusiva do cliente na atual camada de acesso.** A consulta do grupo indica que é parcial e não oferece arquivo de app que a ADM não consegue baixar legitimamente. O fluxo de PDFs/fotos do cliente individual foi mantido.
- `agGetFile`: valida sessão administrativa/argumentos e retorna indisponível para arquivo manual. O catálogo PostgreSQL `business_catalog()` retorna literalmente `visits/actions/cipa/users=[]`; não existe associação manual que autorize abrir esse arquivo. Não é possível completar a integração de arquivos manuais sem o contrato de persistência/vínculo e autorização. Não confundir com PDFs e fotografias das vistorias publicadas pelo app. Botões de funções manuais ainda não integradas mostram aviso, em vez de simular êxito. Cadastro de acesso de diretoria, importação CSV, sincronização de grupos, configuração por grupo, visitas/pendências/CIPA manuais continuam pendentes.
- A interface original segue intacta como fonte; os patches com correspondência única ficam em `original-panel-actions.mjs`. A compilação do Claude deve validar as âncoras e o fluxo visual.

## Testes locais

Comando executado no conjunto de arquivos recuperados + base de regressão local (sem Flutter/Actions):

```sh
node --test fly_sst_prod/original-panel-actions.test.mjs \
  fly_sst_prod/original-panel-runtime.test.mjs \
  central_neon/legacy-read-router-v1.test.mjs \
  central_neon/original-ui-candidate-v1.test.mjs
```

**53/53 passaram**, inclusive: bloqueio a clientes/técnicos/ADM não global, id inválido, grupo de outra empresa, registro com revisão antiga e cancelamento de convite aceito (simulações da resposta do banco), painel arquivado, unidade sem vínculo, PDF externo rascunho, hash incorreto; parsing JS da página servida, patches e regressão de downloads já existente. Não são testes ponta a ponta de um navegador ou banco em homologação. O banco PostgreSQL não estava instalado no executor; **os novos SQLs não foram executados**. Não contabilizar os testes simulados como homologação real.

## Claude: integração e teste antes de publicar

1. Compare a branch exclusiva com o seu HEAD atual; cherry-pick/merge apenas depois de revisar conflitos. Não alterar o código dos aplicativos nativos nesta entrega.
2. Em PostgreSQL 16 local descartável, em uma única sessão psql com `ON_ERROR_STOP=1`, executar na ordem:
   - `tools/panel_management_v1/stub.sql`
   - `central_neon/migrations/20261228-original-panel-management.sql`
   - `central_neon/migrations/20261228-original-panel-management-archive.sql`
   - `tools/panel_management_v1/checks.sql`
   - `tools/panel_management_v1/archive-checks.sql`
   - `central_neon/migrations/20261228-original-panel-management-archive-rollback.sql`
   - `tools/panel_management_v1/archive-rollback-checks.sql`
   - reaplicar `20261228-original-panel-management-archive.sql` e conferir que arquivos continuam ocultos.
   Testar concorrência de edição/exclusão em duas sessões, idempotência, privilégio da API, cliente A/B e função antiga de cancelamento. A reversão conserva as colunas e o filtro; não restaurar versão histórica da função que incluiria registros arquivados.
3. Depois de todos os testes locais, gerar uma release QA no fluxo já combinado. Publicar servidor antes da migração, aplicar somente em branch Neon QA identificada no cabeçalho. Antes da migração, o botão excluir não remove registros (a função antiga recusa o novo modo archive). Depois, verificar funções/ACLs, saúde e quantidade de registros; não testar em produção.
4. Nunca habilitar indicador/arquivo que ainda não tem fonte; os casos abaixo precisam de confirmação no navegador no QA.

## Roteiro de homologação — dados e perfis exclusivamente fictícios

| Fluxo | Evidência esperada |
|---|---|
| ADM cria dois grupos QA, duas unidades com CNPJs distintos e vínculo com empresas QA A/B | edição persiste após recarga; vínculo com CNPJ divergente/empresa arquivada não aceita; unidade sem vínculo mostra aviso |
| ADM alterna grupo e unidade rapidamente | painel e métricas pertencem à seleção atual; unidade sem vínculo não exibe dados de A/B |
| ADM exclui um registro de cada tipo, e cliente A/B recarregam | só registro selecionado some; banco conserva conteúdo/autor/data/atribuição de exclusão; sem exclusão concorrente desatualizada; B nunca vê dados de A |
| ADM cancela convite fictício pendente | some da lista e o primeiro acesso com aquele convite não se completa; convite vencido pode cancelar; conta já ativa não tem o botão |
| Cliente A/B recebem convite legítimo, validam e-mail, criam senha, entram e saem | isolamento por empresa; permissões/relatórios somente do próprio painel; sem acesso a rotas de ADM/grupo |
| Técnico finaliza vistoria e publica automaticamente com foto/PDF; ADM/cliente consultam | data da vistoria correta, prioridade/prazo, estado de correção concluída preservado; compartilha arquivo privado, revogação invalida acesso; repetir para PDF substituído |
| ADM abre biblioteca externa de uma unidade | somente PDF publicado/desbloqueado; hash correto; rascunho e id de outra empresa recusados; app exige acesso de cliente autorizado |
| Minha CIPA | ADM/técnico cria mandato e convida integrante QA, integrante cria senha em primeiro acesso e consulta apenas o próprio mandato; testar aceite/revogação/expiração |
| Android e Windows QA, Web | instalar lado a lado com os atuais, entrar com mesmo técnico, criar APR/PT/AR/PET/relatório com fotos e assinaturas; sincronizar e conferir em outro dispositivo, repetir offline e reconexão; manter apps de produção intocados |

## Plano de passagem para produção (não autorizada nesta entrega)

- Checklist de conclusão: todos os casos reais acima, versões Android/Windows/Web e Minha CIPA, isolamento e R2, ausência de funções/regressões, log de testes e limitações revisado pelo responsável. Resolver armazenamento de arquivos manuais, login/permissão de diretoria/grupo e eventual leitura administrativa de PDFs do app com contrato separado e testes negativos de escopo. Não ampliar a autorização do bridge de cliente.
- Conferir backup recuperável, proteção da branch Neon de produção, cópia das definições/ACLs existentes, estoque de armazenamento/Actions e artefatos de fonte. Guardar tags/SHAs da release anterior e da nova release, plano de restauração do Fly, DDLs anteriores e procedimento de rollback sem perder históricos.
- Não misturar credenciais QA e produção; o responsável autoriza expressamente publicação. Claude executa as mudanças e valida a saúde/integrações, com janela de monitoramento e rollback se qualquer checagem falhar. Nenhum merge automático na branch que publica produção.
