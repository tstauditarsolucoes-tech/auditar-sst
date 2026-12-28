# Escrita primária de mídia de vistorias no R2 — candidata (28/12/2026)

## Escopo e limites

- Não publicada, flag `SST_R2_PRIMARY_INTERNAL_QA` ausente/desativada por padrão.
- Restrita ao Fly `auditar-sst-qa`, branch Neon de verificação e bucket `auditar-sst-qa-media`; apenas a empresa **QA FICTÍCIA B — NÃO OPERACIONAL**.
- Novo envio de foto, assinatura e PDF de vistoria pelo protocolo original. Ronda, CIPA, relatórios externos e correções continuam no fluxo existente.
- A transação reserva a identidade imutável, hash, MIME, tamanho e recibo, sem bytes no Neon; o servidor faz PUT condicional e recupera os bytes do R2 para validar a integridade antes de confirmar. Enquanto pendente, o compartilhamento e a leitura pelos clientes não são autorizados.
- Reenvio da mesma identidade e conteúdo é idempotente. Outro conteúdo com a mesma identidade é recusado. Falha de R2 não dispara gravação silenciosa no Neon. O caminho antigo só é empregado para arquivos já existentes com metadados idênticos, ou empresas fora da candidata.
- Mantidos 3 MiB/arquivo, 30 MiB/empresa, 512 MiB global R2. A cota lógica inclui reservas e os bytes legados da vistoria/Ronda. Reservas abandonadas ocupam cota; não há remoção automática nesta fase.
- Oito funções existentes adaptadas, preservando a leitura de bytes legados e os controles de acesso. O painel corrigido para recuperação R2 (commit anterior b7b8d472) é pré-requisito para validar a candidata; o endpoint SQL legado de bytes não retorna conteúdo R2-only.

## Evidência

- 10 testes unitários da candidata; mais 1 teste de integração do protocolo HTTP original com o adaptador R2 simulado. Todos aprovados.
- 22 testes de regressão selecionados (backfill, painel, publicação e separação de ambientes), aprovados.
- Duas baterias SQL executadas no PostgreSQL real da branch de verificação, dentro de subtransação revertida intencionalmente: reserva, reenvio, conflito, autorização, bloqueio de publicação pendente, verificação **simulada**, compartilhamento, recuperação autorizada, retirada, restauração dos bytes e retorno sem alteração persistida; segunda bateria testou tipos foto/assinatura e cota lógica. Os modelos reproduzíveis são emitidos por `node central_neon/qa/render-r2-primary-sql-tests.mjs flow` e `... quota`. Não executar em produção.
- Nenhuma alteração persistida da candidata no banco QA; nenhum objeto novo criado no R2 por estes testes. Nenhum GitHub Actions adicional. O script de retorno está preparado e bloqueia o downgrade enquanto existir qualquer linha sem bytes. A restauração foi testada na subtransação; a execução integral do script de downgrade ainda precisa ser ensaiada em ambiente descartável.

## Próximos passos de homologação

1. Verificar readiness e aceitar as novas funções API-only em QA; promover o pacote candidato somente após os testes pertinentes.
2. Aplicar migração exclusiva à branch Neon QA coordenada com o servidor atualizado (contagem de funções e permissões), mantendo a flag desativada no primeiro deploy. Conferir a compatibilidade dos arquivos preexistentes e o download do painel.
3. Habilitar a flag somente em QA. Usar conta e empresa fictícias, enviar foto, assinatura e PDF reais de teste pelo protocolo original; recuperar e comparar hashes, compartilhar PDF/foto na Web, testar reenvio e permissões. Confirmar a ausência de bytes novos no Neon e o mesmo comportamento em Android/Windows.
4. Para retornar: desligar a flag, recuperar cada objeto validado, restaurar com a função ADM restrita; verificar que nenhuma linha possui apenas metadados. A restauração exige conteúdo exato, tamanho e hash. Se houver reserva pendente sem um arquivo recuperável, o retorno ficará bloqueado até que o reenvio legítimo seja concluído. Não excluir dados nem recibos. Só depois executar o script de rollback.
5. Antes de produção, ainda faltam outras famílias de mídia, estratégia de reservas abandonadas, quotas/custos, homologação integral e revisão com o responsável.

Produção, contas reais, APK e pacote Windows não alterados. O sistema não está declarado pronto.
