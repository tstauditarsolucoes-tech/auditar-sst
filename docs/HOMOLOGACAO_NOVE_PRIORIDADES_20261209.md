# Homologação das nove prioridades — 09/12/2026

Escopo: preservar a aplicação original, não produzir substituto. Branch de homologação Neon, sem ativar empresas antigas. IA somente na etapa 8; Apps Script mantido até a conclusão.

## Evidências confirmadas

1. Cadastro: migrações 088–090 instaladas na branch isolada. Nome/CNPJ/cidade/UF confirmados no banco, duplicidade e privilégios indevidos bloqueados. Registro de técnicos/clientes preparado, sem conta nova; ativação real e tela de edição pendentes.
2. Sync: teste transacional das três plataformas, versões 1–3, reenvio idempotente, conflito e escopo aprovados. Teste com três clientes instalados ainda pendente.
3. Mídia: R2 privado vazio; migração 091 separa recibos por provedor e mantém bytes Neon. Worker R2 real retornou 403 anteriormente; sem liberação da API de recibos, sem transferência real.
4. Minha CIPA: login, reuniões, atas, assinaturas, vistorias, progresso e fotos têm implementação QA; integração real dos perfis e fila offline ainda pendentes.
5. Windows/Android: artefatos anteriores aprovados; última montagem em andamento. Web: compilou anteriormente, CanvasKit iniciou no Chrome, login não apareceu; adaptação do bootstrap e SQLite Web ainda precisa passar. O teste passa a consumir o artefato da mesma montagem, sem reutilizar compilação antiga. Não publicar nem alterar o Painel do Cliente.
6. E-mail de relatórios: teste no banco de homologação aprovado em 09/12, com empresa e duas reservas sintéticas revertidas. Primeira reserva SENDING, reenvio idêntico e divergente, transição SENT, transição UNKNOWN, bloqueio de nova conclusão terminal, e bloqueio entre empresas. Contagem final de logs=0 e empresas ativas=0; acesso PUBLIC negado. Nenhum e-mail enviado nesta rodada. Falta autorização explícita de destinatários e PDF, provedor real e confirmação de entrega controlada.
7. Homologação completa: pendente.
8. IAs: adiada.
9. Apps Script: pendente.

Nenhuma das nove etapas está integralmente concluída. Não tratar código preparado ou compilação como homologação operacional.
