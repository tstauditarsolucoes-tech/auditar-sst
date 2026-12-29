# Auditar SST — plano de passagem para produção (29/12/2026)

**Plano de execução, não autorização de execução.** Base revisada: `b4eb68fb333f4163cbd8ab1235167cfa8f6c5818` da branch de integração QA. Entrega documental em `qa/chatgpt-producao`. **Não é candidato de release.** Manter o sistema original e as instalações Android/Windows. Claude integra, compila, publica e migra; o responsável autoriza a janela explicitamente. Até o aceite integral, produção continua como está.

## 1. Pré-condições e inventário

- Homologar de ponta a ponta em duas empresas fictícias, com ADM/técnico/cliente/diretoria/CIPA, convite e código real, login/logout, escopo, sincronização Android/Windows/Web dos documentos e vistorias, PDF/foto, retirada/substituição, publicação automática, CIPA, relatórios/modelos e investigação guiada. Testar offline e retorno da rede, em dois aparelhos; registrar SHA, ambiente, versões e resultados. Ausência de erro de saúde não é aceite integral.
- Revisar `docs/REVISAO_CHATGPT_MINHA_CIPA.md` e a nova `docs/REVISAO_CHATGPT_CICLO_CIPA_20261229.md`; tratar os bloqueadores de acesso antes da passagem. Diretoria e conflitos de convites passaram no SQL informado pelo Claude; falta aceite real da interface e integração das versões publicadas. Não migrar dados fictícios da QA. Não copiar branch QA para produção.
- Preservar o zip original de fonte verificado na Library, com SHA-256 e manifesto de patches; o artefato anterior expira em 30/12. Confirmar fonte da revisão mais recente; nenhuma regeneração em versão antiga. Preservar a chave/assinatura Android original e versão de Windows instalada.
- Inventariar a produção **somente na janela autorizada**: backup recuperável (PostgreSQL + manifesto R2, objetos e hashes), versões das funções/ACLs, estado das sessões, contagem por tabela, flags ativas, imagem/commit Fly e versão dos apps. Testar restauração no ambiente descartável, checar free-tier, retenção e capacidade. Proteger a branch Neon de produção contra alteração incidental antes da janela. Não reativar Apps Script como fallback.
- Branch produção `integration/sst-fly-producao-20261222` pode disparar publicação automaticamente; não fazer push até autorização. Build QA e release QA nunca publicam produção. Congelar mudanças entre agentes durante o ensaio e release.

## 2. Migrações: sequência de dependências

Diretório `central_neon/migrations/`. Esta é a ordem de dependências para **reproduzir o estado QA comprovado**, não um registro de timestamps exatos nem instrução para executar SQL em produção. As 20 migrações abaixo foram identificadas nos registros internos, no SQL do GitHub e em consultas de catálogo de 29/12 (somente metadados de QA, não produção). As 24 funções finais alteradas/criadas por esse conjunto coincidem com o `md5(prosrc)` dos arquivos; há também três funções CIPA da base, 14 tabelas e quatro colunas críticas inventariadas no verificador. Funções auxiliares privadas não devem ser confundidas com rotas da API. Nenhuma consulta a dados de pessoas.

**Estado da homologação, informações do Claude (29/12):** entrega painel publicada em release 8e539182 / Fly 2565916; Minha CIPA ciclo de acesso publicada em 5e81931f / Fly 2566283, compilação 52446513893; 261/261 testes do servidor e testes SQL de ciclo, convites de cliente nos dois estados de CIPA e concorrência real nos dois sentidos aprovados. Diretoria integrada em 7b7a0379; convite cliente integrado em 30c3662b, mensagem e testes aprimorados em b4eb68fb. As funções de diretoria, ciclo Minha CIPA e conflitos de convite cliente estão no banco QA com os hashes abaixo. Não extrapolar isso para a publicação de cada recurso na Web: confirmar o SHA da release Fly efetivamente ativa, saúde e percurso de usuário. Apps QA compilados (52446517817 técnico Android/Windows; 52425515385 integrante Android); instalação e uso em aparelhos ainda pendentes. Nenhum dos hashes é prova de publicação/aceite no alvo produção.

