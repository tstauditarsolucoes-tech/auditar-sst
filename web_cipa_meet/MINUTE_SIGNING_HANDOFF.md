# Ata digital — integração de homologação

O portal /demo/ registra somente leitura de exemplo, horário local e pedido de correção. Esses registros são voláteis e não são assinaturas digitais, presença comprovada nem ata oficial.

## Contrato servidor
1. A Central fornece, por leitura autorizada, empresa, mandato, reunião, minuta, revisão, PDF original e roster de pessoas presentes/ausentes já conferido. Usar IDs individuais, não cargos.
2. prepareSigningHandoff valida o contexto revisado, deriva os signatários e calcula SHA-256 do PDF original. Persistir o contexto e a revisão no servidor com autorização e controle de concorrência.
3. Um provedor qualificado a selecionar deve oferecer assinatura PAdES com certificados ICP-Brasil, identificação individual dos signatários e evidência verificável. Não usar confirmação de leitura como assinatura.
4. Criar transação no provedor via servidor, com vínculo de revisão e ID de operação idempotente. O participante autenticado recebe somente sua própria sessão de assinatura. Não guardar tokens do provedor no navegador ou no Git. Conferir possibilidade de uso no navegador móvel com o provedor.
5. Notificação de conclusão não é prova: autenticar webhook, consultar o provedor e verificar criptograficamente o PDF final, cadeia, revogação, identidade de cada pessoa, integridade das revisões e vínculo ao documento original. O adaptador de verificação é obrigatório e ainda não existe.
6. verifyArchiveCandidate recusa escopo/revisão divergente, PDF alterado, ausência de adaptador, signatários extras/duplicados ou incompletos e retorno sem verificação. O resultado é candidato, não arquivamento.
7. Revalidar a revisão e autorização dentro da transação de arquivamento. Persistir bytes finais, hash, recibos/evidências e histórico em armazenamento protegido; sincronizar com Central por ID idempotente. Se houver revisão nova, cancelar fluxo anterior no provedor e preservar evidências históricas, sem reaproveitar assinaturas.

## Pendências obrigatórias
- Seleção, contratação/configuração de provedor de assinatura qualificada, política de certificados e contas individuais.
- Adaptador concreto de criação de sessões, webhook e verificação PAdES; teste com certificados reais e verificador independente.
- Central isolada de homologação, autorização por sessão e mandato, armazenamento persistente, sincronização, auditoria, retenção e backup.
- Teste ponta a ponta: desktop/celular, saída antes de assinar, revogação, correção, concorrência, falha do provedor e recuperação.
- Revisão de requisitos legais vigentes e LGPD antes de produção.

Testes atuais usam PDFs sintéticos e verificador fictício; não demonstram validade de assinatura. O código de preparação nunca deve ser exposto diretamente em HTTP.
