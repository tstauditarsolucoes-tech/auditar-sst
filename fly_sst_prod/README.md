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
IA e e-mails não são liberados. A mídia privada tem uma etapa própria, abaixo. A configuração de produção exige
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


### Mídia privada — etapa de produção (22/12/2026)

A permissão que faltava foi testada na base isolada e aplicada à produção:
```sql
GRANT EXECUTE ON FUNCTION auditar_sst.r2_shadow_receipt_v1(uuid,text,text,uuid,uuid,text,text,text,integer) TO auditar_sst_api;
```
Verificado na produção: função não pública; tabela de comprovantes sem
acesso direto pelo papel API ou PUBLIC. Empresas, registros de dispositivos,
mídia de inspeção, mídia Ronda e comprovantes R2: zero linhas.

Na base isolada, o técnico fictício registrou um arquivo sintético de 41 bytes;
a cópia foi enviada ao bucket QA e a recuperação confirmou bytes idênticos.
A reserva e o comprovante ficaram verificados. Consulta anônima e consulta
de outra empresa retornaram 42501. Não é um relatório PDF renderizável.

O estágio `SST_MEDIA_STAGE=true` monta apenas GET/PUT da rota original
de fotos, assinaturas e PDFs, com JWT verificado, época exata, escopo de
empresa/registro, SHA-256, limite original de 3 MiB, cópia R2 privada e
comprovante. A resposta ao envio só indica sucesso após a confirmação
da cópia; indisponibilidade retorna 503 para permitir nova tentativa.
O preflight verifica a permissão e privacidade da tabela de comprovantes.
O health continua informando `operational:false`. A homologação HTTP
autenticada em cliente real, relatórios, Painel do Cliente, Minha CIPA e
versões Android/Windows/Web ainda é necessária. Nenhum aparelho foi
redirecionado e nenhum dado antigo foi importado.


### Painel do Cliente — integração progressiva (22/12/2026)

O estágio `SST_CLIENT_PANEL_STAGE=true` reaproveita os roteadores
e contratos do painel original, com sessão JWT verificada e papel
cliente ativo revalidado dentro da transação SQL. Somente o catálogo
e detalhes de empresas vinculadas (inspeções publicadas), acompanhamento,
plano de ação somente leitura, tratativas, envio de correção textual,
histórico de evidências e preferências de aviso estão admitidos.
As preferências não enviam e-mails. As rotas de administrador, grupos,
arquivamento, publicação, download/envio de fotos do painel, documentos
e validação técnica continuam fechadas até integração própria.

Verificação SQL real na branch isolada: cliente sintético vinculado
somente à empresa A, inspeção publicada e rascunho, uma ocorrência
em cada. Catálogo, detalhe e acompanhamento retornaram exclusivamente
a publicação; empresa B, técnico no catálogo de cliente e anônimo
receberam 42501; histórico do rascunho recebeu P0002. Tratativa e
correção textual idempotentes, estado aguardando validação confirmado.
Preferências retornaram entrega desconfigurada; não testada entrega real.
O sujeito foi simulado no papel SQL da API, não houve login real desse
cliente no ambiente definitivo. O teste do adaptador de navegador
original usa respostas sintéticas dos roteadores reais.

A interface existente foi localizada e o seu compilador parcial validado:
`build-original-portal-qa.mjs` com o HTML original do cliente.
Não publicar a prévia parcial como painel completo, nem recriar o
layout. Completar a ligação das funções restantes e testar o HTML
original autenticado antes da abertura operacional. Sem clientes
ou registros importados na produção e sem mudanças no APK instalado.

### Arquivos do Painel do Cliente — etapa privada (22/12/2026)

O estágio `SST_CLIENT_MEDIA_STAGE=true` admite o envio e recuperação
das fotos de correção do próprio cliente, leitura de fotos externas
expressamente compartilhadas e lista/download de fotos e PDFs de
inspeções publicadas e compartilhadas. As demais permissões de edição,
publicação, compartilhamento técnico, assinatura interna, ADM e grupos
continuam fechadas. PDFs externos completos continuam restritos à equipe
técnica; a entrega do PDF ao cliente usa a publicação explícita existente.
As rotas verificam JPG/PNG/WebP/PDF conforme o contrato, tamanho, SHA-256,
JWT, papel, empresa e regras originais. Nenhum URL público do R2.

A migração `central_neon/migrations/20261222-client-r2-receipt.sql` mantém
a mesma função, assinatura e permissões: a regra técnica permanece e o
cliente só usa as funções originais de autorização para sua correção e
mídia expressamente compartilhada. O cliente não pode reservar/verificar
objetos de terceiros, PDFs internos ou fotos externas; a leitura exige
comprovante verificado. Sem alteração do inventário de 149 funções.

