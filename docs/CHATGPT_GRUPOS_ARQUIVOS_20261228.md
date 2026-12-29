# Auditar SST — segunda entrega do ChatGPT: arquivos manuais dos grupos

**Branch:** qa/chatgpt-painel. Base imediata: 03c5a989886970f2a6c1f699ec11bf8b42ffece8.
O Claude desenvolve Minha CIPA e apps nativos em sua branch e é o único responsável por integrar, compilar, publicar e executar migrações. Esta entrega altera somente código e testes no GitHub, sem Actions, infraestrutura nova, alterações de produção ou de dados QA.

## Implementação

- Grupos: o formulário original registra a visita manual e a pendência por estabelecimento. A visita começa em rascunho mesmo com opção de publicação automática. Lista de rascunhos permite anexar ou retentar o mesmo PDF; só a publicação confirmada disponibiliza o arquivo.
- Pendências: a ADM pode anexar JPEG após confirmação de privacidade e conversão no navegador; a foto precisa ficar verificada no R2 antes de entrar em conferência. Aprovação/rejeição exige a revisão exata da evidência; uma foto rejeitada admite nova tentativa com outra foto. As versões e pareceres anteriores são preservados no banco. A mesma solicitação não cria registros duplicados por causa do UUID estável por formulário. Não há edição geral de registros manuais nesta entrega.
- Metadados: `original_group_manual_records_v1` e `original_group_manual_media_v1`; os bytes nunca entram no Neon. O catálogo original `agBootstrap` recebe dados manuais somente se o bucket privado e a função existirem. Antes da migração e após rollback, o painel informa indisponibilidade da parte manual sem quebrar os grupos cadastrados.
- R2: chave fixa `groups/<grupo>/units/<unidade>/manual/<registro>/<report|evidence>/<sha256>.<pdf|jpg>`. O binding existente só admite a chave no app Fly de QA; produção recusa explicitamente. PUT imutável (`If-None-Match: *`), sem URL pública. Reserva de metadados/cota antes do PUT, GET com comparação de tamanho, MIME, chave, hash e formato após PUT; só então confirma o recibo no Neon. Publicação, revisão e download conferem o objeto novamente. A leitura revalida a autorização e revisão depois do GET, antes de retornar bytes.
- Escopo: ADM **global** ativa, tanto na API como na função SQL; grupo e unidade ativos, CNPJ e vínculo com empresa devem coincidir com a identidade registrada inicialmente; uma unidade vinculada a uma empresa arquivada não dá atalho ao arquivo. Requisição precisa identificar unidade e registro. Nenhum acesso a clientes de outro grupo ou diretorias foi liberado. Só o ADM global pode operar o módulo manual por enquanto. O login de integrante Minha CIPA não muda.
- Limites conservadores próprios do piloto: PDF até **2 MiB**, JPEG após conversão até **500.000 bytes**, 10 MiB por grupo e 32 MiB somados em arquivos manuais, 500 registros/arquivos globalmente e 200 registros por grupo. Reservas interrompidas também ocupam cota para evitar lixo sem limite. Esses limites não substituem a cota geral já existente das outras famílias no bucket; verificar consumo total antes de habilitar. Sem criação de bucket, objeto real, segredo ou recurso pago. Não sobrescreve PDF publicado. Se reserva falhar ou interromper, retentar os mesmos bytes/nome; limpeza/retirada de rascunho e substituição de PDF manual requerem fluxo de retenção separado, sem apagar objetos de forma automática.

## Código e migração

- `fly_sst_prod/original-group-manual.mjs`: operação de catálogo, validação, reserva, upload, sincronização, download, aprovação/rejeição e publicação.
- `fly_sst_prod/original-group-manual-ui.mjs`: patches exatos da interface original, recuperação de rascunho, confirmação de privacidade, preview/download com autorização.
- Integração estreita em `original-panel-actions.mjs`, `original-panel-runtime.mjs`, `identity-runtime.mjs`, `r2-production.mjs` e respectivos testes.
- `central_neon/migrations/20261228-original-group-manual.sql`: tabelas privadas, função `original_group_manual_v1(text,jsonb)` com EXECUTE para a API e ACL explícita. O rollback remove a função para desativar a operação e retém tabelas, histórico, reservas e objetos. Reaplicação restaura o contrato sem perda.
- `tools/group_manual_v1/`: stub, testes de comportamento SQL e rollback, para o PostgreSQL 16 descartável. Não foram executados aqui porque não há PostgreSQL local; não aplicar em QA antes de passar esses testes. Os testes SQL simulam os recibos já verificados pela API, não pretendem comprovar armazenamento R2 real.