**R2 primário (bloqueio resolvido em 29/12):** a migração `20261228-r2-primary-internal.sql` e seu retorno continuam exclusivos da homologação (fixture fixa). Na produção, a etapa 7 usa `20261229-r2-primary-companies.sql`, gerada a partir dela por `tools/r2_primary_companies_v1/build.py`: lista de empresas liberadas (vazia ao aplicar, nada muda), limite por empresa e total, e as mesmas oito funções da 20261228. Decisões do Luan: piloto **Blocos**, 1 GiB por empresa, 9 GiB no total. Desenho e testes: `docs/R2_PRIMARIO_PRODUCAO_20261229.md`. A 20261228 segue exclusiva da homologação. Não executar esse SQL em produção, nem fabricar a fixture ou retirar a guarda. A migração da diretoria está expressamente marcada QA-only; revisar a promoção do conjunto. Preservar o comportamento atual até autorização.

A etapa 0 é o esquema anterior, não nova migração. Se o inventário da produção indicar versão parcial, identificar hashes antes de qualquer decisão.
| Ordem | Arquivo(s) | Evidência e dependência | Reversão / critério |
|---|---|---|---|
| 0 | esquema limpo de 22/12 | verificar versão exata, roles, RLS, visibilidade, epoch e guardas de gravação | restaurar snapshot anterior, não importar dados QA |
| 1 | `20261223-publication-finalized-guard.sql` → `20261223-publication-source-projection.sql` → `20261223-publication-media-share.sql` | PR #115, aplicado como estado final numa transação 23/12, 154 funções | `20261223-publication-rollback.sql`; verificar hash anterior, contagens, ACL; sem apagar publicações reais |
| 2 | `20261223-publication-media-management.sql` | após as 3 anteriores; gerenciamento de compartilhamento; validação em QA e CI subsequente | `20261223-publication-media-management-rollback.sql`; preservar vínculos |
| 3 | `20261225-original-panel-config.sql` | configuração do painel e saúde compatível | `20261225-original-panel-config-rollback.sql`; exportar configurações antes |
| 4 | `20261228-original-client-invite.sql` | deploy QA 2562638 antes do SQL; convite e primeiro acesso | `...-rollback.sql`; desligar novos convites; preservar/examinar contas aceitas e convites pendentes antes do retorno |
| 5 | `20261228-original-panel-session-sliding.sql` | sessão com renovação e teto absoluto, função presente QA | `...-rollback.sql`; forçar novo login, conferir expiração |
| 6 | `20261228-r2-published-report-backfill.sql` | cópia de PDF externo publicado com recibo verificado; não reabre relatório | `...-rollback.sql`; manter objeto/recibo; não apagar blob existente |
| 7 | `20261229-r2-primary-companies.sql` | no lugar da 20261228 (exclusiva da homologação); servidor compatível antes; lista vazia ao aplicar; piloto liberado depois (seção 4.1) | primeiro desligar escrita primária, restaurar bytea de todos os objetos primários por função autorizada e verificar SHA/tamanho; só então `...-rollback.sql`. Se não couber no Neon, interromper e manter serviço compatível; não perder mídia |
| 8 | `20261228-publication-pdf-replacement.sql` | após R2 primário; documento PDF_SUBSTITUICAO_HOMOLOGACAO_REAL | `...-rollback.sql`; manter originais e novas versões, conferir retirada e links |
| 9 | `20261228-original-panel-management.sql` | deploy 2563122 antes do SQL; gerência e caixa de entrada | `...-rollback.sql` pode destruir registros; não executar se houver dados; exportar e validar recuperação, preferir desligar escrita |
| 10 | `20261228-technical-documents.sql` | deploy 2563804 antes do SQL; documentos e imagens | `...-rollback.sql` apaga documentos; **não executar com dados reais sem backup/restauração validada**; desligar sync e preservar local e R2 |
| 11 | `20261228-cipa-member-invite.sql` | após convite de cliente; deploy e migração QA 28/12 | `...-rollback.sql` exclui convites, não integrantes aceitos; bloquear convites, exportar histórico, gerir acessos já aceitos |
| 12 | `20261228-original-panel-management-archive.sql` | depende de 9; arquivamento lógico, integrado por Claude e publicado QA deploy 2565916 | `...-archive-rollback.sql` mantém colunas e exclusão, nunca recuperar registros arquivados silenciosamente |
| 13 | `20261228-original-group-manual.sql` | depende de grupos/unidades e R2 privado, publicada QA em 2565916, testes SQL com reversão/reaplicação confirmados por Claude | `...-rollback.sql` elimina só função; preservar histórico e objetos |
| 14 | `20261228-original-admin-published-media.sql` | depende da etapa R2 e visibilidade; publicado QA deploy 2565916 | `...-rollback.sql` remove consulta ADM, não apaga mídia |
| 15 | `20261229-original-director-access.sql` | integrada e função presente QA, 259/259 servidor na integração; depende de 4, 7, 11, 13; confirmar release Fly e aceite por grupo/unidade | `20261229-original-director-access-rollback.sql` fecha função, remove sessões, mantém histórico/identidades |
| 16 | `20261229-cipa-member-access-lifecycle.sql` | após convite CIPA e diretoria; QA deploy 2566254 antes do SQL e 2566283 com sync completo; SQL/CI aprovados; revisão independente com pendências | `20261229-cipa-member-access-lifecycle-rollback.sql` restaura função anterior, não desfaz revogações, reconduções, datas nem cancelamentos já ocorridos; bloquear rotas do ciclo antes |
| 17 | `20261229-client-invite-conflicts.sql` | depende das tabelas cliente, CIPA e diretoria; integrada 30c3662b + b4eb68fb, QA conferido; SQL nos dois estados e teste concorrente aprovados | `20261229-client-invite-conflicts-rollback.sql` restaura função anterior, não reabre convites cancelados nem remove histórico |
| 18 | `20261229-cipa-member-review-fixes.sql` | depende de 16 e 17; correções da revisão independente (CICLO-01 a 08); aplicada no QA em 29/12 pelo Claude, conferida com o verificador; SQL local, concorrência com 2 e 3 sessões e mutantes aprovados | `20261229-cipa-member-review-fixes-rollback.sql` restaura `cipa_member_invite_v1` (dfc5adbc) e `cipa_member_scope` (c82b6fb7); não reabre convites encerrados com o mandato |

