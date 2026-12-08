# Infraestrutura escolhida — Vercel + Neon

Decisão de 08/12/2026: manter os serviços existentes. A alternativa Cloudflare fica arquivada, sem provisionamento. Reutilizar o projeto auditar-sst e o projeto Neon tst; nunca confundir com Ponto RH ou EPI. Preservar o endereço https://auditar-sst.vercel.app/, o painel original, aplicativos Android/Windows e os cinco usuários existentes. Sem migração automática de históricos antigos.

## Verificação real das contas

- Vercel: projeto auditar-sst (prj_7mxB3jm7ewv6kgabsc8CrAzJ4HjE), equipe auditarsolucoes-3990. Proteção de implantação ativa para todos os ambientes. Consulta informa live=false; não significa que a aplicação foi homologada. Conector não retornou o plano de cobrança da equipe, não alterar plano ou proteção. Hobby não permite uso comercial; verificar o plano no painel antes de publicação comercial.
- Neon: projeto tst (plain-lake-39845601), branch sst-api-homologacao (br-noisy-mode-bess53yc). Object Storage habilitado. Existia bucket uploads privado, listado sem objetos. Criado bucket auditar-sst-homologacao PRIVATE em 08/12/2026; listagem confirmou acesso privado. Nenhum arquivo real enviado, sem modificação do bucket anterior. Nenhuma função Neon listada nesta branch. Disponibilidade do recurso de listar funções não equivale a teste de deploy.
- Referência do plano Free atual: 5 GB de Object Storage por projeto, 1 GB de PostgreSQL; verificar plano e uso efetivo no painel. Não prometer 10 GB neste arranjo nem gratuidade ilimitada.

## Arquitetura alvo

Vercel permanece responsável pelos painéis e o link fixo. Neon: PostgreSQL, autenticação, Object Storage privado e, após prova de compatibilidade e autenticação restrita, possibilidade de executar a API via Neon Functions Node.js 24. A API Node atual também pode permanecer na Vercel se plano comercial adequado e homologação. Não escolher automaticamente credencial DATABASE_URL injetada com acesso de proprietário. Conexões de banco devem usar papel auditar_sst_native_login restrito; login está desabilitado atualmente. API deve preservar transações com SET LOCAL ROLE, JWT validado, autorização por empresa, rate-limit e restrições das rotas atuais.

## Integração de arquivos

Bucket preparado não é integração. A rota de fotos e documentos atual guarda bytes no PostgreSQL. Para novos objetos, preparar fluxo privado com metadados por empresa, objeto de chave opaca, SHA-256, limites, autorização no servidor e URL curta com escopo de um objeto ou proxy autenticado. Confirmar upload e conteúdo antes de liberar referência. Cliente só acessa o que lhe foi publicado. Não conceder URL de escrita para qualquer prefixo, não expor credenciais S3, não habilitar public_read. Manter recuperação de objetos legados intacta. Definir backup de objetos independentemente do dump PostgreSQL. Validar limite de uso agregado do projeto.

## Bloqueios

Não houve deploy, liberação de login, mudança de alias, ativação de plano pago ou envio de dados reais. Faltam três arquivos exatos da versão Vercel atual (index.html, cliente-original.js, legacy.mjs), ativação individual dos cinco usuários, vínculos, papel de conexão e configuração de ambiente. Validar empacotamento e execução Neon Functions em homologação antes de mover API. CIPA e EPI não modificados. A opção Cloudflare em docs/MIGRACAO_CLOUDFLARE_SST.md é histórica, não instrução de execução.

Referências: https://neon.com/blog/neon-backend-is-ga ; https://vercel.com/docs/plans/hobby

## Implantação inicial Neon Functions — 08/12/2026

Função auditarsst implantada em sst-api-homologacao, runtime nodejs24, deployment 1; consulta get_function confirmou current_deployment e active_deployment completed. URL: https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech/. Código exato central_neon/neon-functions-health-v1.mjs (commit 1743bf5075646ec6b32142638a49585820332e5b) empacotado como index.mjs, sem dependências externas ou acesso a variáveis de ambiente, banco, arquivos ou dados pessoais. Apenas GET em /, /api/health e /api/v1/health, resposta fixa apiEnabled=false, storageEnabled=false. O provedor confirmou a implantação; a consulta HTTP externa não pôde ser verificada por aqui. Bucket auditar-sst-homologacao listado vazio. Não houve upload real ou integração de dados. Próximos passos: testar HTTP, preparar bundle do runtime existente sem credencial owner injetada, configurar autenticação e papel restrito, integrar bucket privado, validar todas as rotas em homologação. Nenhum alias, painel, conta ou produção foi alterado.

## Adaptador da API Neon Functions

Código de adaptação central_neon/neon-functions-adapter.mjs e neon-functions-entry.mjs preparado para Node 24; reutiliza o runtime original, restringe à origem HTTPS e à homologação, exige preflight com SST_DATABASE_URL e papel limitado, não utiliza DATABASE_URL automática. Flag de liberação compilada permanece false. Logins exigem assinatura HMAC de IP e tempo pelo proxy confiável; esse proxy ainda não implementado, assinatura não substitui autorização JWT. CIPA continua pausada e gravação gerencial/extração de PDF continuam desligadas no adaptador. A rotina tools/package_neon_functions_v1.py monta ZIP de fontes e dependências declaradas, com hashes e teste de sintaxe em CI; não inclui node_modules e não prova instalação de dependências ou execução real no provedor. A implantação 1 de diagnóstico não foi substituída. Novo teste HTTP externo retornou erro de acesso da ferramenta, não se pode afirmar que o servidor está inacessível ao usuário. Bucket permanece privado e sem integração com rotas: falta implementar metadados e autorização, armazenamento e confirmação real de objetos. Próximos passos: instalar dependências e testar o pacote no runtime Neon, implementar proxy de login e configurar credencial restrita por canal seguro, validar integração de arquivos. Nenhum dado real, alteração de produção ou contratação de plano nesta etapa.
