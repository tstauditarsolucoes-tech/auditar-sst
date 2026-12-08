# Servidor próprio — Auditar SST existente

## Escopo e limites

Entrada alternativa para executar a API nativa existente fora da Vercel, somente em homologação. Não cria site, não substitui HTML original, não altera o endereço https://auditar-sst.vercel.app/ e não libera produção. Continua usando Neon PostgreSQL e Neon Auth de homologação; independência total de hospedagem/banco/identidade ainda não realizada. Não copiar histórico operacional antigo. CIPA e EPI permanecem fora da etapa.

## Pré-requisitos

- Servidor Linux ou Windows com Node.js 22, código desta branch e dependências de central_neon/package.json.
- Rede de homologação privada, firewall permitindo somente a equipe responsável, certificado TLS válido para o hostname escolhido e chave privada com acesso restrito ao usuário do serviço.
- Host Neon de homologação já autorizado em native-hosting.mjs. Não alterar allowlist para produção. Habilitação do papel auditar_sst_native_login por administrador do banco, sem usar owner, configuração de autenticação e segredos do servidor por canal seguro.
- Não encaminhar senhas ou JWT pelo chat, GitHub, logs ou arquivo versionado.

## Execução controlada

No diretório central_neon, instalar dependências conforme o lockfile se presente; depois executar `node start-self-host.mjs` com as variáveis injetadas pelo gerenciador de segredos do servidor.

Variáveis (nomes apenas; nunca preencher valores reais no repositório):

| Variável | Finalidade |
|---|---|
| SST_SELF_HOST_ENABLED=true | Liberação explícita do adaptador |
| SST_NATIVE_ENABLED=true | Liberação da API nativa |
| SST_ENVIRONMENT=homologacao | Ambiente obrigatório |
| SST_SELF_HOST_BIND | IP específico; padrão 127.0.0.1; não aceita bind universal |
| SST_SELF_HOST_PORT | Porta TLS, padrão 8443 |
| SST_SELF_HOST_CERT_FILE | Caminho do certificado |
| SST_SELF_HOST_KEY_FILE | Caminho da chave TLS |
| SST_DATABASE_URL | Conexão restrita de homologação |
| SST_AUTH_BASE_URL / SST_AUTH_JWKS_URL | Auth e chaves públicas verificáveis |
| SST_AUTH_ISSUER / SST_AUTH_AUDIENCE / SST_AUTH_ALGORITHMS | Validação JWT |
| SST_AUTH_ORIGIN | Origem HTTPS exata usada pelo cliente, incluindo porta se não padrão |
| SST_LOGIN_LIMIT_SECRET | Segredo aleatório de pelo menos 32 bytes |
| SST_SYNC_EPOCH | Época da sincronização de homologação |

Manter SST_MANAGEMENT_CHECK e SST_MANAGEMENT_DRAFT desabilitadas até validar origem de dados novos, contrato e privacidade. Nunca usar a configuração de produção para iniciar esta entrada. O servidor não confia em cabeçalhos de encaminhamento de IP; aceita HTTPS direto, não usar atrás de proxy reverso sem implementar e testar confiança de proxy específica. A API exige Host igual à origem e não aceita origens externas. Limite global de corpo 8 MiB, limites menores de cada rota continuam valendo; até 32 conexões. Não registrar corpos, tokens ou dados de saúde.

## Verificação

A inicialização exige preflight real do banco com papel restrito, sem fallback a credencial privilegiada. Verificar /api/health com HTTPS, login real individual, isolamento entre empresas, leitura de relatórios e teste de sincronização somente de dados novos. O health indica que a API iniciou após preflight; não substitui teste funcional contínuo. Testes do adaptador usam transporte HTTP local e API simulada, não validam certificado real ou login no servidor.

## Antes da publicação definitiva

1. Definir servidor e domínio sob administração da Auditar; não foi fornecido destino/acesso neste chat.
2. Escolher se PostgreSQL/Auth permanecerão gerenciados ou serão migrados; plano de backups com restauração e credenciais mínimas.
3. Recuperar os três arquivos exatos da implantação atual do Painel do Cliente; fontes Apps Script entregues servem como referência, não baseline idêntica.
4. Integrar a interface original ao backend, sem substituir por outro painel; homologar login e dados de cada perfil.
5. Homologar apps completos e assinaturas dos instaladores; confirmar ausência de envio automático do histórico antigo.
6. Preparar configuração explícita de produção, domínio e plano de retorno. Somente após aceite efetuar mudança de rota. Domínio vercel.app pertence à plataforma Vercel: conservar o link atual requer manter configuração adequada da Vercel; um servidor totalmente independente exige endereço sob controle da Auditar ou encaminhamento deliberado. Não alterar alias nesta etapa.

