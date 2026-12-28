# Acesso do cliente por convite (homologação, 28/12/2026)

## Como funciona

1. Na Central ADM do Painel do Cliente, o administrador abre **Novo acesso** e informa nome, **e-mail de acesso do cliente**, empresa, permissões e se o acesso fica ativo. Não há campo de senha.
2. O painel salva um **convite pendente** (válido por 14 dias; salvar de novo renova). A lista de acessos mostra "Convite pendente: aguardando o primeiro acesso".
3. O cliente abre `https://auditar-sst-qa.fly.dev/primeiro-acesso` (link "Primeiro acesso do cliente" na tela de login do painel) e usa o mesmo e-mail:
   - etapa 1: o servidor cria a conta no Neon Auth (senha aleatória que ninguém conhece) e envia o código de confirmação;
   - etapa 2: o cliente pede outro código e cria a própria senha.
4. Ao salvar a senha, o banco libera o acesso na hora: cria a identidade de cliente, as permissões e o vínculo com a empresa, e fecha o convite.

## Peças

| Parte | Arquivo |
|---|---|
| Tabela e função (`original_client_invites_v1`, `original_client_invite_v1`) | `central_neon/migrations/20261228-original-client-invite.sql` e `-rollback.sql` |
| Testes do banco (Postgres 16 local) | `tools/client_invite_v1/stub.sql`, `checks.sql` |
| Ações do painel (`clientPortalAdminUsers`, `clientPortalAdminSaveClient`) e ajuste do formulário | `fly_sst_prod/original-panel-actions.mjs` |
| Primeiro acesso por convite (`SST_CLIENT_INVITE_QA`) | `fly_sst_prod/first-access-runtime.mjs`, `original-portal-page.mjs`, `first-access.html` |
| Checagem de prontidão (`client_invite_ok`) | `fly_sst_prod/server.mjs` |

## Regras de segurança

- O convite só pode ser criado por administrador global com acesso à empresa.
- A liberação exige: conta do provedor com e-mail confirmado e senha, **nenhuma sessão aberta** no provedor e convite pendente para aquele e-mail exato.
- Neon Auth da homologação (aplicado em 28/12): cadastro aberto, `require_email_verification = true` (ninguém entra antes de confirmar o e-mail, então quem criar a conta sem acesso à caixa de entrada não recebe sessão) e `revoke_sessions_on_password_reset = true`. Uma conta criada direto no provedor não dá acesso a nada sem o convite.
- Para produção, avaliar a criação da conta pelo servidor com chave administrativa, mantendo o cadastro público fechado.

## Ordem de publicação (feita na homologação em 28/12)

1. Publicar o código (a checagem aceita o banco sem a migração): commit 70cee31c, release Fly 2562638.
2. Aplicar a migração no banco da homologação (`br-snowy-lab-besdjf1f`): função com md5 de código `95caaaf962d07091ab28a9ad32bc6004`, igual à testada; API executa, público não; tabela privada.
3. Ajustar o Neon Auth da homologação (acima).
4. Conferência: saúde `database: ready`; primeiro acesso sem convite responde 403.

## Pendências

- Cancelar convite pela tela (a função já tem o modo `cancel`, falta o botão).
- Troca de empresa de um cliente existente (hoje: criar novo acesso).
- E-mail automático de convite (hoje o administrador envia o link).
- Produção: decidir a criação de contas pelo servidor antes de levar o convite.
