# Mídia de vistoria no R2 — homologação real de 28/12/2026

Continuação de [R2_PRIMARY_INTERNAL_CANDIDATE_20261228.md](R2_PRIMARY_INTERNAL_CANDIDATE_20261228.md).
**Somente QA; não é aprovação para produção.**

## Implantação e isolamento

- O pacote do backend candidato (7c23647a0fc12bf0eab2a099e092ae783025c1ab) foi publicado no Fly QA e passou a coexistir com as alterações posteriores do convite de clientes, sem substituir o trabalho posterior.
- A migração da escrita primária R2 foi aplicada de forma atômica na branch Neon `br-snowy-lab-besdjf1f` (`sst-clean-schema-verification-20261222`) após conferir readiness do servidor atualizado. A conferência preservou o conteúdo e recibos legados e as linhas de convites; funções novas com permissões exclusivamente previstas.
- Regressão anterior: 171 testes locais; 147 testes no Dockerfile; três baterias SQL (fluxo, cota, retorno) em subtransações revertidas, inclusive repetição da bateria de retorno após a integração do convite.
- Alvo exclusivo: `auditar-sst-qa`, bucket `auditar-sst-qa-media`, época `sst-homologacao-fly-20261223`, empresa fictícia B. Produção, dados reais, aplicações Android/Windows e infraestrutura paga não foram alterados. Zero novas execuções do GitHub Actions nesta etapa.

## Teste funcional no ambiente real

Executado no contêiner Fly existente, com módulos **efetivamente implantados**, credenciais já configuradas no runtime, pool da API de menor privilégio, PostgreSQL QA e R2 QA reais. Não foi criada rota pública ou sessão de login: o verificador injetado no processo de teste mapeia dois tokens fictícios a sujeitos já cadastrados, ADM e cliente da empresa de teste. Portanto o resultado prova o código de autorização downstream e o armazenamento, não o login real no navegador. O script encontra-se em `central_neon/qa/r2-primary-real-qa-smoke.mjs`; não contém senha, token real nem sujeito de autenticação.

| Operação | Resultado observado |
| --- | --- |
| Envios de PDF, foto e assinatura | 3 × HTTP 201 |
| Leituras privadas | 3 × HTTP 200; bytes e SHA-256 idênticos |
| Reenvio do PDF idêntico, PDF conflitante, envio indevido de assinatura pelo cliente | 200, 409, 403 |
| PDF e foto antes de compartilhar | 2 × HTTP 404 |
| Compartilhar PDF e foto | 2 × HTTP 200 |
| Baixar PDF e foto como cliente | 2 × HTTP 200; bytes íntegros também nas ações do Painel do Cliente original |
| Retirar compartilhamento | 2 × HTTP 200 |
| Tentar baixar ambos depois da retirada | 2 × HTTP 404 |

Total: **19 verificações reais bem-sucedidas**, com checagens adicionais de bytes, hash e ações do painel. Nenhum compartilhamento de teste foi deixado ativo.

### Integridade e armazenamento

| Tipo | Tamanho | SHA-256 |
| --- | ---: | --- |
| PDF | 597 B | d50c75b9e6f229f59e30d7d251a2d0d22b010689062c9b86b293b44781bc62b6 |
| Foto PNG | 86 B | 367f7c748a9164c7bb23d0dd2505069fe520295c409dfc725a49c96a94653424 |
| Assinatura PNG | 111 B | f03657f08fe3a15994df322c053388dddaccc5c2de0c15de8cb0ff0e0a4b7ffc |

Conferência SQL independente: seis linhas de mídia de vistoria, das quais três legadas ainda totalizam os mesmos 2.123 bytes no Neon e três novas têm apenas metadados no Neon (794 bytes de conteúdo exclusivamente no R2). Nove recibos verificados no conjunto (seis anteriores, três novos); nenhuma nova publicação de mídia ficou ativa. Os três arquivos fictícios foram mantidos como evidência recuperável, sem exclusão.

## Ativação

Após a prova acima, a configuração não secreta `SST_R2_PRIMARY_INTERNAL_QA=true` foi implantada exclusivamente no Fly QA (deploy 2562876). A máquina existente retomou e a verificação direta do runtime retornou HTTP 200, `database=ready`, `r2=ready`, `environment=homologacao`, `operational=false`, `primaryFlag=true` e `inviteFlag=true`. O código recusa a configuração fora do alvo e conserva a restrição à empresa B.

## Repetição e retorno

O script é invocado explicitamente dentro do contêiner QA pela administração autorizada e lê a combinação `{staff,client,kind,mode}` da entrada padrão. Os sujeitos fictícios são obtidos por meio autorizado da QA, jamais registrados ou incluídos na linha de comando, chat ou Git. Os IDs de vistoria, registro e arquivos são fixos da evidência: uma nova execução de upload pode retornar 200 por idempotência. Antes de repetir compartilhamento, conferir que a vistoria e a empresa correspondem às mesmas fixtures; terminar com retirada dos dois compartilhamentos. Não usar script ou credenciais em produção.

Para retornar: desligar a flag em QA primeiro; recuperar os três objetos, verificar tamanho e SHA-256, restaurar bytes pela função ADM restrita `r2_primary_internal_restore_v1`; verificar que não há reserva/linha sem bytes antes do script de retorno. Não remover objetos nem recibos para forçar rollback. O retorno completo foi validado em subtransação, não executado destrutivamente na evidência real.

## Pendências de homologação integral

- Autenticação genuína e navegação da Web original com ADM/técnico/cliente fictícios, incluindo relatórios, investigação guiada e fluxo de compartilhamento pela interface.
- Android e Windows: envio, sincronização e leitura com os pacotes preservados; nunca apontar instalações reais ao QA sem plano apropriado.
- Ronda, Minha CIPA, relatórios externos e correções ainda usam o fluxo legado; não generalizar esta prova a eles.
- Estratégia para reservas abandonadas, quotas/custos, lista/retirada/substituição dos PDFs pela interface, publicação automática e demais itens do roteiro.
- Nenhuma mudança ou autorização de produção; sistema integralmente operacional ainda não homologado.
