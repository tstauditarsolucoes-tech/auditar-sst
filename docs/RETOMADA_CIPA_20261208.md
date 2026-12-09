# Retomada — CIPA / Minha CIPA

**Decisão atualizada em 09/12/2026:** integrar Minha CIPA à migração do Auditar SST original, com o mesmo Neon, mantendo acesso individual de membro e escopo por empresa/mandato. A pausa de 08/12 fica superada. IA de todos os módulos será a última etapa; preservar o código, sem ativar Gemini ou IA de reunião agora.

## Prioridades da entrega
1. Cadastro, autenticação, permissões e sincronização do SST em Android, Windows e Web; mídia privada e relatórios.
2. Integrar Minha CIPA ao mesmo backend e ao cadastro de empresas do SST, mantendo telas existentes, perfil individual e separação de papéis. Reutilizar migrações 026–043, roteadores CIPA e cliente membro existentes; não criar um segundo banco ou sistema. Validar login, mandato, reuniões, presença, validação por membro designado, atas, vistorias, recomendações e evidências.
3. Retomar rascunhos offline com fila idempotente, fotos e controle de revogação; testar isolamento entre empresas e perfis, gestão pelo técnico/ADM, acesso do membro e disponibilização autorizada ao cliente. Não confundir lembrete com push nem ciência/aceite com certificado digital. Verificar Meet e assinatura separadamente.
4. Homologar em dispositivos e ambiente real. Só depois retomar as IAs originais.

## Limites e bloqueios atuais
- Código CIPA já existe na ramificação; o adaptador Neon hospedado ainda não expõe todas as rotas necessárias. Não abrir rotas automaticamente, sem teste de JWT, limitação de login, vínculo, escopo e bloqueio de acesso cruzado.
- R2 privado criado, mas o teste HTTP do Worker retornou 403; a rota pública de diagnóstico foi desabilitada. Os manifestos existentes não distinguem provedores; não gravar verificação R2 como Neon nem alternar armazenamento operacional antes de resolver essa distinção.
- Preservar o Painel do Cliente atual, Gestão de EPIs e produção. Não importar dados antigos de teste. Manter a base operacional limpa.
- Último ponto anterior CIPA: commit d4afecec14f992d4ec59c08e3aba91ed473a41b7; CI 48050067629 e 48050067573 aprovadas conforme registro anterior. Nenhuma homologação real nova é implicada por este documento.
