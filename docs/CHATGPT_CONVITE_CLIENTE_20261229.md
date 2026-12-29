# Convite de cliente — isolado (ChatGPT, 29/12/2026)

Branch de trabalho: `qa/chatgpt-convites`. Base `378b068fce3b6e1fb43dfb5687388c8d6ed93c9f` (a alteração posterior a 4a5b3926 é somente documentação). **Claude é o único responsável pela Minha CIPA.** Nenhum arquivo da CIPA, nenhuma função dela, nenhum aplicativo ou servidor foi alterado nesta entrega.

## Alteração proposta

- `central_neon/migrations/20261229-client-invite-conflicts.sql` substitui apenas `original_client_invite_v1(text,uuid,jsonb)`. A reversão restaura a definição anterior byte por byte. Nenhuma tabela, índice ou função adicional, nenhuma mudança de contagem de saúde: mesmos objetos, assinatura, SECURITY DEFINER, search_path e ACL.
- O modo save recusa com 23505 e-mail com convite CIPA ou diretoria **pendente e vigente**. Convites vencidos, aceitos/cancelados de outro tipo não são alterados. O modo save usa a trava de transação compartilhada 471902603 antes dos locks de escopo e de linha. O cancel do cliente também adquire essa trava antes da linha, para evitar inverter a ordem de locks. Os modos pending/accept recusam conflitos vigentes legados, evitando ativar o perfil errado caso existam registros anteriores à migração.
- Se o convite pendente do próprio cliente expirou, a rotina preserva ID, e-mail, empresa, permissões, solicitante, criação e vencimento antigos, marca status já existente **cancelled** e atualiza somente updated_at. Cria novo convite com UUID e validade de 14 dias. Um convite ainda válido pode ser editado normalmente; quando um ID explícito é informado, o ADM precisa conservar permissão sobre a empresa original. A limpeza automática de expirados do e-mail é uma transição de sistema, sem revelar conteúdo ou permitir mudança de escopo anterior. Se a criação falha, toda a transação reverte.
- Sem exclusão ou alteração de identidade existente, sem senha/e-mail enviado, sem mudança de CIPA/diretoria. Os convites antigos permanecem no banco para auditoria (a listagem original do ADM mostra somente pendentes, não histórico).
- A guarda exige que a definição atual do cliente seja a anterior conhecida ou a nova, e que as tabelas de CIPA e diretoria existam; não sobrescreve uma mudança concorrente. A reversão **não** reabre convites expirados que já tenham sido substituídos.

## Evidência do esquema (QA, somente metadados)

Projeto `plain-lake-39845601`, branch `br-snowy-lab-besdjf1f`, banco `neondb`. Consulta read-only a information_schema.columns e pg_proc confirmou email/status/expires_at/updated_at e UUIDs nas três tabelas; hash da função original de cliente `95caaaf962d07091ab28a9ad32bc6004`, igual ao arquivo original. Hash candidato: `b769c9bedc3b59e3cc1a51a945f2665b`. A trava 471902603 também consta da função original de registro e das funções de convite da CIPA e diretoria. Nenhuma consulta a dados de pessoas, nenhuma gravação no Neon.
 
## Validação

No checkout local, executar:
```sh
node --test tools/client_invite_conflicts_v1/static.test.mjs fly_sst_prod/first-access-runtime.test.mjs fly_sst_prod/first-access-qa-runtime.test.mjs
```

Teste SQL preparado e NÃO executado pelo ChatGPT (psql/PostgreSQL indisponível e Claude fará migração):
```sh
psql -X -v ON_ERROR_STOP=1 -d banco_descartavel -f tools/client_invite_conflicts_v1/stub.sql
psql -X -v ON_ERROR_STOP=1 -d banco_descartavel -f tools/client_invite_conflicts_v1/checks.sql
```
Usar banco descartável vazio; stub carrega os esquemas de convite anteriores reais e usa fixtures fictícias. A bateria verifica as duas direções de conflito solicitadas (CIPA → cliente e diretoria → cliente), atualização de convite ativo, substituição de vencido por e-mail/ID explícito, histórico, vencidos de outros tipos não bloqueando cliente, ambiguidade legada e aceite, autorização, ACL, reversão exata, reaplicação preservando contagens e hash de CIPA inalterado. Para conferir concorrência real, em duas conexões READ COMMITTED do descartável: uma inicia convite CIPA/diretoria (e-mail novo) e segura a transação sem commit; outra tenta salvar cliente para o mesmo e-mail. Deve aguardar a trava 471902603, e após commit do primeiro deve receber 23505. Fazer o inverso no teste do Claude quando a CIPA estiver integrada. Não executar no QA/produção. Não publicar antes do teste SQL e revisão do Claude.

## Handoff

Não usar outra migração de cliente concorrente com esta. Claude integra após a própria entrega da CIPA; conferir MD5 e sequência, repetir a bateria completa. O relatório de CIPA-02 pertence ao Claude; achado preliminar compartilhado no chat, não incluído nos arquivos desta entrega.