Teste real na base isolada: JPEG sintético de 632 bytes enviado e recuperado
do R2 QA, recibo confirmado, técnico autorizado também recuperou a própria
empresa; outro cliente da mesma empresa e outra empresa não puderam
ver a correção. Foto externa não compartilhada negada até compartilhar;
PDF interno verificado negado até compartilhar explicitamente. O PDF
de teste interno é a fixture de 41 bytes, não é relatório renderizável.
Produção com zero identidades, empresas e recibos na verificação.
Teste do navegador e JWT real com cliente implantado ainda pendentes.

O adaptador original suporta os cartões de PDFs e galeria de fotos por
inspeção, usando apenas ativos efetivamente compartilhados. O compilador
da interface original aceita a opção `--published-media` para conferir
esse suporte em prévia parcial. A interface completa ainda não publicada:
não confundir o estágio de API com liberação operacional.

### Interface original — prévia conectada (22/12/2026)

O HTML entregue pelo usuário permanece como fonte em
`fly_sst_prod/original-client-portal.html`. O Docker compila essa fonte
com o adaptador original e `--production-preview`, sem executar
Google Apps Script. A rota `GET /cliente` serve apenas o documento
de login quando `SST_CLIENT_PORTAL_PREVIEW=true`; todas as consultas
e escritas usam as rotas restritas do mesmo servidor. Cache desativado,
CSP com hash do script, nenhum cookie de autenticação e JWT em memória.
O cliente individual precisa estar previamente cadastrado e autorizado.
A página consulta só a empresa selecionada, e módulos indisponíveis
são ocultados em vez de apresentar zeros artificiais. Fotos e PDFs
significam apenas os ativos explicitamente publicados e compartilhados.
A caixa de entrada agregada, e-mail, logotipo da empresa, indicadores
detalhados e módulos administrativos, de grupos, treinamentos e CIPA
ainda não estão integrados à interface. A prévia não equivale a
homologação operacional; a API continua com `operational:false`.

### Central ADM original — integração parcial (22/12/2026)

`SST_ADMIN_PANEL_STAGE=true` serve o build original com a Central ADM
na mesma URL `/cliente`. O login unificado usa a autenticação e o
limitador existentes; o perfil de administrador exige o papel global
ativo, o perfil de dispositivo elegível e um JWT verificado. As rotas
administrativas revalidam o papel e as regras originais do banco.
A Central usa os componentes e classes visuais existentes.

Liberados: visão geral, diretório paginado, cadastro e edição de
empresas pelas funções existentes `original_company_create_v3` e
`original_company_edit_v1`, consulta de inspeções e NCs publicadas
(até 200 por empresa), grupos, contas e permissões registradas,
correções pendentes e arquivados. O limite de 500 itens no diretório
é explicitamente tratado como lista indisponível em vez de truncar.
As listas de acessos não editam permissões; as ações de inativação,
arquivamento/restauração, cadastro de contas, edição de grupos,
publicação e validação técnica permanecem bloqueadas. Nenhuma nova
função ou permissão SQL foi criada ou concedida nesta etapa.

Na branch isolada, uma identidade administrativa sintética (sem
credencial utilizável) exercitou as funções com o papel restrito da
API: cadastrou uma empresa, repetiu o cadastro sem duplicar, editou
o nome, consultou o diretório e os contadores. Anônimo, cliente e
técnico receberam insufficient_privilege na leitura administrativa e
no cadastro de empresa. Produção conferida: zero identidades, zero
empresas, 149 funções e permissões SQL aprovadas. Ainda falta
homologação HTTP com conta real de administrador. Não ativar operação
comercial por causa desse estágio; `operational:false` permanece.

### Edição de acessos originais — etapa seguinte

A Central ADM original passa a editar as seis permissões já existentes
do cliente, sem alterar senha, papel, empresa vinculada ou identidade.
A edição técnica usa as rotinas originais de detalhe e edição: nome,
empresas atribuídas e estado ativo/inativo. Só técnicos cadastrados no
fluxo original e editáveis pelo SQL podem ser alterados. A interface
não permite criar contas ou editar administrador nesta etapa.

