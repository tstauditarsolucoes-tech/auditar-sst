# Integração cadastro — QA 10/12/2026

- Base de integração: fd89484407a786cb378c3ac5da7c4ca3e26c8d29; cadastro: 85f022c7867d061fcb5a8195778c1342dd06bc65. CI de origem 48571180747 aprovado; entrega informa dez suítes SQL aprovadas em Neon exclusivo, sem resíduos. Conexão protegida do host QA pendente; não habilitar login/escrita.
- Patch de entrada: 6 grupos de alterações anteriores e 7 grupos cadastrais sem sobreposição textual; reconstrução de ambas as fontes validada; preservar testes de montagem, sincronização, escopo de empresas e guardas QA.
- Sequência de migrações: R2 091a/091b quando incorporadas, cadastro 092–099 na ordem atual, reservar provisoriamente 100 para e-mail (antes 092); verificar manifesto, histórico aplicado e todas as referências antes de renumerar. Há prefixos históricos repetidos; nunca renumerar migrações já aplicadas. Nenhuma migração executada nesta integração.
- Não publicar nem importar dados antigos. Apps Script, IAs e Painel do Cliente permanecem fora do escopo.
- Testes integrados necessários, incluindo uso real após configuração autorizada da conexão QA.
