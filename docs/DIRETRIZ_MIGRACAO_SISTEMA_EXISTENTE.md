# Diretriz de migração — Auditar SST existente

Registro de escopo em 08/12/2026. Este documento orienta a migração, não autoriza implantação nem alterações em produção.

## Objetivo
Transferir o Auditar SST existente, incluindo Android, Windows e Painel do Cliente, Central Administrativa e Painel Gerencial, para infraestrutura própria, substituindo dependências do Google Apps Script. Manter layout, navegação, identidade visual e funcionalidades originais. Não criar outro site, projeto paralelo de produto ou painel substituto. O ambiente de homologação não é uma nova plataforma comercial.

## Dados e escopo
- Preservar os cinco usuários existentes (1 ADM, 3 técnicos, 1 cliente), permissões e vínculos; não importar senhas antigas.
- Conforme histórico de migração fornecido pelo responsável, iniciar a base operacional nova sem históricos antigos. Manter arquivos, planilhas, registros locais e infraestrutura antiga como backup; não apagar nem enviar automaticamente dados operacionais antigos. Qualquer exceção exige autorização explícita.
- Minha CIPA faz parte da arquitetura final, mas seu desenvolvimento permanece pausado; preservar a interface e funções existentes. Gestão EPI/EPI Campo são projetos separados e não devem ser alterados nesta etapa. Alertas automáticos de exames permanecem fora do escopo; preservar registros de saúde.
- Upload de relatórios externos restrito à equipe técnica autorizada (ADM/técnico conforme permissões), nunca ao cliente. Cliente informa adequações; validação técnica antes de encerrar ocorrência.

## Fontes e evidências
O histórico apresentado cita os códigos Apps Script, 15 conteúdos distintos e 559 declarações de funções antes do manifesto; são números relatados no histórico, não uma nova auditoria integral. Foi localizada na biblioteca uma cópia de ClientPortal.txt (1975 linhas no leitor, HTML original do Apps Script). Não está demonstrado que seja idêntica à publicação Vercel. Não substituir o painel atual com ela sem comparar. O ZIP original e os três arquivos integrais da implantação (index.html, cliente-original.js e api/legacy.mjs) continuam não recuperados. Ver docs/PAINEL_CLIENTE_ATUAL_20261208.md para inventário e hashes.

## Ordem de liberação
1. Recuperar e verificar fonte integral e inventário de dependências e funcionalidades.
2. Definir servidor de destino e domínio estável. A infraestrutura própria pode ser contratada ou administrada pela Auditar; ainda não há destino informado. Neon e Vercel atuais são referências de homologação/implantação, não confirmação de servidor próprio físico.
3. Preparar API, banco, autenticação individual, armazenamento privado, TLS, segredos e rotinas de backup com teste de restauração em homologação. Não promover automaticamente a configuração restrita a preview.
4. Integrar transporte à interface web original e aos apps existentes, preservar offline, impedir importação automática de históricos antigos e remover a chave compartilhada apenas no novo fluxo validado.
5. Testar login real de perfis autorizados, isolamento por empresa, relatórios, fotos, correções, sincronização Android/Windows e recuperação de falhas; verificar paridade funcional com os originais.
6. Gerar APK com identificador e assinatura compatíveis e versionCode superior; gerar instalador Windows. Testar atualização sem perda do banco local. Manter sistema antigo e possibilidade de retorno até aceite.
7. Liberar no endereço definitivo aprovado, desativar dependências antigas somente após validação e backup.

## Situação
Os testes isolados de interface e sincronização anteriores foram aprovados (incluindo agenda run 48081032956). Não equivalem a login real, build de aplicativo instalado, ou migração de produção. Nesta revisão nenhuma infraestrutura ou usuário foi alterado. Evitar ampliar funcionalidades antes de completar a migração do sistema existente.
