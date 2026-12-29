# Diretoria — entrega ChatGPT 29/12/2026

Branch `qa/chatgpt-diretoria`, criada da ponta `b2dcd2af5bfabe87d6768c6bcd172c9ee0f9159f` e atualizada por merge normal de `40c7b86e61042b631404e7f03ff20447477adbd4`, preservando o commit `f733aacc63e117275e181ae27ca1fae32a53783d`. Merge `be98dd0d8b34a533aa3c6e619baf864d9b36eab6`. Somente QA. O Claude integra, compila, publica e migra. Nenhuma dessas ações foi executada pelo ChatGPT.

## Funcionalidade

- Central ADM → Grupos empresariais → Acessos da diretoria. Cadastro de e-mail/nome e seleção explícita de unidades (até 100, em um ou mais grupos). O atalho de marcar grupo seleciona suas unidades atuais, **não** futuras. Listar acessos ativos/pendentes, atualizar escopo, cancelar convite e revogar acesso. Atualização/revogação encerra as sessões da diretoria. Novo convite expira em 14 dias; para o perfil ativo não é criada outra identidade.
- Convite registrado no mesmo padrão de primeiro acesso do cliente. O ADM fornece o link `/primeiro-acesso`; o provedor envia o código ao e-mail quando o convidado solicita e a pessoa cria sua própria senha. Não há envio proativo de mensagem de convite (o fluxo original é igual). Não envia senha pelo e-mail.
- Login no painel original, modo grupo, papel `grupo`. O perfil não recebe `legacy_user_access`, membership, vínculo CIPA, permissão de cliente ou técnico. Sessões opacas em tabela separada; inatividade 30 min, teto 12 h, até 5 sessões. Conta ativa, e-mail verificado, status do provedor e acesso vigente rechecados.
- Cada grupo/unidade resolve a concessão no banco. A concessão congela unidade, grupo, empresa vinculada e CNPJ; mudança de vínculo/grupo/CNPJ, inatividade ou arquivo impede a leitura. UUID informado no navegador não basta. O diretor consulta somente os grupos/unidades liberados, indicadores, vistorias publicadas e não conformidades, e biblioteca/galeria de PDFs/fotos explicitamente compartilhados pelo app, com recibo privado verificado e rechecagem após leitura. Limites: 200 vistorias e NC por unidade, 12 atividades recentes por unidade, 1000 PDFs e 120 fotos (3 MiB/arquivo). Sem assinatura, rascunho, mutação ou fallback por outra rota. Registros manuais também entram na consulta: vistorias publicadas e pendências das unidades autorizadas, com limite de 500 registros manuais na consulta; PDFs manuais publicados e fotos de correção aprovadas (recibo e revisão verificados). Sem rascunho, foto pendente/rejeitada, dados ou chave de armazenamento de fora do escopo. Toda consulta SQL exige o hash da sessão vigente além da identidade; rechecagem após leitura R2 impede devolver o arquivo quando essa sessão for revogada durante o download. PDFs externos compartilhados por outro fluxo, Minha CIPA e outros indicadores sem projeção específica seguem fora deste perfil; a interface indica consulta parcial. Cliente individual/ADM continuam nos caminhos existentes.

## Instalação futura pelo Claude (QA, depois de revisar e testar SQL)

- `20261229-original-director-access.sql` usa duas tabelas privadas com RLS e uma função SECURITY DEFINER `original_director_v1(text,jsonb)` executável só pela API. Depende do convite de cliente/CIPA, catálogo/grupos/visibilidade, R2 primário, publicação e tabelas de registros manuais (etapa já integrada em QA, ver `docs/INTEGRACAO_CHATGPT_20261228.md`).
- A checagem `director_access_ok` no server inclui privacidade das duas tabelas, ACL e SECURITY DEFINER, exclui ambas da contagem fixa de tabelas e a função das quatro alternativas de contagem. Sem migração, o servidor antigo continua saudável quando atualizado; estado parcial ou concessão direta à API/public bloqueia a saúde. Rollback retém histórico privado e remove função/sessões; a saúde aceita tabela histórica privada sem função.
- Publicar servidor QA com a flag ainda desligada, conferir saúde. Aplicar a migração em QA só após SQL em PostgreSQL 16 descartável e verificação do esquema real. Ativar exclusivamente no QA `SST_DIRECTOR_INVITE_QA=true` junto a `SST_CLIENT_INVITE_QA=true`, `SST_FIRST_ACCESS_STAGE=true`, `SST_ORIGINAL_FULL_PANEL_QA=true` e mídia privada existente. Não ligar em produção. Nenhum segredo novo.
- Retorno: desligar flag, executar `...-rollback.sql` (preserva histórico e identidade isolada), verificar saúde e negação do login de diretoria. Não apagar registros, mídia ou dados de outra função.
- Teste SQL local preparado, **não executado aqui por falta de PostgreSQL/psql**:
  ```sh
  psql -X -v ON_ERROR_STOP=1 -d banco_descartavel -f tools/director_access_v1/stub.sql
  psql -X -v ON_ERROR_STOP=1 -d banco_descartavel -f tools/director_access_v1/checks.sql
  ```
  Testes locais após o merge: 223/223 (todos os arquivos de teste JS disponíveis no checkout parcial), incluindo os 108 testes da bateria diretamente afetada. Não equivale aos 252 testes Dockerfile executados pelo Claude na entrega anterior. Comando:
  ```sh
  node --test fly_sst_prod/*test.mjs central_neon/*test.mjs
  ```
  Novos testes de sessão/operações não permitidas, PDF R2/prova de rechecagem, download manual com revogação durante leitura, primeiro acesso/flags e readiness. SQL agora usa o esquema manual integrado e cobre rascunho, outro grupo/unidade, foto aprovada/pendente, hash inexistente, acesso revogado, reversão e reaplicação; ainda depende de execução do Claude em PostgreSQL descartável. A UI original compilou no teste do servidor. Executar também fluxo real em navegador pós deploy com empresas fictícias A/B, A só numa unidade; tentar URL/UUID de B, usar token antigo após revogação e revínculo, testar código e senha, PDFs/fotos. Não declarar homologação de diretoria sem esses casos.

## Documentos complementares

`docs/PLANO_PRODUCAO_SST.md` (plano, não autorização), `docs/REVISAO_CHATGPT_MINHA_CIPA.md` (revisão estática) e `docs/patches/minha-cipa-first-access-review.patch` (sugestão isolada **não aplicada**).
