# Repositório de presença e minutas — homologação local

Node 22 com node:sqlite, AES-256-GCM para conteúdo e revisão. Chave de 32 bytes fornecida pelo servidor, nunca no APK, no navegador, no Git ou em logs. IDs de escopo, hashes e versões ficam em claro; proteger o arquivo, backups e ambiente de execução. As conferências anteriores são preservadas, mas não aparecem como atuais quando a minuta ou o snapshot muda. Não implementa política de retenção/expurgo, rotação de chaves ou recuperação de backup.

A Central real continua como fonte autorizativa: stageTrusted só pode ser invocado por código servidor que leu reunião, minuta, roster e snapshot autênticos do Meet. Não expor a função em endpoint público. authorize deve ser síncrono, revalidar sessão, papel, delegação, reunião e escopo. O armazenamento revalida antes de gravar e usa transação SQLite; isso não torna revogação remota ou atualizações na Central atomicamente consistentes com SQLite. Para produção, integrar as autorizações e a invalidação de contexto com a fonte real, testar revogação concorrente, política LGPD, backup e chave. Nunca aceitar dados do navegador como fonte do snapshot. Não é uma ata assinada.

Teste: node --experimental-sqlite --test web_cipa_meet/*.test.mjs. Os testes usam exclusivamente dados fictícios e banco temporário.
