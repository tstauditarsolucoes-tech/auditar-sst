# Homologação real do Auditar SST — 28/12/2026

## Escopo e isolamento
- Servidor existente: `auditar-sst-qa` (Fly), release v19; branch QA do Neon `sst-clean-schema-verification-20261222`; bucket privado `auditar-sst-qa-media`.
- Base observada no GitHub: `4500676803e9eda1e25c3c6752582088403d2ce1` (branch de desenvolvimento `qa/sst-fly-painel-completo-20261225` e release QA).
- Health da aplicação: banco e R2 prontos, prévia técnica Web habilitada, operação geral ainda desabilitada.
- Não houve alteração da produção, dos dados reais, de Android/Windows, nem nova infraestrutura ou execução do Actions.
- A máquina QA existente foi reativada para executar os testes e mantém sua configuração de suspensão automática.
- O primeiro acesso está disponível na Web QA. Três das cinco identidades fictícias previstas estão vinculadas ao provedor: ADM nas duas empresas, técnico da empresa A e cliente da empresa B. As outras duas ainda não estão vinculadas/verificadas.

## Resultados desta sessão (56 verificações)
Esta é uma homologação de integração do código implantado com PostgreSQL/Neon e R2 reais, não uma homologação integral de ponta a ponta pela sessão autenticada de navegador. Os testes foram executados dentro da máquina QA, com o adaptador interno de identidade controlada e as identidades fictícias vinculadas; não foram criados endpoints de teste, não se alterou nem se contornou a autenticação pública. Nenhum JWT do usuário final foi obtido ou simulado como login genuíno.

| Bateria | Aprovadas | Ambiente |
|---|---:|---|
| Papéis, isolamento, sincronização e leitura do painel | 13/13 | Funções e transações reais, papel limitado da API |
| Configuração do painel integral e permissões | 10/10 | Banco real, transações revertidas |
| Vistoria, não conformidades, plano de ação e publicação | 7/7 | Native router implantado, banco real |
| PDFs e fotos, compartilhamento e revogação | 26/26 | Rotas implantadas, Neon e R2 reais |
| Total | 56/56 | Homologação |

### Alterações persistentes exclusivamente fictícias
As duas empresas fictícias criadas para esta homologação tinham a gravação Web desabilitada. A habilitação foi aplicada apenas às duas empresas previamente autorizadas, conferindo os cadastros exatos e sem habilitar outras empresas.
Foi criada uma vistoria marcada como teste, com dois achados, plano de ação, prioridades, prazos e preservação do status concluído; verificaram-se rejeição de publicação de rascunho, isolamento do técnico, publicação de vistoria finalizada e idempotência. A vistoria permanece como evidência fictícia para testes posteriores.
Foram gerados um PDF válido e uma fotografia PNG sintética, sem dados de clientes reais; os dois arquivos foram enviados pela rota real. O operador autorizado conferiu seus checksums e downloads. O cliente não teve acesso antes de compartilhar. Após compartilhar explicitamente cada arquivo, o cliente vinculado baixou os arquivos pelo caminho R2, com conteúdo íntegro. Houve bloqueio entre empresas e do técnico na rota do cliente. Testou-se ainda que o cliente não pode retirar o compartilhamento, que a retirada pelo operador funciona e que as URLs de download deixam de conceder acesso. Conferência final do banco: dois registros privados, zero vínculos de compartilhamento, 2082 bytes de mídia ainda armazenados no banco. Os arquivos de teste permanecem privados para testes futuros.

## Pendências antes de produção
- Login real nas contas fictícias pelo provedor e pela interface; completar as duas vinculações restantes por meio do primeiro acesso legítimo. Não incluir senhas, OTPs, aliases ou identificadores de identidade no repositório.
- Avaliar o fluxo de navegação autenticado no navegador: vistoria/checklist, publicação, painel do cliente, PDF, fotografia, retirada e substituição de relatório. Teste de API não substitui a experiência integral.
- Preservar toda a interface original (relatórios adicionais, investigação de acidente guiada, Ronda, Vistoria, APR/PT/AR/PET, e demais recursos históricos). As restaurações da Web de 24/12 foram compiladas e testadas em CI, inclusive navegação sintética; os documentos estruturados novos ainda precisam de sincronização central. Verificar a paridade com o inventário e o fonte original preservado antes de liberar a versão.
- Implementar a etapa de armazenamento principal no R2 (Neon apenas metadados, migração reversível, checksum, quotas, compatibilidade e testes). O upload validado nesta sessão ainda tem duplicação no banco; não confundir teste de compartilhamento com conclusão dessa migração.
- Publicação automática/atualizações, lista e substituição de PDFs anteriores, IA/e-mail, Minha CIPA e demais itens do roteiro pendente.
- Validar os aplicativos originais Android e Windows e o fluxo offline e sincronização antes de qualquer decisão de produção.
- Manter produção intocada durante a homologação; nenhuma aprovação integral ou autorização de produção decorre deste registro.

Referência anterior: `docs/REVISAO_PR115_E_HOMOLOGACAO_FLY_20261223.md` e `docs/AUDITORIA_PARIDADE_WEB_SST_20261223.md`. A fonte original foi preservada em backup autorizado antes da expiração do artefato GitHub.
