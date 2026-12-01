# Conexão do organizador Google Meet — homologação

A conta organizadora é autorizada uma vez por empresa no Auditar SST. Pode ser uma conta da Auditar expressamente autorizada a organizar reuniões daquela empresa ou a conta institucional do cliente. Não há fallback automático entre empresas, mesmo quando o mesmo e-mail é utilizado. Membros não autorizam a API: consultam o link da reunião conforme sessão e convocação. A admissão no Meet depende das configurações e da política da conta.

## Implantação necessária
1. Projeto Google Cloud da Auditar, Meet REST API habilitada, consentimento OAuth configurado e cliente OAuth do tipo aplicativo web. Escopos meetings.space.created (criação de salas) e meetings.space.readonly (consulta de conferências externas); revisar requisitos de verificação do Google.
2. URL HTTPS definitiva de callback em servidor autorizado, autenticação administrativa existente, sessão de navegador confiável e proteção CSRF. Configurar Client ID, Client Secret e chave AES-256 em cofre/variáveis protegidas, nunca no APK, repositório ou chat. Não utilizar a chave de sincronização SST.
3. Integrar createOrganizerConnections com SQLite persistente em servidor/VPS; authorize deve checar gestão explícita de cada empresa e sessão vigente, nunca confiar em campos do navegador. O callback deve vincular empresa e sessão do início; os tokens permanecem no servidor. A interface não deve retornar segredo, access token, refresh token ou verifier.
4. Vincular a sala criada à reunião real apenas após compare-and-set autorizado na Central. Serializar tentativas de criação, lidar com falha/timeout e salas órfãs; não repetir POST automaticamente. Conferir modo, mandato, convocação, revisão e identidade da conexão novamente na publicação. A criação de sala candidata não é publicação.
5. A autorização é por empresa; se uma conta da Auditar for usada em várias empresas, cada associação precisa de consentimento explícito, registro de identidade da conta e administração de revogação; nunca compartilhar credenciais com clientes. Implementar desvinculação/revogação Google e proteção de concorrência entre start/finish/unlink antes de produção. Unlink no módulo remove apenas o vínculo local.
6. Depois da reunião, a leitura de sessões depende de uma instância de conferência vinculada e identidades Google verificadas dos membros. Convidados, aparelhos compartilhados, reuniões híbridas e discrepâncias exigem revisão manual. Nenhum clique comprova presença.
7. Homologar duas empresas, conta organizadora real, autorização negada/revogada, concorrência de callbacks, idempotência de criação, sala presencial/online/híbrida, integração com Central e LGPD. Não liberar dados reais até concluir.

Módulo experimental e testes sintéticos apenas. Não existe callback HTTP instalado, consentimento real, configuração Google Cloud confirmada, sincronização ou publicação de salas automática nesta entrega.

Docs: https://developers.google.com/workspace/meet/api/reference/rest/v2/spaces/create
https://developers.google.com/identity/protocols/oauth2/web-server
