# Minha CIPA — etapa 4, primeira entrega de rascunhos
Base: 683b6b5f2ffadef4ce02baf1c5d8304bbbe7d300. Não altera produção, Apps Script, IA, painel cliente ou base Neon.
- Ata: salvamento local explícito no editor existente, armazenamento seguro do sistema Android/Windows; Web desabilitado até avaliação de proteção.
- Chave SHA-256 inclui origem, usuário, empresa, mandato, integrante, tipo e reunião, derivada somente após autorização do dashboard. Recuperação exige login e abertura autorizada; não há login offline.
- Revisão local preservada; divergência bloqueia envio/validação, sem reenvio automático. Envio explícito preserva cópia até confirmação; descarte explícito.
- O teste em CI usa o aplicativo de membro de homologação já existente. Não é nova aplicação de produção; ainda não é prova de montagem integral do SST original.
- Pendentes: teste real do armazenamento seguro, troca de quatro escopos, revogação, funcionamento Web, recuperação sem rede após relogin, presença, ações, vistorias, fotos e integração administrativa/técnica. Não declarar homologação.
