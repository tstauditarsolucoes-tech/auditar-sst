# Auditar SST — servidor definitivo em preparação

Servidor separado da homologação, reaproveitando o preflight e as permissões
da Central original. A etapa restrita de identidade e sincronização não
representa ainda a liberação integral do sistema. Sem novos módulos
funcionais ou migração de dados.

- App definitivo: `auditar-sst-prod`, organização Fly.io Auditar SST.
- Banco: projeto Neon existente, branch `br-solitary-poetry-be269aeb`, com 91 tabelas
  e 149 funções. A conexão precisa usar apenas `auditar_sst_native_login`, nunca
  owner, com TLS verificado. Nenhuma senha deve entrar no repositório.
- A época `sst-producao-limpa-20261222` separa uma instalação limpa de filas antigas.
  Não mudar os aparelhos atuais para essa época antes do teste e da decisão de corte.
- /api/live verifica o processo; /api/health responde 503 até validar o banco real.
  Mesmo quando responde 200, mostra `operational:false` até a homologação integral.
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

## Identidade: primeira etapa da Central original

Em 22/12/2026: servidor definitivo publicado; /api/health confirmou o banco.
No próprio servidor, a consulta à JWKS do Neon Auth retornou HTTP 200 e chave
EdDSA/Ed25519. As consultas sem identidade de sessão técnica, catálogo de
cliente, Minha CIPA e pull de sincronização retornaram acesso negado.

`identity-runtime.mjs` reúne os três logins existentes em uma composição
privada, preservando os contratos `sst-sync-v1`, `client-panel-v1` e
`cipa-member-v2`. Na etapa `SST_IDENTITY_SYNC_STAGE=true`, monta somente os logins existentes,
sessão técnica, capacidades e pull/push por empresa. Web exige a autorização
específica que já existe no banco. Cadastros, publicação, conteúdo dos painéis,
mídia, IA e e-mails não são liberados. A configuração de produção exige
origem, emissor/audiência e época exclusivos, login por papel restrito, TLS
validado e segredo próprio de limitação de tentativas.
 
### Evidência real na base de verificação
- Conta fictícia criada apenas em `sst-clean-schema-verification-20261222`.
- Neon Auth retornou JWT EdDSA assinado, emissor e audiência iguais à origem
  do provedor e 900 segundos de validade.
- Antes da verificação de e-mail a Central devolveu 403. Para o teste, o
  responsável pela fixture marcou apenas a conta fictícia como verificada
  no banco isolado; entrega de e-mail real não foi testada.
- Login técnico 200 com uma empresa atribuída, capacidades e época conferidas.
- Android push → Windows pull → Windows push → Web pull → Web push →
  Android pull, chamadas reais ao roteador e PostgreSQL isolado.
- Repetição idempotente, empresa não autorizada negada, época antiga negada,
  conflito de atualização protegido.
- Testes executados por simulação do protocolo; não são builds Flutter
  homologados em aparelhos físicos. Nenhum registro foi enviado à produção.


### Cliente existente, sem recriar interface

Os adaptadores estão em `feature_sources/neon_original_session_v1.dart`,
`neon_sync_transport_v1.dart`, `neon_device_auth_v1.dart`,
`neon_browser_transport_v1.dart` e `neon_cipa_member_api_v1.dart`.
O build original utiliza `SST_NEON_ORIGINAL_QA`, `SST_NEON_ORIGIN` e
`SST_NEON_EPOCH`. A sessão já isola SQLite pelo hash de conta/usuário/época,
sem reutilizar o banco antigo. O transporte Web ainda limita a época a
homologação e exige API e página no mesmo domínio HTTPS. Não reaproveitar a
época antiga, não habilitar o modo QA como se fosse produção, não redirecionar
a fila do APK instalado e não modificar a interface. A versão de produção
deve usar configuração explícita e validar os testes dos três clientes.

### Publicação da etapa restrita (22/12/2026)

- Fly.io implantação `2528113`, release v2, commit `5c408e3f8e82d947a8159dbb1e861326690aa789`: concluída.
- `/api/health` respondeu `apiEnabled:true`, `stage:identity_sync`, `database:ready`, `operational:false`.
- `/api/v1/device/session` e `/api/v1/sync/capabilities` recusaram consultas públicas sem autenticação (`authentication_required`).
- Nova contagem após implantação: 0 identidades, 0 empresas, 0 vínculos legados, 0 operações de sincronização na produção.
- Cloudflare R2: criado `auditar-sst-prod-media` na conta Auditar SST, classe Standard, sem domínio público R2.dev habilitado e sem domínios personalizados. Bucket separado de QA. Ainda não ligado à API; conexão de mídia e teste de leitura/escrita autorizados pendentes.
- O APK e o Windows em uso não foram alterados; a interface Web original não está publicada neste servidor. A etapa não constitui autorização de operação integral.

### R2 privado — conexão real (22/12/2026)

- Release v4, implantação `2528604`, commit `fc2718a9436c3822045cd96595d1c62f49c29cda`: concluída.
- Credencial Cloudflare exclusivamente de leitura/gravação de objetos no bucket `auditar-sst-prod-media` (não conta inteira), apenas em segredos Fly; sem valores no Git.
- A primeira gravação do marcador diagnóstico ocorreu; a leitura inicial detectou resposta gzip/chunked. Corrigido com requisição de identidade e leitura limitada por streaming, mantendo conferência do SHA-256 e tamanho.
- Verificação no servidor real: escrita confirmada, duas tentativas repetidas receberam 412, leitura exata retornou 200; único objeto no bucket é o marcador diagnóstico de 70 bytes, sem dados de clientes.
- `/api/health` retornou `database:ready`, `r2:ready`, `apiEnabled:true`, `operational:false`.
- Banco de produção: 0 usuários, empresas, registros do dispositivo, arquivos e recibos R2. Nenhum dado histórico transferido.
- `production-media-runtime.mjs` prepara o contrato original de fotos, PDFs, assinatura e Ronda, com gravação no banco e cópia privada verificada. Não montado na API pública; rota e adaptador testados com objetos simulados. SQL real na base isolada permitiu o registro da própria empresa e negou a outra. O teste de ponta a ponta do upload/download da mídia real permanece pendente; a credencial da base isolada não foi transferida à produção. Limites originais de arquivo e quota continuam aplicáveis.
- Próximas etapas: homologar a rota de mídia em ambiente separado, montar rotas originais completas e conectar interfaces existentes. Não alterar APK instalado nem ativar cadastro público.
