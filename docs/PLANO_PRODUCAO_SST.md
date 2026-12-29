# Auditar SST — plano de passagem para produção (29/12/2026)

**Plano de execução, não autorização de execução.** Base revisada: `40c7b86e61042b631404e7f03ff20447477adbd4` (merge normal na branch da diretoria); branch candidata `qa/chatgpt-diretoria`. Manter o sistema original e as instalações Android/Windows. Claude integra, compila, publica e migra; o responsável autoriza a janela explicitamente. Até o aceite integral, produção continua como está.

## 1. Pré-condições e inventário

- Homologar de ponta a ponta em duas empresas fictícias, com ADM/técnico/cliente/diretoria/CIPA, convite e código real, login/logout, escopo, sincronização Android/Windows/Web dos documentos e vistorias, PDF/foto, retirada/substituição, publicação automática, CIPA, relatórios/modelos e investigação guiada. Testar offline e retorno da rede, em dois aparelhos; registrar SHA, ambiente, versões e resultados. Ausência de erro de saúde não é aceite integral.
- Revisar os achados e a proposta isolada em `docs/REVISAO_CHATGPT_MINHA_CIPA.md` antes da passagem; diretoria exige o teste SQL real e conferência das suas limitações. Não migrar dados fictícios da QA. Não copiar branch QA para produção.
- Preservar o zip original de fonte verificado na Library, com SHA-256 e manifesto de patches; o artefato anterior expira em 30/12. Confirmar fonte da revisão mais recente; nenhuma regeneração em versão antiga. Preservar a chave/assinatura Android original e versão de Windows instalada.
- Inventariar a produção **somente na janela autorizada**: backup recuperável (PostgreSQL + manifesto R2, objetos e hashes), versões das funções/ACLs, estado das sessões, contagem por tabela, flags ativas, imagem/commit Fly e versão dos apps. Testar restauração no ambiente descartável, checar free-tier, retenção e capacidade. Proteger a branch Neon de produção contra alteração incidental antes da janela. Não reativar Apps Script como fallback.
- Branch produção `integration/sst-fly-producao-20261222` pode disparar publicação automaticamente; não fazer push até autorização. Build QA e release QA nunca publicam produção. Congelar mudanças entre agentes durante o ensaio e release.

## 2. Migrações: sequência de dependências

Diretório `central_neon/migrations/`. A tabela é a ordem **proposta de replay compatível**, não uma alegação de timestamps de cada SQL. Antes da janela, comparar hashes e pré-condições das versões atuais, identificar migrações já presentes (não reaplicar às cegas) e ensaiar o conjunto completo em PostgreSQL 16 descartável, incluindo a última versão do esquema limpo. Consultas somente de metadados na QA de 29/12 confirmaram as funções de publicação, painel, convites, gerência, R2 primário, documentos, CIPA, grupos manuais e ADM mídia presentes; a função de diretoria ainda não existe. Não foi consultada a produção. A integração anterior de arquivamento, grupo manual e mídia ADM tem evidência registrada por Claude em `docs/INTEGRACAO_CHATGPT_20261228.md`: release QA `8e539182`, Fly deploy 2565916, saúde 200, 252/252 testes do servidor e três SQL aplicados e conferidos por MD5. Isso não valida a nova diretoria nem autoriza produção.

