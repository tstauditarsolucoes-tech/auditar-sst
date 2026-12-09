# Avisos de atualização do painel — ativação

O painel V47 já registra avisos agrupados. A entrega V48 é um processo separado, desativado por padrão. Não modifica o endereço do site e não envia PDFs ou dados técnicos. O histórico "Enviado" significa aceitação pelo provedor, não comprovação de chegada à caixa de entrada.

## Pré-requisitos

- Conta Resend e domínio de envio da Auditar verificado por DNS (SPF/DKIM).
- Chave Resend de permissão Sending access, limitada ao domínio verificado.
- Login Postgres próprio para o worker na branch de homologação. O administrador do banco deve conceder somente a associação à role NOLOGIN auditar_panel_mail_worker, que já tem acesso exclusivo às duas funções de reserva e conclusão. Não conceder auditar_sst_api, acesso a tabelas ou privilégios administrativos; não utilizar o login principal do banco. Usar TLS com verificação de certificado.
- Configurar segredos exclusivamente no ambiente privado do executor. Não colocar credenciais no GitHub, JavaScript do navegador, arquivos versionados ou chat.

Variáveis: RESEND_API_KEY, SST_PANEL_MAIL_FROM (endereço no domínio verificado), SST_PANEL_MAIL_DATABASE_URL (conexão TLS do login dedicado), SST_PANEL_MAIL_ENABLED (false até homologar).

## Execução

A partir de central_neon, com dependências Node instaladas:

```sh
node --test panel-update-email-worker-v1.test.mjs
node run-panel-update-email-worker-v1.mjs
```

Agendar o segundo comando em executor persistente autorizado a cada 5 minutos, com segredo injetado pelo ambiente. Agendamento ainda não instalado. O código processa no máximo 10 avisos a cada execução. Não executar um agendador no computador de um técnico como requisito de produção.

## Homologação e segurança

Primeiro validar com uma empresa e conta de teste autorizadas. Somente após confirmação, habilitar empresas reais. Não disparar o backlog indiscriminadamente; o worker cancela avisos com mais de 48 horas, empresa desativada/arquivada ou destinatário sem acesso atual. Mensagens sem registro de tópico na fila V47 exigem, conservadoramente, permissões de tratativas e não conformidades; uma conta com apenas tratativas pode não receber esses avisos. O envio de treinamento/documento interno só deve entrar na fila quando houver publicação autorizada para o cliente.

Cada reserva é confirmada antes da chamada de rede. Um erro ambíguo não é repetido automaticamente. Reserva abandonada após 15 minutos é marcada falha não confirmada. Conferir histórico do Resend antes de decidir qualquer reenvio. A chave de idempotência usa o UUID persistente do aviso.

A interface V47 continua exibindo "entrega não configurada" até que a ativação real seja homologada e esse estado seja integrado. Não alterar este estado para simular sucesso. O serviço de envio de relatórios PDF do app é independente.

## Alternativa Gmail SMTP

Para usar uma conta pessoal @gmail.com como remetente, em vez de domínio próprio Resend, configure SST_PANEL_MAIL_PROVIDER=gmail, SST_PANEL_MAIL_FROM com o endereço autorizado e SST_GMAIL_APP_PASSWORD como segredo privado do executor. Ative a verificação em duas etapas e gere uma senha de app em https://myaccount.google.com/apppasswords. Não use a senha normal da conta. O Google pode restringir senhas de app para determinados perfis; nesse caso, será necessário OAuth ou um provedor com domínio próprio.

Instale Nodemailer no executor dedicado, selecionando versão estável atual e registrando a versão no ambiente antes de habilitar o serviço. O runner usa SMTP smtp.gmail.com:465, TLS com verificação de certificados e Message-ID persistente. O Message-ID não garante deduplicação pelo Gmail: o controle de não repetição depende da reserva no banco e da ausência de reenvio automático em caso ambíguo.

A conta Gmail pessoal tem limites de envio. Iniciar com volume reduzido e testar autenticação e envio para destinatário controlado. A senha de app não deve ser colada no chat ou no repositório; pode ser armazenada em Actions Secrets do repositório privado, caso o executor escolhido seja GitHub Actions. Não há agendamento ativo neste momento.