A migração 20261222-client-permissions-edit.sql acrescenta uma função
restrita, com as seis chaves booleanas exatas e validação de identidade
e de todas as empresas do cliente, preservando as demais permissões.
A função não é pública. Nenhuma tabela nova nem importação de dados.
O preflight aceita o inventário anterior durante a implantação e o
inventário de 150 funções exclusivamente com essa assinatura; confere
a permissão privada da nova função quando instalada. A operação de
edição não pode confirmar sucesso antes da instalação da função.

Na base isolada, uma identidade administrativa sintética sem
credencial utilizável confirmou a edição das permissões: relatório
desmarcado tornou a coleção de inspeções indisponível ao cliente.
Anônimo, técnico, cliente e administrador sem escopo foram negados.
O perfil técnico existente foi editado no mesmo banco isolado,
depois de associar sua inscrição sintética à fixture de ADM.
Os testes locais incluem o contrato HTTP e o adaptador original.
A autenticação real de produção e a primeira conta administrativa
ainda exigem configuração de senha e verificação de e-mail pelo
provedor, sem credenciais provisionadas diretamente no banco.

### Primeiro acesso administrativo temporário

A página /primeiro-acesso permite somente a conta previamente criada no
provedor de autenticação e identificada pela configuração privada do
servidor. Usa dois códigos independentes enviados pelo provedor:
verificação de e-mail e definição de senha. Senha e códigos não são
gravados pela API SST; a sessão do provedor não é encaminhada ao navegador.
A conta ainda não tem perfil SST nem permissões administrativas. O recurso
se desabilita para esse usuário após a criação controlada da identidade
SST pelo proprietário do banco, depois de confirmar a verificação e a
credencial. Não é um cadastro público, nem substitui o portal original.

As rotas são restritas ao mesmo domínio, limitadas por tamanho e pelo
limitador de autenticação existente. Os testes locais usam resposta
simulada do provedor, não comprovam entrega real dos e-mails. A etapa
mantém operational:false, sem mudança nos aplicativos nativos.

### Arquivamento e restauração do portal original

A Central ADM volta a oferecer os controles originais de arquivar e
restaurar painéis, apenas para administradores globais. O cadastro da
empresa, as inspeções, as fotos, o histórico e a sincronização não são
apagados nem inativados. O estado do portal e sua trilha são gravados
pelas rotinas e tabelas originais de arquivo. A lista de empresas e os
links diretos do cliente deixam de expor a empresa enquanto arquivada.

A migração 20261222-client-panel-archive.sql preserva a assinatura do
catálogo e exclui somente os painéis arquivados. A função restrita
client_panel_visible_v1 protege, na mesma transação, as rotas de
acompanhamento, tratativas, evidências e mídia, sem alterar as rotas
nativas dos técnicos. O inventário aumenta em uma função (151), sem
nova tabela ou importação de dados. O preflight verifica que as tabelas
de arquivo e suas gravações continuam privadas.

Na base de verificação isolada, os testes SQL com o papel restrito da API
confirmaram arquivar, reaquivar idempotentemente, ocultar catálogo e
negar acesso direto, restaurar e devolver a visibilidade. Anônimo,
técnico e cliente não conseguiram alterar o estado. Dois eventos
administrativos foram registrados; nenhuma empresa real foi arquivada.
A publicação continua sendo uma prévia; a autenticação real da conta
administrativa e o teste interativo com uma empresa real estão pendentes.

### Validação de correções na Central ADM

A consulta original de correções pendentes agora abre a conferência do
registro, com a descrição, referência da ocorrência, fotos antes/depois
quando presentes e decisão explícita. As fotos são lidas somente pelas
rotas privadas de mídia, com verificação de escopo, tamanho e hash R2;
a interface não autoriza a decisão quando uma foto registrada falha
ao carregar. Correções originais exclusivamente textuais continuam
disponíveis para análise.

A ação de revisão reutiliza a rotina central existente review_correction,
não cria tabela, função SQL ou outro serviço. O fluxo central pré-existente
conclui a NC ao aprovar e reabre a NC ao devolver, ao contrário da antiga
revisão de evidência isolada do Apps Script. Esses efeitos aparecem
explicitamente na confirmação; devolver exige motivo. A operação usa
o UUID idempotente original e a auditoria do banco. Apenas administrador
global com sessão de dispositivo ativa é admitido no caminho web de ADM.

Na base isolada de verificação, as decisões sobre duas correções
sintéticas fecharam a ocorrência aprovada e reabriram a devolvida,
repetir a mesma operação não duplicou a decisão, e cliente/anônimo
foram negados. Os testes locais cobrem identidade, escopo, transporte,
limites, mídia privada e o adaptador original. Nenhum registro de
produção foi criado nem alterado; falta o teste interativo autenticado.
