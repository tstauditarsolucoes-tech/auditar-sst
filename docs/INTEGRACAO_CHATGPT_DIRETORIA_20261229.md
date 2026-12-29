# Integração da entrega "diretoria" do ChatGPT (29/12/2026)

## Entrega

- Branch `qa/chatgpt-diretoria`:
  - `f733aacc`: acesso da diretoria, plano de produção e revisão da Minha CIPA;
  - `be98dd0d`: merge de `40c7b86e`.
- A árvore de `be98dd0d` é idêntica a um merge limpo feito pelo Claude (árvore `6e900291`).
- Integrada em `371b485f` na `qa/sst-fly-painel-completo-20261225`.
- Conteúdo:
  - perfil de diretoria somente leitura:
    - a ADM convida por e-mail e escolhe as unidades;
    - primeiro acesso pela mesma página do cliente;
    - sessão própria;
    - consulta por unidade, com PDFs e fotos compartilhados pelo app;
  - `docs/PLANO_PRODUCAO_SST.md`, que é plano e não autorização;
  - `docs/REVISAO_CHATGPT_MINHA_CIPA.md`, com uma correção sugerida (patch isolado).

## Verificações (Claude)

- Esquema real da homologação, só metadados: todas as tabelas, colunas e funções usadas
  pela função nova existem.
- Testes do servidor, lista do Dockerfile (34 arquivos):
  - 256/256 no merge;
  - 258/258 depois dos ajustes abaixo.
- SQL em Postgres 16 local e descartável:
  - O stub do ChatGPT não rodava: o stub base chama a coluna de nome da unidade de `n`, e no
    banco real ela se chama `name`. O stub foi corrigido com um `RENAME`. Isso muda só os dados
    de teste; a função não mudou.
  - `checks.sql` do ChatGPT passou, incluindo a reversão.
  - Checagens extras (`tools/director_access_v1/claude-checks.sql`), todas aprovadas:
    - só a ADM global administra os acessos (anônimo, cliente, técnico e ADM limitado são
      recusados);
    - unidade de empresa fora do escopo da ADM é recusada;
    - e-mail que já tem conta é recusado;
    - convite pendente de cliente ou da CIPA bloqueia a consulta e o aceite da diretoria;
    - o e-mail digitado no login precisa ser o convidado;
    - no máximo 5 sessões;
    - teto de 12 h e expiração por inatividade;
    - papel ganho depois do convite ou conta bloqueada cortam o acesso;
    - troca de CNPJ ou grupo inativo cortam o acesso;
    - unidade sem empresa ou fora da concessão não entrega arquivos;
    - o consolidado do grupo não amplia o escopo;
    - permissões privadas.
  - Mutação: 14 versões da função, cada uma sem uma proteção. Todas reprovadas pelos testes.
  - Sonda de prontidão em Postgres real:

    | Estado | `director_access_ok` |
    |---|---|
    | ausente | `t` |
    | instalado | `t` |
    | tabela de sessões exposta | `f` |
    | função pública | `f` |
    | revertido | `t` |
    | só uma tabela | `f` |

- Revisão da Minha CIPA feita pelo ChatGPT:
  - CIPA-03 (consulta antes do limite): corrigido. O patch do ChatGPT foi aplicado em
    `616a9d0b`, depois de testes que falharam primeiro. O limite agora vem antes de qualquer
    consulta de convite.
  - CIPA-01 (convites de tipos diferentes para o mesmo e-mail): mitigado no servidor. O
    primeiro acesso recusa em vez de escolher. Falta a checagem simétrica no banco ao salvar
    convites de cliente e da CIPA.
  - CIPA-02, CIPA-04 e CIPA-05: em aberto.
  - CIPA-06: na produção, a migração precisa rodar em transação.
  - CIPA-07 e CIPA-08: testes pendentes.

## Publicação na homologação

- Sem nova compilação Web: a entrega muda só o servidor e o patch do painel original. O pacote
  Web do técnico continua o compilado de `9dbdde4f`, com manifesto e hashes iguais. Isso
  economiza minutos do GitHub Actions.