O backfill exige verificar a família de recibos e a versão de função **antes** de ordenar com R2 primário, pois alguns arquivos redefinem a mesma função. O histórico QA indica backfill antes de escrita primária; a versão final/replay deve reproduzir o corpo e ACL de cada função, não simplesmente executar todas as migrações em ordem alfabética. Publicação automática Web é patch de aplicativo e flags, não nova migração isolada. Conferir também schema e mudanças sem arquivo de migração (flags de acesso Web, definição de perfil/permissões, auth e papel de banco) e produzir manifesto exato da variante promovida, testado por Claude; não tratar o plano como script.

### 2.1. MD5 esperado de cada etapa (corpo da função)

Valores abaixo são calculados dos arquivos fixados em b4eb68fb; estados intermediários podem ter sido substituídos na mesma transação ou por etapa ulterior. Os hashes finais foram confrontados com o catálogo QA. A coluna não usa hash do arquivo inteiro/`pg_get_functiondef`; o verificador compara `md5(prosrc)`.

| Arquivo SQL | Função e MD5 ao fim da etapa |
|---|---|
| `20261223-publication-finalized-guard.sql` | `publish_synced_inspection` = `64e3bd1fa75d204c4a96fd1d8f14954e` |
| `20261223-publication-source-projection.sql` | `original_publication_time_v1` = `dd2b29b852752249d69c7979678d1ed9`; `original_publication_projection_v1` = `565490a67153037886fa3fcfe6c5a924`; `publish_synced_inspection` = `dd0be9683255a5dd1afd6d0798c0f166` |
| `20261223-publication-media-share.sql` | `original_publication_media_v1` = `cd34ab14abb112731bf6803f95fefa21` |
| `20261223-publication-media-management.sql` | `original_publication_media_v1` = `a041f8396626af4192b8f410438940b1` |
| `20261225-original-panel-config.sql` | `original_panel_config_valid_v1` = `24c8ba2287eca388ed9f429a7240942b`; `original_panel_config_v1` = `e599b08cc935861a912d222995655b2d` |
| `20261228-original-client-invite.sql` | `original_client_invite_v1` = `95caaaf962d07091ab28a9ad32bc6004` |
| `20261228-original-panel-session-sliding.sql` | `original_panel_session_v1` = `426c12c9064d8650b4eee35cb3f5e232` |
| `20261228-r2-published-report-backfill.sql` | `r2_shadow_receipt_v1` = `1794052a1dbbf6a253fe30de59523aa1` |
| `20261229-r2-primary-companies.sql` | `r2_primary_internal_v1` = `ea7811b8e156888f7a1f8d0b609e666c`; `r2_primary_internal_restore_v1` = `583534c3d945aa483e999692c546889f`; `r2_primary_enabled_v1` = `d125512ea4c15bd115937549bd981e92`; mesmas funções copiadas da 20261228 (homologação: `2e59cac3cd9938e0dc02a071060e380f` e `adcedc7d7718b6dfd48eae4199c8cc74` antes da promoção): `private_media_put_v1` = `e54227b5b6bc834a2fbf1f695fe1750b`; `ronda_photo_put_v1` = `0f893b19ae78dc6b54ceca49ea23a904`; `private_media_get_v1` = `0936e72de4d84088d1d7e3b30036da51`; `internal_media_object_v1` = `3bef09b132f2663f11e27d089a4a7f6b`; `r2_shadow_receipt_v1` = `91ddcda7fa19e43c5ba673a0571a6424`; `portal_media_v1` = `dc08024d9d09595d54df46cef51d7589`; `original_publication_media_v1` = `d804fbfedab9380e8c2211ec86ada7cf`; `original_client_pdfs_v1` = `54366a277a9a53855b75b1fc3c15fe46` |
| `20261228-publication-pdf-replacement.sql` | `original_publication_media_v1` = `04b9a52c7a8268d3293a462b0d4f05de` |
| `20261228-original-panel-management.sql` | `original_management_record_v1` = `17d5cecb4df72e59bec9ecf3b253de72`; `treatment_inbox_v1` = `c203f3e2630d23d673f686f7f334f2aa` |
| `20261228-technical-documents.sql` | `technical_document_v1` = `ed39bbc81f31b6c4fbbe8a4201d398ec` |
| `20261228-cipa-member-invite.sql` | `cipa_member_invite_v1` = `2431089be05ea6cad23be3a8644b5e01` |
| `20261228-original-panel-management-archive.sql` | `original_management_record_v1` = `13e86ee3ec3a3786928f6cb2d0d507a9` |
| `20261228-original-group-manual.sql` | `original_group_manual_v1` = `1deda11e4ec86a921b8f027ec1af8521` |
| `20261228-original-admin-published-media.sql` | `original_admin_published_media_v1` = `9606136bad3ea58fb3f4978ef3089afe` |
| `20261229-original-director-access.sql` | `original_director_v1` = `7bd8e8fa9c5336bfc24c49381a9bf4db` |
| `20261229-cipa-member-access-lifecycle.sql` | `cipa_member_invite_v1` = `dfc5adbcced6f9ec555a024acfe0d055` |
| `20261229-client-invite-conflicts.sql` | `original_client_invite_v1` = `b769c9bedc3b59e3cc1a51a945f2665b` |
| `20261229-cipa-member-review-fixes.sql` | `cipa_member_invite_v1` = `3b49205044d16d790186ed864a5a8375`; `cipa_member_scope` = `3bec0099f7decd091344bc216705a01d` |

