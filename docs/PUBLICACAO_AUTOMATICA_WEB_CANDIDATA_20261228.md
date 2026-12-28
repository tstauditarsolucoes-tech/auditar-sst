# Publicação automática Web — candidata de homologação, 28/12/2026

Continua a homologação de [substituição de PDF](PDF_SUBSTITUICAO_HOMOLOGACAO_REAL_20261228.md). **Não é autorização de produção.**

## Decisão de segurança e comportamento

O backend atual já valida a projeção da vistoria finalizada (status original, escopo, versão, respostas, não conformidades, recomendações, prioridades e prazos) e publica dentro de uma transação; o hash/ID de operação permite repetir o mesmo envio sem duplicar a publicação. Sua função de publicação continua única: é incorreto automatizar uma atualização de vistoria já publicada sem protocolo separado de preservação das ações do cliente.

Não publicar ao receber simplesmente uma linha `Finalizada` no servidor: respostas, não conformidades e ações podem chegar em lotes distintos. A candidata Web insere uma intenção explícita e durável **na mesma transação da finalização original e do outbox estruturado**. A tela informa quais dados serão publicados e permite desmarcar a escolha antes de finalizar. Somente transição nova para Finalizada, por usuário autorizado, marcada na tela de assinatura, cria intenção; nenhuma varredura do histórico, recebimentos remotos ou finalização nativa cria intenção.

No ciclo de sincronização existente, após os pushes e o último page pull (hasMore=false), a fila confirma que não há alterações/conflictos ou lote indefinido para a empresa. Apenas uma intenção por rodada, escopada à conta, empresa e época, pode executar a revisão autorizada e publicação idempotente. Perda de resposta repete corpo/ID congelados após intervalo; conflito definitivo não tenta sobrescrever dados e exige revisão consciente. Rascunho reaberto sem recibo não publica. Publicação manual confirmada antes da fila não duplica operações. A grade existente e a tela do relatório continuam disponíveis; estado local identifica intenção agendada, confirmação ou necessidade de revisão. Nenhum PDF, fotografia ou assinatura é compartilhado automaticamente.

O código fica fechado por padrão. A flag compilada `SST_NEON_ORIGINAL_WEB_AUTO_PUBLICATION_QA` só funciona na Web, no alvo de homologação com origem e época exatas; Android, Windows e produção não são ativados. Não há trigger SQL novo, cron, custos de infraestrutura ou alteração na migração anterior.

## Verificações

- 7/7 testes locais de montagem exata, recusa atômica de fonte divergente, escopo/gate do alvo, transação da finalização, barreira de sincronização, esquema SQLite com rollback/unicidade e preservação da emissão manual.
- 176/176 testes Node da regressão do backend sem falhas. `node --check` do teste Chrome sintético e `py_compile` do montador passaram.
- 7 testes Dart novos exercitam intenção explícita, opt-out, histórico, rollback, isolamento, pendências, páginas incompletas, recuperação de resposta perdida sem duplicação, status resolvido, conflito, sessão encerrada, publicação manual e reabertura. **Ainda não executados localmente**: Flutter/Dart indisponíveis.
- A CI de homologação foi preparada para executar os testes novos, compilar a flag exclusivamente QA e comprovar publicação automática sem pressionar o botão de publicação, ausência de compartilhamento implícito e confirmação idempotente pela interface original. Os demais fluxos originais e o modo manual de teste são preservados. A versão ainda precisa passar CI e homologação real.

## Pendências após a candidata

Atualização controlada/republicação de vistoria existente (preservar ações concluídas, eventos e vínculos), sincronização das demais famílias de documentos, autenticação real em navegador, Android/Windows/Minha CIPA. Esta etapa trata primeira publicação de nova vistoria e não altera o status de ações já publicadas. Produção não tocada.

### Integração com o trabalho paralelo

A branch QA recebeu simultaneamente o commit `48b00bccd2e3ac9499223e43eb2d04b16123beb2` (registros de gestão, solicitações e tratativas), também já presente na release QA. Os conjuntos de arquivos eram distintos. A candidata foi integrada sem sobrescrever aquele commit (merge `2fcb9c762a47a98245af707406eb717fe675d4a8`). Regressão Node com os nove arquivos de backend e configuração exatos do commit mais recente: **182/182 aprovados**. A única compilação subsequente usará esse ancestral comum e o workflow exclusivamente de homologação; nenhuma alteração de branch de produção.