Nenhum servidor externo foi provisionado, credencial foi alterada ou implantação foi publicada nesta etapa.

## Backup independente e recuperação

Consulta de 08/12/2026: Neon homologação sem agenda de snapshots; lista de snapshots vazia; retenção de histórico do projeto 21600 segundos (6 horas). Não alterada retenção, plano ou agendamento do provedor; custos e destino ainda não definidos.

Rotina tools/backup_sst_server_v1.py preparada para execução manual pelo operador de backup. Utiliza pg_dump em formato custom, limita ao schema auditar_sst da homologação e envia o fluxo diretamente ao age (chave pública de destinatário), sem criar dump em claro no disco. Produz diretório privado com sst.dump.age e manifest.json (SHA-256, bytes, data UTC, restorationTested=false). Falha não publica cópia parcial. Não apaga cópias anteriores e não restaura ou envia dados a terceiros.

Pré-requisitos: Python 3.9+, pg_dump compatível com versão PostgreSQL, age, diretório privado existente (POSIX 0700; no Windows verificar ACL manualmente), serviço libpq e certificado CA, papel dedicado auditar_sst_backup a ser provisionado após revisão de privilégios de leitura para backup integral inclusive tabelas com RLS. Não usar papel da API nem proprietário como substituto. O arquivo de serviço deve ser mantido por operador confiável, sem hostaddr alternativo ou parâmetros que desviem conexão. Definir SST_BACKUP_ENABLED=true, SST_ENVIRONMENT=homologacao, SST_BACKUP_PGSERVICE, SST_BACKUP_DB_HOST (host direto homologação explicitamente permitido), SST_BACKUP_DB_ROLE=auditar_sst_backup, SST_BACKUP_DIR e SST_BACKUP_AGE_RECIPIENT; segredos libpq fora do GitHub. A chave privada de descriptografia deve permanecer separada do servidor.

Após validar execução real, programar execução diária pelo agendador do servidor (sugestão: 02:00 America/Fortaleza), monitorar falhas e espaço, manter cópia criptografada em destino independente com controle de acesso. Retenção e descarte dependem de política aprovada, não há exclusão automática. Antes de declarar backup recuperável, conferir hash, descriptografar em ambiente privado e restaurar em banco vazio isolado, testar schema, permissões, vínculos, registros, arquivos e operação do aplicativo. Não restaurar sobre produção nem importar históricos antigos no novo sistema. Backup do schema não abrange configuração Neon Auth, roles globais, arquivos externos ao banco, certificados e segredos; esses componentes exigem plano próprio. Testes GitHub usam executáveis simulados, não comprovam criptografia real, restauração ou execução agendada. Nenhum backup de dados reais executado nesta etapa.

## Hospedagem do Painel do Cliente original

Preparado central_neon/original-panel-static.mjs para servir somente o HTML e os dois scripts originais, após conferência dos sete arquivos da implantação dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa. A verificação exige correspondência byte a byte dos SHA-1 registrados, rejeita caminhos resolvidos fora da localização esperada e carrega somente os assets permitidos. Mantém CSP original, noindex, no-store e referrer-policy. Não há fallback para página diferente. Testes de recusa da recuperação parcial, arquivo divergente e página substituta adicionados ao CI. O módulo não está montado no servidor: faltam src/public/index.html, src/public/cliente-original.js e src/api/legacy.mjs integrais e a ligação autenticada da rota /api/legacy. Não há teste positivo com baseline completa nem navegação real. Os quatro arquivos recuperados permanecem intocados. A implantação original e o endereço fixo não foram alterados. Próxima ação de recuperação: obter exportação integral desses três arquivos do projeto original pela conta autorizada e conferir com tools/verify_client_panel_baseline.mjs. Não usar versão Apps Script como substituição silenciosa da versão Vercel.