### 2.2. Ordem de retorno, inversa das dependências

Antes de cada retorno, parar as escritas da família afetada, preservar dados e testar leitura com a versão anterior. **Não é rollback automático**: operação destrutiva exige backup recuperável/testado e autorização. Retornar só fases realmente aplicadas, de preferência por forward-fix ou desligamento de gates. A ordem completa de referência (prefixo central_neon/migrations/):

1. `20261229-cipa-member-review-fixes-rollback.sql`
2. `20261229-client-invite-conflicts-rollback.sql`
3. `20261229-cipa-member-access-lifecycle-rollback.sql`
4. `20261229-original-director-access-rollback.sql`
5. `20261228-original-admin-published-media-rollback.sql`
6. `20261228-original-group-manual-rollback.sql`
7. `20261228-original-panel-management-archive-rollback.sql`
8. `20261228-cipa-member-invite-rollback.sql`
9. `20261228-technical-documents-rollback.sql`
10. `20261228-original-panel-management-rollback.sql`
11. `20261228-publication-pdf-replacement-rollback.sql`
12. `20261229-r2-primary-companies-rollback.sql` (antes: tirar todas as empresas da lista e restaurar cada foto só no R2)
13. `20261228-r2-published-report-backfill-rollback.sql`
14. `20261228-original-panel-session-sliding-rollback.sql`
15. `20261228-original-client-invite-rollback.sql`
16. `20261225-original-panel-config-rollback.sql`
17. `20261223-publication-media-management-rollback.sql`
18. `20261223-publication-rollback.sql`

