# Integração da entrega do ChatGPT na homologação (28–29/12/2026)

## Entrega integrada

- Branch `qa/chatgpt-painel`, commit `1002d32c`. Integrada em `5d07006a` (Claude).
- O que entrou:
  - grupos e unidades no painel original;
  - exclusão lógica (arquivamento) de registros de gestão;
  - cancelamento de convite de cliente;
  - registros e arquivos manuais de grupo no R2 privado;
  - consulta pela ADM dos PDFs e fotos publicados pelo app.

## Verificações antes de publicar (Claude)

- Baterias SQL do ChatGPT em Postgres 16 local e descartável. Todas passaram:
  - arquivamento de registros (`panel_management_v1`): migração, checagens, reversão,
    checagens da reversão e reaplicação;
  - registros manuais de grupo (`group_manual_v1`): migração, checagens, reversão,
    checagens da reversão e reaplicação;
  - mídia publicada para ADM (`admin_published_media_v1`): checagens com migração e
    reversão.
- As colunas e funções usadas pelos SQL novos foram conferidas contra o esquema real
  da homologação.
- Sonda de prontidão (`fly_sst_prod/server.mjs`):
  - as tabelas e funções novas saem das contagens;
  - `group_manual_ok` aceita: ausente, revertido (tabelas privadas e sem função) ou
    presente só com permissões privadas;
  - `admin_published_media_ok` aceita: ausente ou presente só para a API;
  - em Postgres real: ausente → `t`; presente → `t`; revertido → `t`; tabela vazada →
    `f`; função pública → `f`.
- Testes do servidor (lista do Dockerfile): 252/252.

## Publicação na homologação

- Compilação Web 52435673837 (sucesso): release `8e539182`, a partir de `9dbdde4f`.
- Deploy Fly 2565916 (`auditar-sst-qa`): saúde 200, banco e R2 prontos. `/minha-cipa` e
  `/cliente` respondem 200.
- Migrações aplicadas no ramo QA `br-snowy-lab-besdjf1f`, cada uma numa transação e depois
  do servidor. O md5 de cada função é igual ao testado localmente:
  1. `20261228-original-panel-management-archive.sql`: `original_management_record_v1` =
     `13e86ee3ec3a3786928f6cb2d0d507a9`; colunas `archived_at` e `archived_by` criadas.
  2. `20261228-original-group-manual.sql`: `original_group_manual_v1` =
     `1deda11e4ec86a921b8f027ec1af8521`; as duas tabelas são privadas.
  3. `20261228-original-admin-published-media.sql`: `original_admin_published_media_v1` =
     `9606136bad3ea58fb3f4978ef3089afe`.
- As três funções são SECURITY DEFINER, só a API executa e nada é público.
- Sonda executada direto, sem cache, depois das migrações: `ready`. Saúde 200.

## Falta (usuário, no navegador)

- Seguir o roteiro de `docs/CHATGPT_PAINEL_20261228.md` e dos outros documentos do ChatGPT,
  como ADM, com as empresas fictícias:
  - grupos e unidades;
  - exclusão de registros;
  - cancelamento de convite;
  - arquivos de grupo;
  - biblioteca de PDFs e fotos.
