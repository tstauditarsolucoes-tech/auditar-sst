# Preparação para armazenamento principal no R2 — 28/12/2026

## Problema descoberto
O painel original completo, restabelecido em 25/12, tem chamadas legadas que leem o bytea do Neon: `clientPortalReportPdf`, `clientPortalPublishedPdfFile` e `clientPortalPhotoEvidenceFile`. Remover as cópias SQL antes de corrigir essas chamadas quebraria a interface original. A rota moderna, em contraste, já entrega o objeto do R2 e exige autorização e recibo verificado.

## Primeira correção (candidato, não publicado)
- O painel original usa a mesma etapa de mídia privada do cliente (`createClientPanelStage`) para PDFs gerados pelo app e fotografias de vistorias. O token interno só é criado após resolução da sessão opaca existente. Mantidos os controles de papel, empresa, painel arquivado, publicação, compartilhamento e verificação do objeto antes e depois da leitura. O resultado mantém os campos esperados pela interface original.
- Sem retorno automático ao bytea para esses PDFs e fotos: se o R2 estiver indisponível, o recibo for inválido, o compartilhamento tiver sido revogado ou a mídia apresentar corrupção, a ação falha fechada.
- O fluxo de PDFs externos permanece no caminho SQL original. A escolha do arquivo explícito usa o catálogo autorizado (limite original de 1000 arquivos); a listagem não foi redesenhada. O envio de evidências de correção pelo painel original e as outras famílias de mídia precisam de adaptação específica e testes de idempotência.
- Nenhum componente visual ou aplicativo nativo alterado.

## Testes
44/44 testes locais aprovados: ações do painel original, mídia do cliente, runtime do painel, identidade, publicação, alvos de deployment e primeiro acesso QA. 11/11 testes de ações reexecutados com `FLY_APP_NAME=auditar-sst-qa`, mock de objeto e transações; o código R2 real (validação de recibos, escopo, tamanho e SHA-256) foi exercitado com dados sintéticos locais. Inclui teste da sessão opaca, revogação, corrupção, arquivo indisponível, ACL e arquivamento. Não foram utilizados credenciais, banco ou bucket de produção.
Os resultados não são uma homologação nova no servidor Fly. Não foi feita publicação, migração SQL ou exclusão de mídia.

## Preflight somente leitura
`central_neon/qa/r2-primary-inventory-20261228.sql` inventaria as sete famílias com bytea, verifica SHA-256 da origem, tamanho e correspondência com o registro R2. Executado na branch Neon isolada `sst-clean-schema-verification-20261222` em 28/12. Nenhum identificador de usuários, empresas, registros ou chaves de objeto é retornado.

| Família | Arquivos | Bytes no banco | Recibos verificados compatíveis |
|---|---:|---:|---:|
| Mídia interna | 3 | 2123 | 3 |
| Ronda | 0 | 0 | 0 |
| PDF externo | 1 | 1375 | 0 |
| Foto externa | 1 | 632 | 1 |
| Foto de correção | 1 | 632 | 1 |
| Fotos CIPA (correção e perfil) | 0 | 0 | 0 |
| Total | 6 | 4762 | 5 |

Não há checksum de origem inválido nem recibo divergente nesta amostra. Há um PDF externo sem recibo; as duas famílias CIPA ainda não têm mapeamento R2 existente. Um recibo compatível não prova a existência atual do objeto; a etapa seguinte precisa efetivamente lê-lo, conferir o conteúdo e preparar a restauração.

## Ordem de trabalho para o armazenamento principal
1. Validar esta correção na Web original de homologação e reconhecer possíveis leituras legadas restantes, inclusive em Minha CIPA e evidências de correção.
2. Replicar o PDF externo que falta e validar leitura dos seis objetos. Implementar caminhos de mídia CIPA, correções e respectivos limites, sem criar outro bucket. Não divulgar chaves R2, URLs temporárias nem conteúdo privado.
3. Criar migração testada e transacional de metadados/tamanho separados dos binários, com autorização, reservas e limite global/empresa; preservar contratos HTTP, listagem, links e recibos. A origem atual tem nove funções dependentes da mídia interna/Ronda, incluindo publicação e listagem; não basta marcar `data` como nullable. Não remover binários existentes sem evidência da cópia e retorno testado. Separar criação de metadado, upload imutável, verificação objetiva e confirmação; retomada com mesmo ID, sem duplicação.
4. Testar upload R2-primeiro, concorrência/quota, perda de conexão antes/depois da confirmação, conflitos de checksum, revogação durante leitura, falha de R2, restauração de bytes e migração idempotente no PostgreSQL descartável antes de qualquer mudança da branch remota.
5. Validar e preparar rollback da aplicação e do banco sem perder objetos/links. A redução do banco deve resultar de mídia persistida apenas como metadados; o uso histórico físico do Neon pode permanecer durante a retenção/compactação. Não afirmar redução real antes de medir.
6. Continuar homologação integral Web, Android, Windows, integração cliente, relatórios e investigação guiada. Produção permanece intocada.

O commit desta etapa é apenas código/testes e preflight na branch de desenvolvimento QA, sem acionamento de deploy.