O último script retorna o conjunto 23/12 (não três retornos separados). Para R2 primário, primeiro impedir novas reservas, reidratar **todos** os bytes primários e verificar tamanho/hash; se a quota impedir, manter leitura compatível e parar o rollback, nunca apagar mídia. Os scripts de R2 QA e de retorno do piloto não são scripts de produção. Retorno de convite/ciclo não desfaz as mutações de negócio; o de gestão/documentos/convites/config pode perder tabelas/histórico e não deve ser executado com registros reais sem procedimento de recuperação. Retorno da diretoria revoga sessões; manter tabelas privadas.

### 2.3. Verificador de pré-produção (somente leitura)

`tools/preproducao_v1/verificar.sql` retorna 50 linhas esperadas (28 funções, 16 tabelas, quatro colunas, um CHECK e um conjunto de papéis) com OK, FALTA ou DIFERENTE, valores de catálogo esperados/atuais, sem executar funções da aplicação. Compara assinatura, MD5, SECURITY DEFINER, owner, search_path, ACL direta, privilégios efetivos API/login, RLS conforme esquema real e ausência de acesso direto às tabelas. Auxiliares privadas (incluindo cipa_member_scope) não têm GRANT à API. O papel de login deve poder SET ROLE API, mas não herdar privilégios automaticamente. Administradores do banco têm poderes próprios; inventariar separadamente a associação de outros papéis privilegiados. Não é auditoria de todo o esquema de 91 tabelas base nem substitui a sonda ou testes de escopo.

Claude executa, de conexão direta explicitamente verificada no QA, usando papel autorizado de leitura de catálogos:

`psql -X -v ON_ERROR_STOP=1 -f tools/preproducao_v1/verificar.sql`

Nenhuma credencial no argumento/log. SQL abre transação READ ONLY e finaliza ROLLBACK; resultados de divergência são linhas, não exit code de erro. Contar resultados, exigir 50 linhas, nenhuma FALTA/DIFERENTE para o estado QA fixado; qualquer alteração válida exige atualizar manifesto a partir dos SQL revisados e provas QA, nunca copiar o hash de um objeto inesperado. Antes da produção, com autorização, executar para inventário e comparar com baseline **apropriado à fase**: faltas pré-migração podem ser esperadas, diferenças não autorizadas bloqueiam. Após promoção R2/ciclo e novo ensaio, atualizar os hashes do candidato de produção antes da verificação final. Não aceitar 47 OK de um alvo que não foi verificado externamente. O verificador não conhece identificador Neon da conexão e não lê linhas de negócio. Não foi executado contra QA ou produção nesta entrega, apenas consultas de catálogo específicas separadas.

**Ordem operacional futura:** preparar servidor compatível com esquema anterior e posterior, publicar com funcionalidades novas desligadas, verificar saúde; aplicar uma fase transacional, conferir saúde/ACL/fingerprint/tabelas e só então ativar etapas. Nunca ligar primeiro a escrita R2 ou convites antes do SQL. Não combinar scripts que contêm BEGIN/COMMIT em uma transação externa sem adaptar de forma revisada. Usar conexão direta do papel autorizado, guardas explícitas de ambiente, sem mostrar credenciais.

**Ensaio em cópia descartável da produção (29/12):** ida 20/20, verificador 50/50, volta 18/18 com funções e políticas idênticas às da produção, ida de novo 20/20. Detalhes em `docs/ENSAIO_PRODUCAO_20261229.md`.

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

**Não ligar em produção** as flags com guarda exclusiva QA: `SST_ORIGINAL_FULL_PANEL_QA`, `SST_CLIENT_INVITE_QA`, `SST_FIRST_ACCESS_QA_BINDINGS`, `SST_R2_PRIMARY_INTERNAL_QA`, `SST_CIPA_STAFF_QA`, `SST_CIPA_STAFF_WRITE_QA`, `SST_CIPA_MEMBER_QA`, `SST_CIPA_MEMBER_WRITE_QA`, `SST_CIPA_MEMBER_INVITE_QA`, `SST_TECH_DOCUMENTS_QA`, `SST_DIRECTOR_INVITE_QA`, `SST_TECH_LEGACY_QA`, flags de piloto/QA compiladas. Os gates hoje recusam produção, **não basta trocar .toml ou retirar o sufixo QA**: implementar promoção explícita por alvo, testes de recusa cruzada, e revisão de segurança. `SST_TECH_PUBLICATION_STAGE`, `SST_TECH_PUBLICATION_MEDIA_STAGE`, `SST_TECH_WEB_ENROLL_STAGE` ficam desligadas até confirmação de paridade, escopo, grant e aceitação desse estágio na produção. Manter `SST_NATIVE_ENABLED=false` enquanto o produto exige esse gate fixo. Não declarar pronta somente com /api/health.

