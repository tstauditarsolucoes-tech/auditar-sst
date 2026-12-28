# Candidato: backfill de PDF externo publicado — 28/12/2026

O diagnóstico da branch QA aponta um arquivo externo fictício publicado com 1375 bytes sem recibo R2. A função de origem atual só permite preparar cópia de rascunho. Reabrir a publicação seria uma alteração indevida de dados.

A alteração acrescenta a família de manutenção `published_report_backfill` à função existente de recibos; mantém assinatura, permissões, regra de rascunho, escopo do fornecedor, quota e lock global. Somente ADM ativo da empresa, com autorização técnica vigente e relatório publicado associado a vistoria publicada. Confere checksum real da origem, cabeçalho PDF e tamanho. Nenhuma alteração no relatório, status ou links.

A rotina JS é interna, não adiciona endpoint nem aceitação de uma credencial pública; recusa explicitamente qualquer alvo diferente do Fly QA e exige confirmação de escopo. Reutiliza o bucket exclusivo, grava de forma imutável, lê novamente os bytes e só depois confirma o recibo. Retomada idempotente; erro/corrupção não podem gerar nova confirmação. As cópias no Neon são preservadas.

## Validações anteriores à aplicação

- 7/7 testes locais com objetos sintéticos, incluindo isolamento do alvo, confirmação, falhas, quota, checksum, reexecução e objeto corrompido.
- Na branch QA real, a definição anterior foi comparada literalmente com a migração base. Owner e grants da função permanecem os mesmos (API sim, público não).
- Executada bateria SQL no PostgreSQL QA em subtransação revertida: gate antigo de rascunho, metadado exato, ADM/tecnico/anônimo, empresa/relatório/escopo indevidos, hash/tamanho indevidos, verificação sem reserva, reserva e repetição, recuperação sem confirmação, confirmação simulada e compatibilidade do caminho original de recuperação, unicidade e invariância da linha do relatório. A própria rotina de teste verifica retorno da função e contagem dos recibos ao estado original. Os sujeitos fictícios foram fornecidos internamente, não representam login público; a conta de administração do banco não pode assumir diretamente o papel API. A permissão real de execução é validada no servidor QA separado.
- Aplicação do SQL e transferência real somente após esses testes e registro no GitHub. Usar a máquina QA existente, com papel limitado e credenciais já configuradas, jamais a produção. O script de rollback restaura a função, não apaga arquivos ou recibos.

Ainda não é a etapa metadados-only. Antes da remoção de qualquer bytea, validar individualmente os objetos existentes, revisar as dependências de leitura em todas as interfaces, definir recuperação e testar a nova escrita e reversão.