- A flag `SST_DIRECTOR_INVITE_QA=true` está só nos arquivos `fly.toml` e
  `fly_sst_prod/fly.homologacao.toml` da homologação. As travas do código recusam a produção.
- Deploy Fly 2566068 a partir de `616a9d0b`, com o servidor antes da migração. Sonda `ready` e
  saúde 200 antes do SQL.
- `20261229-original-director-access.sql` aplicada no ramo QA `br-snowy-lab-besdjf1f`, numa
  transação de 10 comandos:
  - `original_director_v1` com md5 `37b0913491468722e1e713b50cc9db69`, igual ao testado;
  - SECURITY DEFINER, executável só pela API, nada público;
  - as duas tabelas privadas, com RLS e vazias.
- Conferência na homologação, sem usar conta de ninguém:

  | Item | Resultado |
  |---|---|
  | Sonda | `ready` |
  | Saúde | 200 |
  | Sessão inválida ou ausente (`agBootstrap`, `agDirectorList`) | 401 |
  | Primeiro acesso de e-mail não convidado | 403 `first_access_unavailable` |
  | Função anônima (`list`, `catalog`) e técnico fictício (`list`) | 42501 |
  | `resolve` com sessão inexistente | `{ok:false}` |
  | `pending` sem convite | indisponível |
  | Leitura direta da tabela | 42501 |

- O script do painel (`/cliente-original.js`) tem a tela "Acessos da diretoria" e o aviso
  "Unidades autorizadas".

## Segunda entrega do ChatGPT (`2b5c2257`), integrada em `7b7a0379`

- O que mudou:
  - cada leitura da diretoria confere no banco a sessão exata, também depois de baixar um
    arquivo;
  - a diretoria passa a ver os registros manuais de grupo: visitas publicadas com PDF, ações e
    só as evidências aprovadas;
  - o arquivo é conferido por tamanho, hash e assinatura do formato antes da entrega.
- A migração mudou só na função; as tabelas são as mesmas. Na homologação foi reaplicada só a
  função e as permissões.
- O conflito no stub era a mesma correção `n` → `name` dos dois lados.
- Testes:
  - servidor 259/259;
  - `checks.sql` do ChatGPT passa;
  - `claude-checks.sql` foi adaptado para a sessão obrigatória e ganhou novos casos:
    - leitura com sessão de mais de 12 h, vencida ou de outro diretor é recusada;
    - rascunho de visita com PDF já anexado não aparece e não é lido (o stub do ChatGPT não
      cobria esse caso).
- Mutação: 22 versões da função, cada uma sem uma proteção. Todas reprovadas pelos testes.
- Deploy Fly 2566111 a partir de `4a5b3926`. Sonda `ready` e saúde 200 antes do SQL.
- Função com md5 `7bd8e8fa9c5336bfc24c49381a9bf4db`, igual ao testado. SECURITY DEFINER, só a
  API executa, tabelas privadas, nenhum acesso cadastrado.
- Conferência na homologação, sem usar conta de ninguém:

  | Item | Resultado |
  |---|---|
  | Sonda | `ready` |
  | Saúde | 200 |
  | Sessão inválida ou ausente (`agBootstrap`, `agGetFile`, `agDirectorList`) | 401 |
  | Primeiro acesso de e-mail não convidado | 403 |
  | Função anônima (`list`, `catalog`, `manual_file`) e técnico fictício | 42501 |
  | Leitura direta da tabela | 42501 |

- O script do painel tem o aviso novo sobre registros manuais e evidências aprovadas.

## Falta (usuário, no navegador)

1. Entrar como ADM em `/cliente`, abrir Grupos e depois "Acessos da diretoria". Convidar um
   e-mail fictício seu e marcar só uma unidade.
2. Fazer o primeiro acesso desse e-mail em `/primeiro-acesso`: código e senha.
3. Entrar em `/cliente` com esse e-mail. Deve abrir no modo grupo, só com a unidade
   autorizada. Conferir vistorias publicadas, não conformidades, PDFs e fotos, e os registros
   manuais do grupo: só visitas publicadas e só evidências aprovadas.
4. Como ADM, revogar o acesso. A diretoria deve cair na próxima ação.

Não declarar a diretoria homologada sem esses passos.