### 3.1. Gates da diretoria e da Minha CIPA, explicitamente

Valores QA abaixo vêm do manifesto Fly e do build fixados na base; variável ausente significa desligada. **Produção hoje = ausente (não definir "false" quando a guarda rejeita qualquer presença)**. Coluna final é o destino funcional pretendido, ainda sem flag de produção implementada; não inventar nome efetivo nem mudar apenas o sufixo. O código atual valida app/origem/ambiente QA e aborta ou fecha rotas se configurado indevidamente.

| Flag atual | QA | Produção hoje / destino após promoção e aceite |
|---|---|---|
| SST_DIRECTOR_INVITE_QA | true | ausente; gate próprio de diretoria por alvo, leitura por grupo/unidade e convite autenticado; requer painel completo, primeiro acesso e cliente convites |
| SST_CIPA_STAFF_QA | true | ausente; consulta técnico/ADM somente após promoção |
| SST_CIPA_STAFF_WRITE_QA | true | ausente; gravação técnico/ADM depois de testar sync obrigatório e retorno |
| SST_CIPA_MEMBER_QA | true | ausente; dashboard/rotas de integrante somente com scope vigente, identidade e aparato de staff promovidos |
| SST_CIPA_MEMBER_WRITE_QA | true | ausente; libera ações do integrante só depois de testes de revogação, atribuição, fotos, assinaturas |
| SST_CIPA_MEMBER_INVITE_QA | true | ausente; convite, recondução, revoke e sync; depende de staff write, primeiro acesso e convite cliente. Separar capacidade de sync/revogação de nova emissão na promoção |
| SST_CIPA_MEMBER_ORIGINAL_QA | true (define Web) | ausente; entrada /minha-cipa somente no bundle oficial com configuração de alvo revisada |
| SST_CLIENT_INVITE_QA / SST_ORIGINAL_FULL_PANEL_QA | true | ausentes; promover juntos com 1º acesso e revisão do painel |
| SST_FIRST_ACCESS_QA_BINDINGS | ausente no modo convite | ausente; não reutilizar allowlist QA nem configurações de administrador |
| SST_TECH_DOCUMENTS_QA | true | ausente; promover sync técnico e revisar persistência/escopo |
| SST_TECH_LEGACY_QA | true | ausente; ações antigas do app do técnico (agenda primeiro) na Central nova. Promover junto com a migração `20261229-technician-agenda.sql` e a sua volta, que ainda não estão na lista de 20 migrações desta produção |
| SST_NEON_ORIGINAL_RONDA_SYNC_QA | true (define Web, Android e Windows de homologação) | ausente; Ronda Expressa na Central (itens e fotos). Na produção falta o caminho das fotos da Ronda no R2 por empresa (hoje as fotos da Ronda vão para a tabela QA `ronda_private_media_v1`, migração 065, só homologação) |
| SST_R2_PRIMARY_INTERNAL_QA | true (empresa fictícia B) | ausente; nunca ligar junto com a chave por empresa |
| SST_R2_PRIMARY_COMPANIES | ausente (pode ser ensaiada no lugar da chave QA) | `true` só no passo 4.1, depois da migração 7 e da prontidão |
| SST_NEON_ORIGINAL_QA / SST_NEON_ORIGINAL_SAVE_QA | defines QA | ausentes; equivalente de produção depende da montagem original, não build QA |
| SST_NEON_ORIGINAL_WEB_AUTO_PUBLICATION_QA | define Web QA | ausente; só publicação inicial Web com confirmação/opt-out e fila idempotente, não nativos nem republicação |
| SST_NEON_ORIGINAL_SIGNATURE_QA / SST_NEON_ORIGINAL_SIGNATURE_UPLOAD_QA | defines Web QA | ausentes; assinatura somente após revisão dos gates e testes de upload |
| SST_NATIVE_ENABLED | false | false (gate obrigatório hoje) |

Antes de abrir cadastros oficiais, conferir Neon Auth do alvo oficial, exigência de verificação por e-mail e revogação de sessões em reset; nunca copiar identidades QA. Na transição, testar primeiro acesso de todos os tipos com e-mails de teste autorizados, sem envio acidental a cliente real. A versão de produção exige gates explícitos e novos testes de recusa entre alvos. Se config do provedor não corresponder, não abrir convites.


### Segredos (somente nomes)

