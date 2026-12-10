# Coordenação Auditar SST — 10/12/2026

Branch exclusivamente de homologação; não publicar nem importar dados antigos.

## Integração 1

- Base central: 683b6b5f2ffadef4ce02baf1c5d8304bbbe7d300
- Android/Windows: eaba0df6731e71d250f8b4c89a479cca3f0af67b (run 48520049770 aprovado, builds QA).
- Sincronização: 8839748deb620e18f4313d75c415d6cc2097b13a (run 48439052974 aprovado, testes isolados).
- Resolução do patch de entrada por comparação com ancestral comum: dois grupos de mudanças nativas e quatro de sincronização, sem sobreposição de linhas; validação de reconstrução de ambas as versões antes da mesclagem. Testes integrados necessários.
- PR #103 registra a tentativa de integração; não forçar o merge.
- SQL: manter 091a/091b (R2), cadastro 092–097 e histórico de e-mail 092 em espera. Conferir mecanismo de migração e nomes já aplicados antes de reservar nova numeração para e-mail. Nenhuma migração aplicada neste passo.
- Cadastro, mídia, Minha CIPA, Web e e-mail ainda não incorporados. IA e Apps Script permanecem etapas finais. Painel do Cliente preservado.
