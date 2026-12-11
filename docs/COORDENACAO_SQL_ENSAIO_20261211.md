# Homologação SQL conjunta — 11/12/2026

Snapshot 92dff1cd0f1d2155bf542db1e65b74003df428f4.

## Evidência no PostgreSQL

- Manifesto de 11 candidatas 091a, 091b, 092–100: todos os blobs conferidos com os hashes revisados.
- Central br-noisy-mode-bess53yc: pré-requisitos R2, log de e-mail e neon_auth presentes; tabelas de enrollment/convites, helper lock_scope e função de histórico ausentes. Nenhuma tabela de ledger identificada nos schemas auditar_sst/public pelo filtro migration/schema_version; não presumir histórico global completo.
- Ensaio executado exclusivamente na branch QA existente br-still-shape-bekdrile, com checagem do branch_id e estado inicial. Os onze arquivos íntegros foram executados em ordem dentro de uma subtransação PL/pgSQL. Verificados três objetos de enrollment/convite, nove funções cadastrais, helper de bloqueio e histórico, EXECUTE restrito do histórico e ausência de permissões públicas/indevidas nos helpers e R2. Reversão intencional com SQLSTATE ZV911. O comando DO concluiu sem erro.
- Após reversão, conferidas as definições originais de device_session e r2_shadow_receipt, ausência de novos objetos e contagens inalteradas. Consulta independente: 19 empresas e 5 identidades antes/depois; Central também inalterada. Nenhum registro inserido ou importado; nenhum GRANT persistente.
- Este ensaio confirma compatibilidade de instalação de schema em QA e os checks descritos. Não comprova testes de concorrência, sessão real, recebimento de e-mail ou instalação definitiva.

## Ordem de liberação proposta, exclusivamente na homologação

1. Confirmar snapshot de código e conclusão de montagem nativa/Web; validar backup/ponto de recuperação e schema/roles do destino real. O ensaio acima não é histórico de migração aplicado.
2. Conferir novamente os hashes e dependências; programar janela de alteração na Central QA. Executar 091a, 091b, 092–099, 100 como unidade transacional; não executar os SQLs candidates de Minha CIPA sem revisão específica. Preservar registros existentes. Não executar na branch production.
3. Conferir privilégios exatos e regressão de device_session, manter flags de cadastro/login/R2/email fechadas. Só liberar as nove funções cadastrais e admin_users para role restrita após conferência e teste do preflight; não liberar helpers, status de empresa ou acesso direto às tabelas.
4. Publicar somente pacote integrado aprovado no host existente, com configuração protegida preservada e rollback para implantação anterior 48 preparado. Não criar novo serviço; preservar Painel Cliente, IA e Apps Script. Validar /api/health e rotas fechadas antes de habilitar piloto.
5. Configurar Gmail por mecanismo protegido autorizado, sem transferir segredo pelo chat. Validar um PDF sintético ao remetente autorizado, recebimento e histórico; depois definir política automática de produção. Hyperdrive exige configuração e prova real isolada.
6. Validar contas QA ADM/técnico, gravação/sincronização e anexos entre plataformas. Somente após homologação iniciar uso experimental e etapa de IA. Apps Script desativado apenas ao final.

## Estado

Pacote Neon e regressão do servidor do snapshot 92dff1cd0f1d2155bf542db1e65b74003df428f4 aprovados (48815544741 e 48815546668); cadastro, e-mail simulado e empacotamento R2 também aprovados. A montagem integral 48814771748 ainda em execução na última conferência. Nenhuma migração aplicada definitivamente, nenhum deploy, nenhuma credencial copiada e nenhum e-mail enviado nesta etapa.
