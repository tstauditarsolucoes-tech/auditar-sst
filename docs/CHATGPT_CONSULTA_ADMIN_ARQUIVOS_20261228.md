# Consulta ADM de PDFs e fotos publicados — 28/12/2026

**Branch:** `qa/chatgpt-painel`. Complementa CHATGPT_PAINEL_20261228.md e CHATGPT_GRUPOS_ARQUIVOS_20261228.md. Escopo: homologação, sem reconstrução do painel. O responsável pela integração, compilação, publicação e migrações continua sendo Claude.

## Comportamento

- No painel individual e na unidade vinculada de um grupo, o ADM global consulta PDFs do aplicativo e PDFs externos publicados; o botão de baixar relatório prioriza PDF do aplicativo quando publicado. A biblioteca permite selecionar a versão exata. A galeria original consulta fotos publicadas do aplicativo. Não há alteração dos endpoints do cliente, nem concessão à diretoria, ao técnico ou ao ADM restrito.
- Nova consulta SQL somente leitura: `original_admin_published_media_v1(c,i,mode,k,u)`. Exige `require_global_admin()`, sessão ativa com papel ADM global e empresa visível. A unidade é resolvida pelo catálogo autorizado no servidor; o cliente não informa a chave de armazenamento. Não pressupõe vínculo direto de ADM global à empresa, assim como outras consultas administrativas; não amplia o acesso dos outros papéis.
- Só retorna metadados da associação explícita entre empresa, vistoria publicada, registro legado, mídia compartilhada e recibo R2 verificado com tamanho e SHA-256 correspondentes. Assinaturas, rascunhos, mídias sem compartilhamento, arquivos sem recibo válido e registros arquivados/inativos não entram. Arquivo com bytea antiga também exige recibo válido e checksum da linha. Sem fallback de bytea para arquivos do aplicativo.
- O servidor faz GET pelo binding privado existente, exige chave, tamanho, MIME, assinatura do formato e hash idênticos e revalida o vínculo/compartilhamento depois do GET, em outra transação; não entrega chaves nem hash à interface. Limites: 3 MiB por arquivo do aplicativo, 1.000 PDFs e 120 fotos por consulta. A biblioteca também conserva a consulta parcial existente de PDFs externos (até 2 MiB por download). Deve-se manter indicação de consulta parcial; anexos sem recibo não aparecem. Sem migração ou binding, PDFs externos continuam acessíveis e a consulta nova fica fechada, com mensagem explícita.
- Preserva o fluxo do usuário cliente e da mídia manual de grupo. Não substitui a sincronização nem cria objetos no R2.

## Migração e retorno (somente por Claude em QA)

1. Conferir a compatibilidade com o último esquema de homologação e com os commits de Claude; manter as duas branches de trabalho até integração revisada. A migração depende do esquema R2 primário, da visibilidade original e das funções de autoridade. Conferir o SQL em PostgreSQL 16 descartável.
2. Testes SQL locais preparados, mas **não executados nesta sessão** (não há PostgreSQL/psql disponíveis). Rodar em banco vazio descartável, nunca no Neon:
   ```sh
   psql -X -v ON_ERROR_STOP=1 -d banco_descartavel -f tools/admin_published_media_v1/stub.sql
   psql -X -v ON_ERROR_STOP=1 -d banco_descartavel -f tools/admin_published_media_v1/checks.sql
   ```
   Inclui listas válidas, acesso sem membership do ADM global, rascunho, falta de share/recibo, SHA divergente, empresa diferente, assinatura, perfil não autorizado, arquivamento, retirada de share, ACL e rollback. Repetir também em cópia local do esquema real, com dados sintéticos.
3. Integrar a branch, testar, compilar e publicar somente o servidor QA (Claude). Com a publicação sem migração o recurso permanece desabilitado. Aplicar `central_neon/migrations/20261228-original-admin-published-media.sql` somente na branch QA. Não aplicar em produção.
4. Rollback: `central_neon/migrations/20261228-original-admin-published-media-rollback.sql` remove apenas a função nova; não apaga nem modifica arquivos, recibos, dados ou permissões de funções antigas.

## Testes de código executados

```sh
node --test fly_sst_prod/original-panel-actions.test.mjs fly_sst_prod/original-panel-runtime.test.mjs central_neon/legacy-read-router-v1.test.mjs central_neon/original-ui-candidate-v1.test.mjs fly_sst_prod/r2-production.test.mjs fly_sst_prod/technical-documents-runtime.test.mjs fly_sst_prod/identity-runtime.test.mjs
```

87/87 aprovados. Os seis testes novos cobrem listas/arquivos individuais e em grupo, PDF externo, sessão e perfis, isolamento, falta de migração/binding, adulteração, chave/MIME falsos, conflito de IDs e retirada de compartilhamento/revinculação durante leitura. O teste de página verifica os métodos na UI original e compila o JavaScript. Simulações não equivalem à homologação com Neon/R2 reais.

## Roteiro de homologação humana

- Com empresas fictícias A/B, técnico publica uma vistoria com PDF/foto de teste em cada uma. Em ADM: conferir biblioteca e botão individual, galeria, abrir a unidade correta do grupo, baixar arquivos e comparar com originais. Foto do rascunho e assinatura não aparecem.
- Remover compartilhamento de um arquivo, atualizar lista e confirmar recusa do download mesmo com ID antigo. Arquivar empresa e desvincular/revincular unidade: o acesso antigo não pode ser usado. Validar tentativa por usuário cliente de endpoint ADM e por ID de outro grupo. Cliente autorizado segue vendo somente seus próprios compartilhamentos pelo fluxo anterior.
- Validar no navegador após deploy. Conferir que o servidor não retorna objectKey, URL pública ou bytes de mídia incorreta. Verificar os arquivos sem recibo; corrigir os registros por procedimento do Claude, sem fallback inseguro.

**Ainda pendente:** acesso limitado da diretoria por grupo/unidade, teste integral real do painel e apps Android/Windows, migrações e publicação QA por Claude, planejamento de produção e aprovação explícita antes de qualquer mudança de produção.
