# Homologação exclusiva — cadastro de empresas e usuários (09/12/2026)

## Identificação
- Base: 683b6b5f2ffadef4ce02baf1c5d8304bbbe7d300.
- Branch Git: feature/sst-cadastro-usuarios; sem merge, deploy ou alterações na branch de integração.
- Neon: projeto tst, branch exclusiva sst-cadastro-usuarios-qa-20261209 (br-nameless-hat-beir83ow), derivada da homologação, não da produção.
- A migração 092 foi aplicada somente nessa branch Neon. Nenhum cadastro antigo foi importado para produção. Os dados sintéticos inseridos pelo teste foram revertidos.

## Commits e evidências
- 8eca55b16b43562b204916bbafda308c6360e471 — central_neon/migrations/092-original-cadastro-usuarios.sql.
- c4d2256c3891110780d78d6b87b32a73086d361d — central_neon/tests/original-cadastro-usuarios-qa.sql.
- 39375834aea68b1986a2e4b31a3d3141f52e8fc1 — central_neon/native-router.mjs, rotas isoladas de edição de empresa, preparação e edição/ativação de técnico.
- ba69c5fc86a4d3c66e339049122c0ccebd928145 — central_neon/native-router.test.mjs, regressões e negativas.
- 10354405c10c06db3b7785daeebc30228d45b60d — .github/workflows/test-sst-cadastro-usuarios.yml.
- CI [run 48391518249](https://github.com/tstauditarsolucoes-tech/auditar-sst/actions/runs/48391518249): conclusão success, node --check e node --test aprovados.

## SQL executado e aprovado
Criação de duas empresas sintéticas, edição dos campos nome/CNPJ/cidade/UF, bloqueio de CNPJ repetido, bloqueio de provedor inexistente, preparação inativa de novo técnico com conta de provedor simulada, repetição idempotente, sessão negada antes da ativação, ativação com duas empresas, bloqueio de alterações pelo técnico, retirada de vínculo, desativação, sessão negada após desativação e ausência dos registros sintéticos ao fim.
O fixture do provedor contém uma credencial não funcional, não representa login real nem verificação de e-mail pelo provedor.

As três funções novas não têm EXECUTE para PUBLIC nem para auditar_sst_api, confirmado diretamente em pg_proc/ACL na branch isolada. O roteador exige allowRegistrationWrite=true (default false), administrador global e validação de formato, sem permitir role/admin, allCompanies ou permissões arbitrárias pelo corpo da requisição. Nenhuma senha é criada na base SST.

## Decisões de isolamento
- Só técnicos novos inscritos pela nova função podem ser editados/ativados por ela; não reativar usuários históricos, não alterar administrador existente, não criar novos administradores, clientes ou vínculos CIPA automaticamente.
- A edição de empresa exige empresa ativa e vínculo administrativo do ator; não reativa empresas arquivadas.
- Acesso por papel técnico e empresas explícitas; permissões finas originais não foram migradas nem substituídas.
- Escrita da API permanece fechada; sem GRANT, deploy ou alteração de configuração compartilhada.
- Não houve mudança em IA, Painel do Cliente, Apps Script, mídia, sincronização ou CIPA.

## Pendências para integração (não homologado operacionalmente)
1. Conectar a interface original de cadastro/edição de empresas e Usuários e acessos aos novos endpoints, reconciliar edição de cadastro local com a Central sem sobrescrever rascunhos.
2. Implementar vínculo por e-mail/convite e verificação real pelo Neon Auth (a rota candidata usa subject UUID já verificado). Aprovar contas ADM e técnica reais, validar login, sessão e logout.
3. Revisar permissões granulares legadas e política de criação/alteração de ADM; definir ativação/desativação de empresas se necessária. Não alterar cliente/CIPA sem coordenação.
4. Após revisão de segurança, autorizar EXECUTE apenas à API, habilitar flag no ambiente exclusivo e executar testes de integração HTTP reais, incluindo acesso entre empresas e revogação.
5. Homologar Android, Windows e Web em clientes reais. CI de roteador e SQL não equivalem a homologação completa.
6. Coordenar numeração da migração 092 e eventual conflito em native-router.mjs com as demais branches antes do merge. Não fazer merge diretamente na branch de integração.

## Segunda rodada — interface original e cadastro por e-mail (09/12/2026)

- 0b3f39b: migração 093, preparação por e-mail de conta já verificada pelo provedor, identificador legado determinístico e consulta de vínculos de técnicos inscritos.
- f0c9252, 6bb4d55: rotas administrativas por e-mail e detalhe, com testes de rejeição.
- 08d9df5, 067c2b7: métodos do cliente Dart e formulário original Usuários e acessos, seleção de empresas e ativação explícita.
- ca15620: testes SQL de e-mail e detalhe; fixtures revertidos.
- 837ee33: vínculo candidato da edição de empresa ao método original updateCompany, com parada da montagem se o método não corresponder ao contrato esperado.
- 892ac9b, d6df430, d56bab4, da4c34b: testes Dart, análise Flutter isolada, contrato de ligação do formulário e permissão PUT Web restrita às duas rotas cadastrais.
- f1c65c9: teste de privilégios mínimos com GRANT temporário e rollback, sem deixar concessões de execução nem fixtures.

Evidências confirmadas:
- CI [48392761964](https://github.com/tstauditarsolucoes-tech/auditar-sst/actions/runs/48392761964): ambos os jobs concluídos com sucesso, node --check, node --test, flutter analyze das fontes de cadastro, teste Dart e contrato Python de updateCompany aprovados. A análise Flutter foi em projeto mínimo contendo as fontes reais, NÃO uma montagem integral nem teste de instalação.
- Migração 093 aplicada e testes SQL de e-mail/detalhe e de privilégios executados com sucesso na branch Neon br-nameless-hat-beir83ow. Zero inscrições de técnico após rollback. Um ADM existente e zero técnicos ativos no banco isolado; nenhuma conta real alterada.
- Configuração Neon Auth existe na branch isolada. A conta sintética SQL não equivale a login real, envio de convite ou verificação real de e-mail.

Restrições mantidas:
- O formulário novo depende de SST_NEON_REGISTRATION_WRITE_QA=true (default false). A API depende de allowRegistrationWrite=true (default false). Não houve deploy, mudança de configuração de host compartilhado ou concessão permanente de EXECUTE às novas funções.
- O formulário usa a conta Neon Auth já verificada; não envia convites, não cria senha nem provisiona automaticamente o provedor. Cadastro ADM existente, contas históricas, permissões finas e CIPA não são editáveis pelo fluxo candidato.
- O contrato de edição de empresa foi testado com uma estrutura sintética que reproduz a assinatura esperada; ainda deve passar pela montagem integral do original e conciliação de dados locais em outros dispositivos.
- A ativação/revogação de empresas arquivadas e a criação de novos ADM exigem política própria para evitar reativação de testes históricos.
- A composição de hospedagem atual restringe explicitamente a branch e o host anteriores. Para o teste HTTP real deve-se preparar a configuração exclusiva e a concessão mínima revisada; não apontar o host compartilhado para o banco isolado. Sem credenciais de teste válidas e confirmação de verificação real do provedor, o login operacional não está homologado.
- Coordenar com a frente Web e sincronização as alterações nos arquivos compartilhados neon_browser_transport_v1.dart, neon_device_auth_v1.dart e patch_neon_original_entry_qa_v1.py. A montagem integral não foi executada nesta rodada.

## Terceira rodada — ciclo de empresas e estado de autenticação (09/12/2026)

- 3273d58 / 18d4e43: migração 094 e teste de ciclo de empresas novas, sem backfill de cadastros históricos.
- 985ae18 / e4c6b0a: API administrativa de diretório e status; seleção de v3 somente quando a escrita de cadastro está habilitada.
- d98869b: montagem da base Android v3.29.66 e conferência dos métodos reais insertCompany/updateCompany. CI 48434455373 aprovado; não equivale à montagem integral da versão final nem instalação.
- 785bf68 / e116c0f / 3e2d039: cliente Dart e Web para ciclo de empresas; regressões do cliente.
- b4e9877: inventário das permissões originais na base Android; CI 48434684808 confirmou papel admin/técnico, allCompanies e seleção companyIds. Não foram encontradas chaves de permissões granulares nos arquivos auditados dessa base. A configuração de allCompanies para técnico ainda não foi habilitada na Central.
- 17d43cb / 59b797e / b0173f1: migração 095, verificação de identidade do provedor em cada consulta de device_session e testes de negação de ADM/técnico não verificado, banido, sem conta ou credencial. Somente a sessão nativa foi alterada; não foram modificadas sessões do Painel do Cliente ou CIPA.
- a26037c: corrigida falha de sintaxe no transporte Web detectada pelo CI 48434684808; revalidação da correção no CI 48434992722.

Evidências do banco isolado br-nameless-hat-beir83ow:
- Migrações 094 e 095 aplicadas. As cinco suites SQL de cadastro, e-mail, privilégios, ciclo empresarial e identidade do provedor foram executadas novamente e aprovadas após a 095.
- Zero registros nas tabelas novas de inscrição de empresas e técnicos após os testes. Nenhum fixture remanescente.
- A configuração do Neon Auth tem e-mail/senha habilitados, cadastro público desabilitado, exigência de verificação por OTP no login e revogação de sessões no reset de senha. A conta ADM existente possui estado verificado e uma credencial registrada; zero técnicos ativos. Não foram testadas senhas reais nem enviados convites.
- As funções novas continuam sem concessão permanente à API. O estado de verificação da conta não prova login bem-sucedido.

Decisões:
- Só empresas criadas pela v3 podem ser arquivadas/restauradas pelo novo fluxo; empresas preexistentes não são marcadas automaticamente.
- O arquivamento exige revisão prévia de vínculos ativos não administrativos e membros CIPA; a restauração não reativa vínculos técnicos desativados.
- O cliente de status foi preparado, mas os botões ainda não foram liberados na interface original. O cache SQLite da versão original deve ser conciliado sem apagar relatórios locais; a política atual rejeita empresas fora do escopo.
- O inventário original comprova a existência de ADM, técnico e opção todas as empresas na base auditada, não comprova permissões granulares em versões posteriores. Não se inventaram novas permissões. Novos ADM e acesso técnico global continuam fechados até definição segura.
- Ainda falta host de cadastro isolado com autenticação real, provisionamento de conta por convite/verificação e teste final instalado em Android, Windows e Chrome. Nenhum deploy ou alteração da branch compartilhada, Apps Script, IA ou Painel do Cliente.

## Quarta rodada — escopo de ADM e conciliação local (09/12/2026)

- 158a96e / 88c3aa9: migração 096 e testes de escopo. O ADM deve possuir vínculo administrativo explícito nas empresas selecionadas e no conjunto de vínculos do técnico a ser editado. Revogar um técnico permanece possível quando uma empresa previamente vinculada está arquivada; ativar com empresa arquivada continua proibido.
- d274e92 / 1ec3f91 / 0d11605: conciliação de nome, CNPJ, cidade e UF no SQLite, baseada no último valor central confirmado, com transação e identificação de conta/época. Divergências locais são preservadas e campos opcionais ausentes na Central não são limpos automaticamente. Nenhuma exclusão de empresa, inspeção, rascunho ou fila. Teste Dart com SQLite isolado incluído no CI.
- 6f79ebf: seleção em lote das empresas atuais no formulário original e desativação confirmada de técnico que tenha empresa vinculada indisponível. Não é uma permissão automática para empresas futuras.

Evidências:
- Migração 096 aplicada na branch Neon exclusiva br-nameless-hat-beir83ow; os seis testes SQL de cadastro, e-mail, privilégios, ciclo, sessão e escopo passaram novamente. Fixtures revertidos.
- CI 48435724096: roteador e montagem/verificação dos métodos originais aprovados. A análise Flutter e regressão SQLite devem ser verificadas pelo resultado final desse run.
- A conciliação mantém a proteção existente: se o banco local contém empresa fora do escopo autenticado, o login não libera aquele banco. Não substituir essa proteção por simples ocultação de linha, pois relatórios e consultas locais podem depender do vínculo. A ação de arquivamento de empresa na UI continua fechada até validação de isolamento de todos os leitores originais.
- Não foram habilitados acesso global dinâmico de técnico, criação de novo ADM, convites reais nem publicação. O formulário oferece seleção explícita de empresas atuais, não equivalência ao allCompanies original. Nenhuma conta real ou configuração do host foi modificada.

## Quinta rodada — solicitação de convite e hospedagem cadastral isolada (09/12/2026)

- d6200cc / 6491c38: migração 097 e teste de solicitações pendentes com validade de sete dias, idempotência, cancelamento e conclusão restrita ao ADM solicitante com vínculos autorizados. Conclusão requer conta existente, verificada, não banida e credencial no Neon Auth; a identidade SST nasce inativa. Não cria conta no provedor, não envia OTP/e-mail e não armazena senha.
- c843725 / f41c4ea: rotas administrativas de solicitação, listagem paginada e conclusão/cancelamento, protegidas pela flag de escrita e pelo perfil ADM.
- f8416f5 / 62949a9 / 7bd75b6: cliente e interface Flutter originais para solicitações, com indicação explícita de que não houve entrega de e-mail e confirmação das ações.
- 968a21c / bb25e3f / 7f33420: adaptador de hospedagem QA específico da branch e do compute de cadastro, exigindo TLS verificado, login Postgres restrito, origem HTTPS e flag explícita. Somente rotas de cadastro/login do original; sincronização, IA, CIPA, Painel e preparação por UUID bruto ficam fora do adaptador. Não foi montado nem publicado em host.

Evidências:
- Neon branch br-nameless-hat-beir83ow: migração 097 instalada, teste SQL de convites aprovado, zero registros de convites e inscrições após rollback.
- CI 48435724096 anterior concluído com os três jobs aprovados. CI 48437964762 também aprovado em todos os jobs, incluindo regressão Flutter de convites.
- Neon Auth na branch QA: cadastro público fechado, e-mail/senha com verificação OTP, provedor de e-mail compartilhado. Data API desabilitado. Roles auditar_sst_api e auditar_sst_native_login sem superusuário, bypass RLS ou privilégios de criação de roles/bancos; acesso direto à tabela de convites negado. Nenhum GRANT permanente novo concedido.
- O adaptador de hospedagem não é um novo aplicativo; apenas um candidato a montagem temporária para validar o cadastro do original. Teste específico em CI incluído.

Limitações: o provisionamento da conta do provedor e a entrega real de OTP/convite continuam pendentes. Não foi informado destinatário real de homologação nem foi validada credencial de login real; não se inventaram contas externas ou senhas. A confirmação de convite prepara um cadastro inativo e não comprova entrega de e-mail. Não houve deploy, merge, alteração de produção, Apps Script, IAs ou Painel do Cliente. Para a homologação operacional falta host isolado configurado, grants mínimos revisados, conta real de teste e instalação dos clientes nas três plataformas.

## Sexta rodada — publicação exclusiva e teste HTTPS (09/12/2026)

- a38ce85: entrada Neon Functions restrita ao host cadastroqa, com flags de escrita e login independentes, ambas desativadas. Caso o login seja liberado posteriormente, o limitador usa um bucket comum de QA de 30 tentativas/10 minutos, mais limite por conta, sem confiar em IP encaminhado pelo cliente.
- a7a6eaa / 1f73a16: smoke test HTTPS e teste SQL completo com concessões temporárias da API, incluindo empresa, convite, conta técnica, ativação, revogação e restauração. Teste SQL aprovado na branch exclusiva, sem fixtures ou GRANTs novos remanescentes.
- Primeira implantação cadastroqa ID 1 falhou em execução: HTTP 502; erro Neon confirmado, pacote pg não encontrado. Nenhuma rota foi liberada.
- 7bf461a: empacotamento autocontido com esbuild Node 24. CI 48439047568 aprovado; ZIP SHA-256 b6c3c938b726cb22893bf9756d4679b94d8db1bf9f28625fd70a42ade1af7c62 conferido antes da implantação 2.
- Implantação 2 concluída. Reteste HTTPS run 48438894265, job 148786080052: /api/health HTTP 200; /api/v1/device/session, /api/v1/device/admin/technician-invites e /api/v1/device/admin/users HTTP 503 por bloqueio explícito. A função está publicada mas não operacional para cadastros.
- 1de3d3a / 380cfde / 2f86ba1: preflight somente leitura verifica conexão pelo login Postgres restrito, papel efetivo, ausência de privilégios diretos e concessões de dez funções específicas. Exige conexão e concessões válidas antes da abertura. CI 48439488017 aprovado; bundle CI 48439450075 aprovado, SHA-256 02dfa61e224a07047f8467e389524d116e8e667e5a36e1aaed96ac43a2f1c331.
- Implantação 3 concluída com o bundle de preflight, DB_CHECK, escrita e login desativados. Reteste HTTPS solicitado. A credencial restrita existe para o compute exclusivo, mas a transferência para a variável protegida SST_DATABASE_URL foi bloqueada pelo controle de segurança da ferramenta. Nenhuma credencial foi publicada no código, logs ou chat. A conexão pelo host não foi confirmada, não houve GRANT permanente, nem login real.

Host exclusivo: https://br-nameless-hat-beir83ow-cadastroqa.compute.c-9.us-east-2.aws.neon.tech/api/health
Branch Neon: br-nameless-hat-beir83ow. As funções herdadas auditarsst e panelmail não foram alteradas.

Pendência objetiva: configurar SST_DATABASE_URL diretamente na configuração protegida da função cadastroqa, com usuário auditar_sst_native_login e compute da branch exclusiva. Ativar apenas SST_REGISTRATION_DB_CHECK_QA para conferir dbConnected, mantendo escrita e login desativados. Somente após revisar resultado, configurar autenticação do provedor, conceder as dez funções revisadas exclusivamente no banco QA e validar acessos reais. Não usar DATABASE_URL do proprietário, não colar senha em chat e não aplicar à produção. Nenhum merge, mudança de IA, Apps Script, sincronização ou Painel do Cliente.

## Sétima rodada — estabilidade do escopo local (09/12/2026)

- 6ab0e98 / b91dd08: tabela SQLite de associação imutável entre ID legado e UUID central, por banco de conta/época. Rejeita reutilização indevida do ID local, UUID duplicado e papel de empresa incompatível com o perfil. Teste de regressão verifica preservação dos dados em falha. Não remove registros ou filas.
- 0376439: revalidação da sessão original com reconciliação dos dados cadastrais e bloqueio de alteração de papel ou escopo. O mesmo identificador legado não é suficiente para reconhecer outra empresa.
- 5387155: inventário de leitores originais e operações sobre empresas. CI 48440541261, job 148790726533, identificou 27 pontos candidatos na base montada v3.29.66, incluindo joins de inspeções com empresas, seletores com onlyActive:false, telas de SST, treinamentos, DDS, sincronização e mídia. Trata-se de inventário por padrões, não de prova de autorização de todas as consultas. Não liberar arquivamento pela interface enquanto o isolamento de leitores não estiver validado.
- No mesmo run, smoke HTTPS e testes do roteador aprovados. Análise Flutter e regressão SQLite devem ser verificadas pelo resultado final do run.
- Host cadastroqa permanece na implantação 3, bloqueado por padrão. A configuração protegida SST_DATABASE_URL continua pendente conforme sexta rodada; não se tentou contornar a restrição. Nenhuma alteração de banco, produção, IA, Apps Script, Painel do Cliente ou branch de integração nesta rodada.

## Oitava rodada — proteção da exclusão e consulta das empresas (10/12/2026)

- 84ce93d: inspeção do código original montado v3.29.66. Confirmado que `deleteCompanyIfUnused` apaga obras, setores, painéis e empresa após verificar somente quatro contagens. Confirmado que `getInspectionHistory` sem filtro consulta todos os registros e `getInspectionHeader` busca por inspeção sem conferir vínculo de empresa. Por isso, alterar apenas o seletor ou a coluna active não garante isolamento dos registros.
- e5089a3 / 4a907b3: interceptação exclusiva do modo Neon original no início de `deleteCompanyIfUnused`, retornando false antes de abrir o banco ou apagar quaisquer registros. Com o modo desativado, implementação histórica permanece intacta. Teste de contrato e teste do método real na montagem.
- 9e098eb: consulta paginada na interface original de Usuários e acessos, apenas para ADM e flag de escrita QA, listando empresas ativas/arquivadas segundo escopo central, sem ações de arquivar/restaurar. Não altera a base local.
- CI anterior 48440541261 concluiu todos os quatro jobs com sucesso. CI atual 48519802222 deve ser conferido pelo resultado final.
- O arquivamento central continua implementado e aprovado no banco, porém a interface não libera a alteração de status. Bloqueio de abertura do banco com vínculo revogado preservado. Não se deve retirar esse bloqueio sem isolar todos os leitores e escritores, inclusive relatórios por ID e consultas agregadas.
- A função cadastroqa continua publicada e fechada; configuração protegida do banco segue pendente. Nenhum deploy, GRANT permanente, mudança de produção, IA, Apps Script, sincronização, Painel do Cliente ou branch de integração nesta rodada.
