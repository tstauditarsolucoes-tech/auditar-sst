# Auditar SST — servidor definitivo em preparação

Candidato separado da homologação, reaproveitando o preflight e as permissões
da Central original. Não é ainda um sistema operacional. Sem novos módulos
funcionais ou migração de dados.

- App proposto: `auditar-sst-prod`, organização Fly.io Auditar SST.
- Banco: projeto Neon existente, branch `br-solitary-poetry-be269aeb`, com 91 tabelas
  e 149 funções. A conexão precisa usar apenas `auditar_sst_native_login`, nunca
  owner, com TLS verificado. Nenhuma senha deve entrar no repositório.
- A época `sst-producao-limpa-20261222` separa uma instalação limpa de filas antigas.
  Não mudar os aparelhos atuais para essa época antes do teste e da decisão de corte.
- /api/live verifica o processo; /api/health responde 503 até validar o banco real.
  Mesmo quando responde 200, mostra `operational:false`; não libera operação pública.
- Validação: testes locais de configuração, restrição de papel/host, inventário,
  sessão anônima negada, isolamento da homologação e falha segura.

## Publicação controlada

A branch candidata contém o fly.toml apropriado para implantação separada.
Criar o app na organização correta e revisar o custo. Configurar
`SST_DATABASE_URL` como segredo Fly somente após confirmar o nome do app e
a autorização de acesso. Gerar uma credencial exclusiva da produção para
o papel limitado, não copiar a credencial de homologação. Validar /api/health
e o log de inicialização. Não alterar/desativar o app QA nem os clientes atuais.

## Antes de liberar operação

Validar identidade Neon Auth e cadastro inicial de administrador, rotas e
isolamento entre empresas com dados sintéticos na homologação; preparar mídia
privada R2 da produção, integração do Painel do Cliente original e Minha CIPA,
fluxos Android/Windows/web, IA e e-mails existentes. Homologar sincronização
online/offline com o servidor novo e só então planejar o corte do Apps Script.
Não criar usuários ou dados reais como parte do diagnóstico.
