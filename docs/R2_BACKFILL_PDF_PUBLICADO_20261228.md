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


## Aplicação e evidência no ambiente real de homologação (28/12)

Aplicada apenas a migração SQL da família de manutenção, na branch de verificação Neon. Checagem posterior: função existente com assinatura intacta, API com EXECUTE e público sem EXECUTE. A máquina Fly QA existente foi iniciada conforme necessário, sem mudança de configuração e sem infraestrutura adicional. O módulo candidato foi executado em processo de manutenção dentro da própria máquina (não foi publicado como rota). A execução utilizou o papel de acesso restrito da API, com identidade fictícia ADM da empresa explicitamente selecionada, sem autenticar uma sessão pública e sem exibir segredos.

- PDF externo já publicado da empresa fictícia de teste: 1375 bytes; o novo recibo foi reservado, objeto gravado e relido, SHA-256 conferido; o leitor original `recoverExternalReport` retornou o mesmo objeto. A segunda execução foi bem-sucedida, usando a chave imutável e preservando o recibo.
- Inventário SQL refeito: seis arquivos, 4762 bytes no Neon, seis recibos verificados compatíveis, zero recibos ausentes/divergentes/não verificados, zero fontes inválidas.
- Leitura física adicional de todos os seis objetos pelo código implantado e conexões reais R2/Neon: 6/6 aprovados. Uma foto de correção, uma foto externa, um PDF externo, dois PDFs internos e uma fotografia interna. O tamanho e SHA-256 de cada objeto lido coincidiram com o registro de origem. Nenhum conteúdo foi divulgado.
- Health após a mudança: HTTP 200, database ready, R2 ready, prévia Web técnica habilitada, operational false (ainda não liberado).
- Nenhum bytea removido, nenhum relatório reaberto, nenhum deploy de imagem, nenhuma execução do Actions, produção e apps nativos intocados.

## Dependências de migração identificadas no PostgreSQL QA

A busca textual por referências nas funções do schema mostra onde revisar os contratos antes de remover bytes. Contagens incluem consultas de metadados, portanto não implicam que todas leiam bytea.

| Tabela | Funções que referenciam a tabela |
|---|---:|
| `cipa_correction_photos_v1` | 1 |
| `cipa_profile_photos_v1` | 1 |
| `external_finding_photos_v1` | 2 |
| `external_reports_v1` | 11 |
| `finding_correction_photos_v1` | 6 |
| `private_media_pilot_v1` | 8 |
| `ronda_private_media_v1` | 3 |

As duas tabelas de CIPA não têm arquivos nesta amostra, mas ainda precisam de suporte R2 e testes antes de afirmar paridade integral. As funções `original_client_pdfs_v1`, `portal_media_v1`, `r2_shadow_receipt_v1`, `original_publication_media_v1` e as rotas originais de upload de evidências/PDF externo precisam revisão explícita de metadados e autorização. Os recibos existentes já guardam tamanho e checksum; não criar registro redundante sem necessidade. A próxima fase é implementar as escritas R2-first com reserva, metadado independente, idempotência e rollback que restaure os bytes e preserve os vínculos; somente depois considerar retirar bytea em homologação, sem perder mídia.
