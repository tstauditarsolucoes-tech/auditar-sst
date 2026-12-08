> **Alternativa arquivada em 08/12/2026.** A decisão atual é manter Vercel e Neon. Consulte INFRAESTRUTURA_VERCEL_NEON_SST.md. Não executar este plano sem nova decisão.

# Migração Auditar SST para Cloudflare — homologação

Decisão: usar conta Cloudflare da Auditar para Workers (API e ativos web originais), R2 Standard (arquivos privados) e Hyperdrive (conexão ao Neon existente). Não criar site paralelo, importar históricos antigos ou mudar alias Vercel nesta etapa.

## Conta e configuração
1. Criar ou acessar conta própria em https://dash.cloudflare.com/; manter Workers Free. Não contratar planos pagos automaticamente.
2. R2 Standard: ativar após ler condições de cobrança, criar bucket privado sugerido auditar-sst-homologacao, sem r2.dev público ou domínio público. Franquia 10 GB-mês de armazenamento; operações têm limites próprios e excedentes podem cobrar. Não transferir arquivos reais antes de autorização e teste de isolamento.
3. Hyperdrive: vincular exclusivamente host direto do Neon de homologação ao usuário auditar_sst_native_login, depois que administrador habilitar login restrito. Desabilitar cache de consultas obrigatoriamente, verificar TLS e configuração real da origem. Nunca utilizar proprietário do banco. Limite Free 100 mil comandos SQL/dia, não equivale ao número de requisições HTTP. Segredos devem permanecer no gerenciador seguro da Cloudflare; não em chat ou GitHub.
4. Copiar wrangler.cloudflare.example.json para configuração local após obter ID real do Hyperdrive. Workers_dev e preview_urls desligados por padrão. Não publicar esse exemplo sem revisar e configurar origem protegida. Variáveis SST_AUTH_* e SST_LOGIN_LIMIT_SECRET configuradas pelo operador; verificar JWT, emissor e audience. A confirmação SST_HYPERDRIVE_CACHE_DISABLED_CONFIRMED não verifica o cache no provedor por si só.
5. Validar empacotamento Wrangler, execução real em homologação, sessão e transações PostgreSQL, isolamento e CPU. O adaptador cloudflare-worker.mjs chama a mesma composição native-runtime-core.mjs. Por enquanto permite apenas login de técnico/ADM, sessão de dispositivo e login cliente; não inclui sincronização, telas ou R2. Rotas desligadas por padrão. Extração Node worker_threads de PDF permanece no wrapper Node, indisponível no piloto Cloudflare. Verificar scripts de empacotamento Node existentes após a separação do core.
6. Recuperar três arquivos integrais da versão Vercel do painel, adaptar /api/legacy, integrar R2 com autorização e quotas transacionais, validar as demais rotas, realizar teste E2E e revisar proteção de dados. Workers Free tem limite CPU de 10 ms por requisição; processamento pesado deve ser validado antes de prometer hospedagem integral gratuita.
7. Manter o alias auditar-sst.vercel.app original. Para desligar totalmente a Vercel será necessário endereço workers.dev ou domínio próprio; não se pode transferir domínio vercel.app para Cloudflare.

## Evidência
Código e configuração de exemplo registrados no GitHub, sem conta Cloudflare conectada, sem provisionamento, sem transferência de banco/arquivos ou deploy. Testes Node simulados não comprovam empacotamento Wrangler, rede, CPU ou login real no Workers. Não alterar produção, CIPA ou EPI.

## Referências oficiais
- https://developers.cloudflare.com/workers/platform/limits/
- https://developers.cloudflare.com/hyperdrive/platform/pricing/
- https://developers.cloudflare.com/hyperdrive/concepts/query-caching/
- https://developers.cloudflare.com/hyperdrive/examples/connect-to-postgres/
- https://developers.cloudflare.com/r2/pricing/
