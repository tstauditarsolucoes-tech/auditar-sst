# Continuação da homologação SST — 23/12/2026

## Gestão dos arquivos partilhados
- Novo patch Web, aplicado **depois** do patch de alvo, sem tocar nos binários Android/Windows.
- Lista oficial por empresa e registro original, consultada no servidor sem depender do recibo local do navegador; nenhuma URL pública ou arquivo privado é retornado. Apenas metadados dos PDFs e fotografias já compartilhados.
- Retirada individual com confirmação, atualização da lista pela Central e aviso sobre cópias baixadas. Não exige sincronização pendente nem remove originais.
- Migração **nova** 20261223-publication-media-management.sql, preservando a migração original já aplicada; rollback separado. Verifica também o checksum da linha no banco antes de confirmar compartilhamento. Nenhum deploy/merge em produção.
- 46/46 testes Node locais (incluindo gates, API, alvo QA e pacote). Dry-run no Neon QA: 10/10 verificações do schema real e fixtures temporárias, rollback e fingerprint conferidos. R2 não foi chamado nesse dry-run de listagem.
- Uma única execução de Actions autorizada pelo responsável, com novos testes Dart, navegador usando central sintética local no alvo de homologação, e PostgreSQL descartável. A release QA só avança com o workflow verde.

## Empresas fictícias e perfis (gravados somente no Neon QA)
- QA FICTÍCIA A e QA FICTÍCIA B, legacy_id qa-sst-20261223-a/b.
- 5 usuários Neon Auth criados, 5 identidades, 5 perfis legados e 6 memberships: ADM central de QA com acesso às duas novas empresas, técnico e cliente de cada empresa. Permissões e isolamento testados com os sujeitos sintéticos no SQL, não com login real.
- Neon Auth criou os usuários sem senha e sem e-mail verificado. As contas não estão aptas ao login. Inscrição pública permanece desligada; não houve alteração da política de autenticação, nem envio de e-mail para terceiros. Ativação de credenciais por mecanismo de autenticação autorizado é pendente.
- Somente homologação: senha do papel auditar_sst_native_login foi girada a pedido do responsável. O Fly MCP recusou configurar valores de segredos e exige o painel Fly. Token R2 QA criado com escopo de objeto somente no bucket QA, depois revogado por não ter sido instalado. Nenhum valor de segredo registrado, nem configuração aplicada no app de produção.
- Para completar, rotacionar novamente o papel QA no painel Neon e copiar a conexão diretamente ao Fly QA, criar token R2 restrito ao bucket de homologação e instalar os 4 segredos diretamente no painel. Não colar credenciais no chat.

## Pendências não resolvidas
- Credenciais do Fly QA, ligação ao release e homologação real com sessões. Não publicar em produção.
- Substituição atômica de um PDF anterior; desenho deverá preservar o original e manter o compartilhamento anterior se o novo falhar.
- R2 como armazenamento principal, cotas, compartilhamento de fotos originadas em Android/Windows, publicação automática e atualizável com preservação de ações concluídas, itens restantes do roteiro.