## Verificação local (81/81 aprovados)

```sh
node --test fly_sst_prod/original-panel-actions.test.mjs \
  fly_sst_prod/original-panel-runtime.test.mjs \
  central_neon/legacy-read-router-v1.test.mjs \
  central_neon/original-ui-candidate-v1.test.mjs \
  fly_sst_prod/r2-production.test.mjs \
  fly_sst_prod/technical-documents-runtime.test.mjs \
  fly_sst_prod/identity-runtime.test.mjs
```

Os testes do painel verificaram a página original servida e os patches (incluindo parsing JS), contrato do arquivo e fluxo simulado com banco/bucket sintéticos: impedir publicação sem recibo, cruzamento de unidades, recusa de cliente/técnico/ADM limitado, cota excedida, caminho de objeto alterado, bytes corrompidos, falha de PUT, hash e formato, retry idempotente, revogação durante leitura, aprovação com revisão antiga. Os testes da camada R2 exercitam assinatura da operação por fetcher simulado e garantem que o binding de produção não aceita o novo prefixo. Identidade, biblioteca de PDFs existente e documentos técnicos mantiveram seus testes aprovados. Nenhuma chamada real de R2 ou alteração no Neon foi feita.

## Para o Claude

1. Cherry-pick dos commits da branch qa/chatgpt-painel após comparar o HEAD. A primeira entrega inclui o cancelamento de convite, exclusão lógica de registros e grupos/unidades, com roteiro em `docs/CHATGPT_PAINEL_20261228.md`. A segunda complementa o armazenamento manual. Não misturar com publicação em produção.
2. Rodar as baterias de banco em PostgreSQL 16 local e descartável:
   - Em banco limpo, `psql -v ON_ERROR_STOP=1 -f tools/group_manual_v1/stub.sql -f central_neon/migrations/20261228-original-group-manual.sql -f tools/group_manual_v1/checks.sql -f central_neon/migrations/20261228-original-group-manual-rollback.sql -f tools/group_manual_v1/rollback-checks.sql -f central_neon/migrations/20261228-original-group-manual.sql`.
   - Conferir após reaplicação que o catálogo volta a consultar os registros preservados, que nenhuma coluna contém bytes, e repetir testes de concorrência com duas sessões. A função é escrita contra o contrato existente de `business_units`, `business_groups`, `original_visible_catalog_v1`, `require_global_admin` e `panel_session_v1`. Conferir as ACLs e o schema reais antes da migração.
   - Rodar também a bateria de exclusão de registros e rollback da primeira entrega.
3. Compilar a release QA somente após todos os testes. Publicar servidor antes da migração (estado anterior permanece fechado; catálogo manual indisponível). Depois da migração na branch QA, testar o fluxo funcional com as empresas fictícias, incluindo arquivo PDF pequeno e foto sintética, R2 readback, rascunho/retentativa, publicação, download, aprovação e rejeição/reenvio de evidência, sessão expirada e isolamento. Conferir saúde e consumo do bucket. Se houver falha, voltar o servidor e desativar a função, preservando dados.
4. Verificar na Web original, como ADM, se ao alternar grupos/unidades os registros permanecem corretos, se a lista de rascunhos funciona após recarregar e se o botão de arquivo está realmente conectado. Testar tentativa de acessar de outra unidade/por cliente. Separar a homologação manual de acesso real do usuário da aprovação unitária.

## Pendências expressas

- Acesso de usuários de grupo/diretoria: ainda exige desenho e teste de convite e permissão por grupo/unidade. Não liberar seus arquivos com base em UUID, nem ampliar a permissão de cliente individual; a publicação manual nesta fase é visível exclusivamente ao ADM global.
- Biblioteca de PDFs do aplicativo no grupo administrativo: arquivo externo publicado já tem consulta autorizada; o bridge de PDFs/fotos do cliente permanece restrito para não contornar permissões. Integrar posteriormente com a permissão independente de equipe e recibo R2; não atribuir acesso ao ADM apenas por conhecer a unidade.
- Logotipo por unidade, sincronização/importação de grupos, configuração específica do grupo e eventual gestão de rascunhos/retenção completa permanecem fora deste incremento. Minha CIPA é de responsabilidade do Claude.
- A migração, a homologação real, a instalação Android/Windows e a publicação seguem pendentes. Não declarar operacional nem levar à produção até todos os bloqueios serem resolvidos e todas as plataformas validadas.
