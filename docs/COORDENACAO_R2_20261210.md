# Integração Cloudflare R2 — QA 10/12/2026

- Base de coordenação: ddbb882ea44ca665ee4a7cf4fa268bbfdb68c345; origem R2: 88c09ff11cab34c5994c28fcfabbae707779a6e4. Comparação de ambas com o ancestral 683b6b5: zero arquivos em comum. Incorporados todos os 29 arquivos de origem, habilitados apenas workflows de contrato e runtime local/dry-run na branch QA; prova real permanece manual.
- Evidências de origem: 47/47 contratos no run 48520674439; runtime local e JWT sintético assinado no run 48520993103. SQL 091a/091b testado exclusivamente na branch R2 QA, conforme documento de entrega; nenhuma migração executada nesta integração.
- Não liberar flags nem rotas de produção. Hyperdrive não configurado, autenticação remota e clientes instalados pendentes; credenciais devem ser configuradas pelo fluxo protegido autorizado. Não publicar Worker completo. Painel Cliente, IA e Apps Script preservados.
- Ordem nova prevista 091a, 091b, 092–099, 100 (reserva provisória para e-mail; verificar manifesto e histórico antes de renumerar ou aplicar). Integração sem homologação final.