| Ordem | Arquivo(s) | Evidência e dependência | Reversão / critério |
|---|---|---|---|
| 0 | esquema limpo de 22/12 | verificar versão exata, roles, RLS, visibilidade, epoch e guardas de gravação | restaurar snapshot anterior, não importar dados QA |
| 1 | `20261223-publication-finalized-guard.sql` → `20261223-publication-source-projection.sql` → `20261223-publication-media-share.sql` | PR #115, aplicado como estado final numa transação 23/12, 154 funções | `20261223-publication-rollback.sql`; verificar hash anterior, contagens, ACL; sem apagar publicações reais |
| 2 | `20261223-publication-media-management.sql` | após as 3 anteriores; gerenciamento de compartilhamento; validação em QA e CI subsequente | `20261223-publication-media-management-rollback.sql`; preservar vínculos |
| 3 | `20261225-original-panel-config.sql` | configuração do painel e saúde compatível | `20261225-original-panel-config-rollback.sql`; exportar configurações antes |
| 4 | `20261228-original-client-invite.sql` | deploy QA 2562638 antes do SQL; convite e primeiro acesso | `...-rollback.sql`; desligar novos convites; preservar/examinar contas aceitas e convites pendentes antes do retorno |
| 5 | `20261228-original-panel-session-sliding.sql` | sessão com renovação e teto absoluto, função presente QA | `...-rollback.sql`; forçar novo login, conferir expiração |
| 6 | `20261228-r2-published-report-backfill.sql` | cópia de PDF externo publicado com recibo verificado; não reabre relatório | `...-rollback.sql`; manter objeto/recibo; não apagar blob existente |
| 7 | `20261228-r2-primary-internal.sql` | migração QA depois de servidor compatível, upload primário R2, leitura com recibo | primeiro desligar escrita primária, restaurar bytea de todos os objetos primários por função autorizada e verificar SHA/tamanho; só então `...-rollback.sql`. Se não couber no Neon, interromper e manter serviço compatível; não perder mídia |
| 8 | `20261228-publication-pdf-replacement.sql` | após R2 primário; documento PDF_SUBSTITUICAO_HOMOLOGACAO_REAL | `...-rollback.sql`; manter originais e novas versões, conferir retirada e links |
| 9 | `20261228-original-panel-management.sql` | deploy 2563122 antes do SQL; gerência e caixa de entrada | `...-rollback.sql` pode destruir registros; não executar se houver dados; exportar e validar recuperação, preferir desligar escrita |
| 10 | `20261228-technical-documents.sql` | deploy 2563804 antes do SQL; documentos e imagens | `...-rollback.sql` apaga documentos; **não executar com dados reais sem backup/restauração validada**; desligar sync e preservar local e R2 |
| 11 | `20261228-cipa-member-invite.sql` | após convite de cliente; deploy e migração QA 28/12 | `...-rollback.sql` exclui convites, não integrantes aceitos; bloquear convites, exportar histórico, gerir acessos já aceitos |
| 12 | `20261228-original-panel-management-archive.sql` | depende de 9; arquivamento lógico, integrado por Claude e publicado QA deploy 2565916 | `...-archive-rollback.sql` mantém colunas e exclusão, nunca recuperar registros arquivados silenciosamente |
| 13 | `20261228-original-group-manual.sql` | depende de grupos/unidades e R2 privado, publicada QA em 2565916, testes SQL com reversão/reaplicação confirmados por Claude | `...-rollback.sql` elimina só função; preservar histórico e objetos |
| 14 | `20261228-original-admin-published-media.sql` | depende da etapa R2 e visibilidade; publicado QA deploy 2565916 | `...-rollback.sql` remove consulta ADM, não apaga mídia |
| 15 (ainda candidata) | `20261229-original-director-access.sql` | depende de 4, 7, 11, 13, visibilidade e integração QA; falta teste PostgreSQL e aceite | `...-rollback.sql` fecha função, revoga sessões, mantém histórico/identidades; sem promover enquanto pendente |

O backfill exige verificar a família de recibos e a versão de função **antes** de ordenar com R2 primário, pois alguns arquivos redefinem a mesma função. O histórico QA indica backfill antes de escrita primária; a versão final/replay deve reproduzir o corpo e ACL de cada função, não simplesmente executar todas as migrações em ordem alfabética. Publicação automática Web é patch de aplicativo e flags, não nova migração isolada. Conferir também schema e mudanças sem arquivo de migração (flags de acesso Web, definição de perfil/permissões, auth e papel de banco) e produzir manifesto exato, testado por Claude; não tratar o plano como script.

**Ordem operacional futura:** preparar servidor compatível com esquema anterior e posterior, publicar com funcionalidades novas desligadas, verificar saúde; aplicar uma fase transacional, conferir saúde/ACL/fingerprint/tabelas e só então ativar etapas. Nunca ligar primeiro a escrita R2 ou convites antes do SQL. Não combinar scripts que contêm BEGIN/COMMIT em uma transação externa sem adaptar de forma revisada. Usar conexão direta do papel autorizado, guardas explícitas de ambiente, sem mostrar credenciais.

## 3. Ambientes e flags

