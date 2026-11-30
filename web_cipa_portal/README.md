# Minha CIPA — portal web individual

Node.js 22. Executar localmente sem configurar a Central: node web_cipa_portal/server.mjs (porta 3000). O login fica bloqueado sem endpoint. Para homologação real configurar CIPA_MEMBER_ENDPOINT (somente URL HTTPS /macros/s/.../exec da implantação isolada do Apps Script) e CIPA_PUBLIC_ORIGIN (origem exata do site). Não colocar chave operacional ou credenciais no cliente. Usar HTTPS no proxy reverso, limite de requisições por IP e proteção contra abuso de OTP; verificar os limites do gateway Apps Script, política LGPD, backup e isolamento antes de liberar.

O portal usa sessão pessoal apenas na memória do navegador; login por código, dashboard com validação adicional do escopo, convocação, consulta do Meet, ciência, observação textual e confirmação de leitura de orientação. Não registra presença ao clicar. Sem cache offline, fotos, mural, minutas ou administração no navegador nesta versão; essas funções não devem ser anunciadas como concluídas. O backend continua autoridade única. Revogação só impede acesso futuro via servidor; links Meet já recebidos não podem ser revogados pelo portal (controle na sala externa). O ambiente web não substitui o app Android.

Testar: node --test web_cipa_portal/server.test.mjs
Teste de integração com servidor fictício; não confirma e-mail, Google Meet nem contas reais. Não instalar Apps Script ou publicar em produção sem autorização e validação da Central isolada.
