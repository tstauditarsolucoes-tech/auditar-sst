# Retomada — CIPA / Minha CIPA

**Decisão atualizada em 09/12/2026:** integrar Minha CIPA à migração do Auditar SST original, com o mesmo Neon, mantendo acesso individual de membro e escopo por empresa/mandato. A pausa de 08/12 fica superada. IA de todos os módulos será a última etapa; preservar o código, sem ativar Gemini ou IA de reunião agora.

## Ordem geral da migração — confirmada pelo usuário em 09/12/2026
1. Cadastro de empresas e usuários.
2. Sincronização automática.
3. Fotografias, documentos e assinaturas.
4. Integração do Minha CIPA.
5. Funcionamento Android, Windows e Web.
6. Envio automático de relatórios.
7. Homologação completa (funcionalidades sem IA).
8. Inteligências artificiais originais, com homologação própria.
9. Desativação definitiva do Apps Script, somente após validar a paridade funcional, os acessos e a recuperação de dados.

## Escopo da prioridade 4 — Minha CIPA
1. Vistorias programadas — rotas integradas e testes automatizados aprovados.
2. Plano de ação e recomendações — rotas integradas e testes automatizados aprovados.
3. Fotografias de antes e depois — rotas integradas e testes automatizados aprovados; ainda no Neon.
4. Sincronização offline — pendente de implementação e homologação, incluindo persistência protegida, retomada, conflitos e revogação.
5. Integração com a conta administrativa e técnica — pendente de homologação das rotas de gestão e dos vínculos.
6. Homologação nos dispositivos — pendente de testes reais.

Reutilizar a implementação original, o mesmo backend Neon, cadastro de empresas e vínculos existentes, mantendo perfis de membro, técnico, administração e cliente separados por permissões. Login, reuniões, presença, atas, ciência, aceite e fotos têm testes de código aprovados na branch, mas ainda não foram liberados a usuários reais. Não confundir lembrete com notificação push nem aceite com certificado digital. Não introduzir funcionalidades novas durante a migração.

## Limites e bloqueios atuais
- Código CIPA já existe na ramificação; o adaptador Neon hospedado ainda não expõe todas as rotas necessárias. Não abrir rotas automaticamente, sem teste de JWT, limitação de login, vínculo, escopo e bloqueio de acesso cruzado.
- R2 privado criado, mas o teste HTTP do Worker retornou 403; a rota pública de diagnóstico foi desabilitada. Os manifestos existentes não distinguem provedores; não gravar verificação R2 como Neon nem alternar armazenamento operacional antes de resolver essa distinção.
- Preservar o Painel do Cliente atual, Gestão de EPIs e produção. Não importar dados antigos de teste. Manter a base operacional limpa.
- Último ponto anterior CIPA: commit d4afecec14f992d4ec59c08e3aba91ed473a41b7; CI 48050067629 e 48050067573 aprovadas conforme registro anterior. Nenhuma homologação real nova é implicada por este documento.