- Fly: `SST_DATABASE_URL`, `SST_LOGIN_LIMIT_SECRET`; QA: `SST_R2_QA_MEDIA_ACCESS_KEY_ID`, `SST_R2_QA_MEDIA_TOKEN`; produção: `SST_R2_PROD_ACCESS_KEY_ID`, `SST_R2_PROD_TOKEN`. Tokens com leitura/escrita exclusivamente do bucket correto, papel PostgreSQL limitado, senha única de cada branch. Configurações de identificação do primeiro acesso (`SST_FIRST_ACCESS_EMAIL_SHA256`, `SST_FIRST_ACCESS_SUBJECT`) tratadas como restritas; não copiar do QA.
- Android release: `AUDITAR_ANDROID_KEYSTORE_B64`, `AUDITAR_ANDROID_KEY_ALIAS`, `AUDITAR_ANDROID_KEY_PASSWORD`, `AUDITAR_ANDROID_STORE_PASSWORD`, `AUDITAR_ANDROID_SIGNER_SHA256`. Preservar certificado de produção; não exportar chave para o repositório/chat.
- Provedor de e-mail/IA: inventariar credenciais existentes por nome no fluxo real, sem criar nem trocar chaves por suposição. Confirmar capacidade, envio, domínio e finalidade antes de habilitar. Nenhuma senha/token deve ser introduzida em toml/commit/log.

## 4. Compilação e publicação coordenadas (só depois da autorização)

1. Verificar checkpoint original e patches exatos (cada âncora uma vez), paridade dos módulos, release anterior, SHA de origem. Reproduzir build QA comprovado por `.github/workflows/prepare-sst-fly-homologacao.yml` e `.github/workflows/build-sst-native-fly-qa.yml`, sem disparar novas execuções para este documento. Fazer pipeline de **produção separado**, revisar alvo/release e não usar branches de build QA. Compilar Web com o target de produção suportado pelo patch original, origem/epoch de produção e flags promovidas testadas; não reutilizar `main.dart.js` QA nem pacote com etiqueta fictícia. Verificar manifesto, hashes, navegação, modelos, fontes, PDF e investigação.
2. Android: Flutter release assinado com **mesmo applicationId/certificado da versão de produção**, versionCode superior, sem sufixo flyqa. Windows: release completo com versão monotônica, instalação e atualização preservando SQLite e arquivos; checar assinatura/canal já utilizado. Testar atualização em cópia de dados locais fictícia e offline; não trocar o app do usuário sem autorização. O APK Minha CIPA integrante é uma entrega distinta e depende de homologação.
3. Garantir produção rejeita pacote QA e QA rejeita pacote de produção; verificar destino, auth, epoch e banco/bucket antes do release. Revisar imagem/commit, backup anterior e estratégia de retorno. Usar uma janela e publicar por SHA autorizado, não por branch em movimento.

### 4.1 Piloto do R2 primário (decisão do Luan, 29/12)

1. Depois da migração 7 e do servidor com a prontidão `primary_media_companies`, conferir o cadastro da Blocos na produção (id e nome exatos) com o Luan. Em 29/12 o banco de produção estava limpo (0 empresas): a Blocos precisa ser cadastrada antes.
2. Publicar o servidor com `SST_R2_PRIMARY_COMPANIES=true` (as fases de mídia `SST_MEDIA_STAGE`, `SST_TECH_PUBLICATION_MEDIA_STAGE` e `SST_CLIENT_MEDIA_STAGE` ligadas; sem `SST_R2_PRIMARY_INTERNAL_QA`).
3. Como dono do banco, numa transação: limite total de 9 GiB (`r2_primary_settings_v1`) e a Blocos com 1 GiB (`r2_primary_companies_v1`). Conferir antes de confirmar.
4. Acompanhar alguns dias: envios da Blocos só no R2, das outras empresas como hoje. Liberar as demais só com nova autorização.
5. Voltar: tirar a empresa da lista (fotos já enviadas continuam legíveis). Retorno completo só pelo item 12 da seção de retorno.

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

## 6. Aceite do usuário por perfil e plataforma (registrar evidência real)

Use duas empresas e grupos fictícios A/B sem dados reais, contas distintas e aparelhos separados. Para cada linha: anotar ambiente, SHA/release, versão/app, resultado, data e evidência sem segredos. **Todos os itens pendentes até o teste humano ser registrado**; SQL/CI aprovados não substituem instalação/login. Onde a função não é ofertada por desenho (ex. publicação automática nativa), testar que não aparece e que o fluxo original continua.

