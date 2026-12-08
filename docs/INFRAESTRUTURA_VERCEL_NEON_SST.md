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