| | Homologação | Produção atual/preservada |
|---|---|---|
| Fly | auditar-sst-qa | auditar-sst-prod |
| Neon, branch | br-snowy-lab-besdjf1f | br-solitary-poetry-be269aeb |
| Epoch | sst-homologacao-fly-20261223 | sst-producao-limpa-20261222 |
| R2 privado | auditar-sst-qa-media | auditar-sst-prod-media |
| Auth/origin | URL e emissor fixados em `config.mjs` para QA | URL e emissor fixados em `config.mjs` para produção |
| `SST_ENVIRONMENT` | homologacao | producao |
| `SST_NATIVE_ENABLED` | false exigido pelo config atual | false exigido; não alterar por conta própria |

Preservar em produção as flags já ativas no manifesto revisado: `SST_IDENTITY_SYNC_STAGE`, `SST_R2_PROD_PROBE`, `SST_MEDIA_STAGE`, `SST_CLIENT_PANEL_STAGE`, `SST_CLIENT_MEDIA_STAGE`, `SST_CLIENT_PORTAL_PREVIEW`, `SST_ADMIN_PANEL_STAGE`, `SST_TECH_WEB_PREVIEW`, `SST_FIRST_ACCESS_STAGE` conforme alcance atual. Conferir `SST_WEB_CANDIDATE_COMMIT` com manifesto da compilação e artefatos, e preservar a configuração Auth fixa do alvo. A configuração de primeiro acesso administrativo atual não deve ser copiada nem exposta.

**Não ligar em produção** as flags com guarda exclusiva QA: `SST_ORIGINAL_FULL_PANEL_QA`, `SST_CLIENT_INVITE_QA`, `SST_FIRST_ACCESS_QA_BINDINGS`, `SST_R2_PRIMARY_INTERNAL_QA`, `SST_CIPA_STAFF_QA`, `SST_CIPA_STAFF_WRITE_QA`, `SST_CIPA_MEMBER_QA`, `SST_CIPA_MEMBER_WRITE_QA`, `SST_CIPA_MEMBER_INVITE_QA`, `SST_TECH_DOCUMENTS_QA`, `SST_DIRECTOR_INVITE_QA`, flags de piloto/QA compiladas. Os gates hoje recusam produção, **não basta trocar .toml ou retirar o sufixo QA**: implementar promoção explícita por alvo, testes de recusa cruzada, e revisão de segurança. `SST_TECH_PUBLICATION_STAGE`, `SST_TECH_PUBLICATION_MEDIA_STAGE`, `SST_TECH_WEB_ENROLL_STAGE` ficam desligadas até confirmação de paridade, escopo, grant e aceitação desse estágio na produção. Manter `SST_NATIVE_ENABLED=false` enquanto o produto exige esse gate fixo. Não declarar pronta somente com /api/health.

### Segredos (somente nomes)

- Fly: `SST_DATABASE_URL`, `SST_LOGIN_LIMIT_SECRET`; QA: `SST_R2_QA_MEDIA_ACCESS_KEY_ID`, `SST_R2_QA_MEDIA_TOKEN`; produção: `SST_R2_PROD_ACCESS_KEY_ID`, `SST_R2_PROD_TOKEN`. Tokens com leitura/escrita exclusivamente do bucket correto, papel PostgreSQL limitado, senha única de cada branch. Configurações de identificação do primeiro acesso (`SST_FIRST_ACCESS_EMAIL_SHA256`, `SST_FIRST_ACCESS_SUBJECT`) tratadas como restritas; não copiar do QA.
- Android release: `AUDITAR_ANDROID_KEYSTORE_B64`, `AUDITAR_ANDROID_KEY_ALIAS`, `AUDITAR_ANDROID_KEY_PASSWORD`, `AUDITAR_ANDROID_STORE_PASSWORD`, `AUDITAR_ANDROID_SIGNER_SHA256`. Preservar certificado de produção; não exportar chave para o repositório/chat.
- Provedor de e-mail/IA: inventariar credenciais existentes por nome no fluxo real, sem criar nem trocar chaves por suposição. Confirmar capacidade, envio, domínio e finalidade antes de habilitar. Nenhuma senha/token deve ser introduzida em toml/commit/log.

## 4. Compilação e publicação coordenadas (só depois da autorização)