| Perfil / plataforma | Fluxo mínimo obrigatório | Negative / isolamento |
|---|---|---|
| Técnico Web | login; vistorias/checklists, ronda, modelos extras, investigação guiada; finalizar e sincronizar, fila publicação automática opt-in/opt-out, PDF/foto/assinatura manual, substituição e retirada; APR/PT/AR/PET/relatórios e fotos em dois aparelhos; CIPA mandato/convite/revogação/recondução | B negada, rascunho não publicado, sem duplicação, ação concluída intacta, no offline mantém fila e recuperação; não compartilha mídia por publicar |
| Técnico Android | instalar APK QA ao lado do oficial, login, câmera/assinatura, criação/edição offline, reabrir e sync após sinal; conferir documentos com Web/Windows; publicação manual conforme recurso, ciclo CIPA com rede | sessão fechada, filas/conflitos, aparelho sem acesso a B; atualização de produção preserva dados locais, certificado/app ID; não ativar auto-publicação QA no nativo |
| Técnico Windows | instalar pacote QA lado a lado; login, criação/importação, relatório/PDF, dados técnicos e CIPA; teste bidirecional com Android e Web, perda de rede, fechar/reabrir | nenhum vazamento de conta/empresa, arquivos preservados; testar atualização oficial em cópia fictícia |
| ADM Web | login, cadastro/grupos/unidades, configurações, convite/cancelamento de cliente e diretoria, registros/tratativas/arquivamento, fotos/PDF e gestão manual de grupo | papel sem escopo não edita unidade/registro estranho; convite vencido preserva histórico; conflito de perfil explicado; cancelamento impede 1º acesso; exclusão lógica não remove anexos |
| Cliente Web | convite → código → senha → login; vistorias finalizadas, não conformidades e recomendações; ação corretiva, prioridades/prazo, anexos; PDF/foto, retirada/substituição; sessões | não vê B/nem grupo só por vínculo individual; PDF/rascunho/retirado negado; ação concluída intacta após sync; não entra como técnico/diretor/CIPA |
| Diretoria Web | convite → código → senha → login; visualizar exclusivamente grupos/unidades atribuídos, PDF/foto autorizados; expiração e retirada de escopo revogam acesso com sessão aberta | não amplia cliente individual, vê somente leitura aprovada, acessos B/unidade excluída e rascunho recusados; convite conflitante recusado e vencido não trava |
| Integrante Minha CIPA Web e APK Android separado | convite CIPA → primeiro acesso via Web → mesma conta no APK, dashboard, reunião/presença/ata/assinatura/ação e fotos quando atribuídas; técnico encerra acesso e mandato, próxima requisição com JWT anterior negada; reconduz ao novo mandato com mesma senha | não acessa SST/cliente/diretoria, outro membro/mandato/empresa negados, histórico permanece; convite anterior encerrado não concede, testar concorrência e estados de CICLO-01..08 |
| Todos | logout, login expirado, recuperação de senha, códigos incorretos/vencidos, limites, indisponibilidade e retomar; recusa de pacote/tokens/endpoint cruzados QA↔prod | nada real lido/escrito nos ensaios, zero credenciais em log/URL, autorização por servidor não UI |

Não divulgar APK/Windows oficial sem assinatura/versão e homologação. Confirmar download dos artefatos QA válidos até 11/01 e manter checkpoint de fonte; só Claude compila/publica. Registrar saúde, testes negativos, migrações e aceite por perfil, e somente depois solicitar aprovação da janela oficial.


Fontes internas: `docs/REVISAO_PR115_E_HOMOLOGACAO_FLY_20261223.md`, `CONTINUACAO_GESTAO_MEDIA_QA_20261223.md`, `HOMOLOGACAO_REAL_SST_20261228.md`, `CONVITE_CLIENTE_20261228.md`, `R2_BACKFILL_PDF_PUBLICADO_20261228.md`, `R2_PRIMARY_INTERNAL_HOMOLOGACAO_REAL_20261228.md`, `PDF_SUBSTITUICAO_HOMOLOGACAO_REAL_20261228.md`, `PUBLICACAO_AUTOMATICA_WEB_CANDIDATA_20261228.md`, `GESTAO_PAINEL_20261228.md`, `DOCUMENTOS_TECNICOS_SYNC_20261228.md`, `CIPA_TECNICO_FLY_20261228.md`, `MINHA_CIPA_FLY_20261228.md`, documentos CHATGPT_* e `ROTEIRO_HOMOLOGACAO_USUARIO_20261228.md`.