1. Verificar checkpoint original e patches exatos (cada âncora uma vez), paridade dos módulos, release anterior, SHA de origem. Reproduzir build QA comprovado por `.github/workflows/prepare-sst-fly-homologacao.yml` e `.github/workflows/build-sst-native-fly-qa.yml`, sem disparar novas execuções para este documento. Fazer pipeline de **produção separado**, revisar alvo/release e não usar branches de build QA. Compilar Web com o target de produção suportado pelo patch original, origem/epoch de produção e flags promovidas testadas; não reutilizar `main.dart.js` QA nem pacote com etiqueta fictícia. Verificar manifesto, hashes, navegação, modelos, fontes, PDF e investigação.
2. Android: Flutter release assinado com **mesmo applicationId/certificado da versão de produção**, versionCode superior, sem sufixo flyqa. Windows: release completo com versão monotônica, instalação e atualização preservando SQLite e arquivos; checar assinatura/canal já utilizado. Testar atualização em cópia de dados locais fictícia e offline; não trocar o app do usuário sem autorização. O APK Minha CIPA integrante é uma entrega distinta e depende de homologação.
3. Garantir produção rejeita pacote QA e QA rejeita pacote de produção; verificar destino, auth, epoch e banco/bucket antes do release. Revisar imagem/commit, backup anterior e estratégia de retorno. Usar uma janela e publicar por SHA autorizado, não por branch em movimento.

## 5. Checklist de aceite e monitoramento

- [ ] Responsável aprova release e janela; snapshot/rollback ensaiado, proteção Neon e backup R2 verificáveis.
- [ ] 100% SQL local/real QA, ACLs, funções e check de saúde; rotas sem login e por perfil errado recusadas.
- [ ] login, primeiro acesso, expiração/revogação, convites cliente/diretoria/CIPA, 2 empresas e grupos distintos sem cruzamento.
- [ ] vistorias e checklists, ações concluídas intactas, prazos/fuso, publicação automática e atualização conforme política aprovada, PDF e fotos, retirada/substituição, assinaturas, relatório guiado de acidente e biblioteca original.
- [ ] Android/Windows/Web, sincronização dos documentos APR/PT/AR/PET/relatórios, conflito e offline, instalação/atualização, CIPA.
- [ ] limites e egress R2/Neon, sem URL pública nem blob de vistoria nova duplicado no banco quando feature promovida, verificação SHA.
- [ ] Monitorar /api/live, /api/health, latência/erros 4xx/5xx, falhas Auth/OTP e login, taxa de falha uploads/R2, filas/conflict sync, quotas e uso de armazenamento, sessões, métricas por ambiente, sem registrar PII/tokens. Baseline QA e limiares acordados (qualquer cruzamento de empresa, perda de dados, checksum inválido ou 503 persistente = parar).
- [ ] Se falhar, bloquear novas escritas/flags afetadas, manter versão de leitura compatível, repor imagem anterior por SHA somente se esquema compatível; usar retorno específico da tabela na ordem inversa respeitando dependências. Preservar dados e recibos; para R2 restaurar bytes antes do downgrade. Validar saúde, logs, dados e smoke depois de cada fase. Não executar rollback destrutivo sem prova de recuperação e autorização.
- [ ] Formalizar aceite com data, versão Web/Android/Windows e CIPA, SHA, responsáveis, casos aprovados e pendências. Só depois declarar produção pronta.

Fontes internas: `docs/REVISAO_PR115_E_HOMOLOGACAO_FLY_20261223.md`, `CONTINUACAO_GESTAO_MEDIA_QA_20261223.md`, `HOMOLOGACAO_REAL_SST_20261228.md`, `CONVITE_CLIENTE_20261228.md`, `R2_BACKFILL_PDF_PUBLICADO_20261228.md`, `R2_PRIMARY_INTERNAL_HOMOLOGACAO_REAL_20261228.md`, `PDF_SUBSTITUICAO_HOMOLOGACAO_REAL_20261228.md`, `PUBLICACAO_AUTOMATICA_WEB_CANDIDATA_20261228.md`, `GESTAO_PAINEL_20261228.md`, `DOCUMENTOS_TECNICOS_SYNC_20261228.md`, `CIPA_TECNICO_FLY_20261228.md`, `MINHA_CIPA_FLY_20261228.md`, documentos CHATGPT_* e `ROTEIRO_HOMOLOGACAO_USUARIO_20261228.md`.
