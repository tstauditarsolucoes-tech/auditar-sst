# Sincronização original — entrega parcial de homologação

Branch exclusiva: feature/sst-sincronizacao
Base: 683b6b5f2ffadef4ce02baf1c5d8304bbbe7d300

## Evidências e limites
- Commit 737a9d1e4b478dd56bf580351c474bd6bb7cb967: isolamento por empresa, contrato Web restrito ao epoch QA e retomada idempotente em três filas SQLite simuladas. Execução Actions 48391172155: API, contrato Dart Linux/Windows e SQLite Linux aprovados; SQLite Windows estava em execução na última verificação antes desta alteração.
- Esta alteração adiciona resolução explícita de conflitos de texto: manter versão local e reenviar sobre base revisada, ou aplicar versão remota em transação; duas versões e decisão ficam registradas no banco privado. Não há resolução automática. Exclui exclusões, Ronda, mídia/assinaturas e cadastro de empresas; a interface de revisão ainda não está ligada.
- Os testes novos entram na mesma workflow isolada. Não confundir simulação de três plataformas com APK/EXE/Chrome reais.
- Não modificar Apps Script, IA, Painel do Cliente, registros antigos nem dados de produção.

## Contrato de montagem para os responsáveis Android/Windows/Web
Manter SST_NEON_ORIGINAL_QA=true, SST_NEON_ORIGINAL_SAVE_QA=true, SST_NEON_ORIGINAL_SAVE_DB_NAME=per-user-v1, SST_NEON_ORIGINAL_SAVE_PLATFORM=android/windows/web conforme alvo, SST_NEON_ORIGINAL_RECEIVE_QA=true, epoch de homologação fixo e origem HTTPS autorizada. A Web precisa de mesma origem autenticada, SQLite persistente e gate de empresa QA habilitado no servidor após autorização. Não habilitar flags de produção nem importar registros históricos. Os responsáveis pelas respectivas branches devem montar os candidatos; a presente branch não altera a receita de montagem compartilhada.

## Homologação operacional ainda necessária
1. Conta técnica QA autorizada, empresa sintética, três instalações com armazenamento próprio. Registrar um dado de texto no Android offline, fechar, reabrir, reconectar; verificar único registro e confirmação.
2. Receber no Windows e Chrome, editar em dois clientes desconectados, reconectar e verificar que conflito permanece e não sobrescreve automaticamente.
3. Fechar e reabrir Chrome, confirmar persistência da fila e do cursor. Simular perda de resposta após gravação do servidor e conferir operação idempotente.
4. Ligar a interface original de revisão aos métodos listConflicts e resolveTextConflict; exibir ambas as versões e confirmar decisão explícita. Validar itens que não são de texto separadamente.
5. Repetir em empresas QA distintas e validar troca de conta, reconexão, sessão offline e recuperação após reinício. Limpar apenas fixtures autorizadas.

## Atualização da evidência
- A execução 48434775246 aprovou os seis grupos, incluindo a interface de conflito isolada e as filas SQLite Linux/Windows. O erro de sintaxe da execução 48391872526 foi corrigido em 3d1f176.
- A revisão foi ligada ao AppBar original por patch de montagem QA; ainda falta validar a montagem completa. Novo cenário de três clientes persistentes usa servidor simulado compartilhado, com versões concorrentes, perda de resposta e reinício. Não é teste de navegador ou dispositivo real.

## Evidências adicionais — 09/12
- Execução 48435331243: seis grupos aprovados, incluindo cenário compartilhado de três clientes SQLite em Linux e Windows.
- Execução 48435462509: seis de sete grupos aprovados; Chrome real passou as quatro fases de encerramento e reabertura de abas, SQLite Linux/Windows passou o cenário de três clientes. A falha de contrato Windows ocorreu na instalação Flutter por ausência de unzip, antes dos testes. Reexecução solicitada.
- Novo gate de retomada: trava anterior à consulta de conectividade e abertura do banco; tentativa imediata no retorno da rede e ao retomar o aplicativo; espera progressiva de 5, 10, 20, 40 segundos entre falhas, sem alterar a fila. Reuso do fallback unzip existente para as duas matrizes Windows. Nova validação pendente.
- A integração final exige montar APK, EXE e Web com as flags QA acordadas, validar acessos reais e fazer o teste cruzado autorizado. Não declarar homologação de produção baseada nestes testes isolados.

## Entrega para coordenação — evidência verificada
- Execução 48436398151: 7/7 grupos aprovados (contratos, SQLite Linux/Windows, Flutter de conflitos, Chrome e gate de retomada). Execução 48435462509 também aprovada após repetição do job Windows.
- Execução nativa 48434285029: Android e Windows bloqueados pelo teste `original QA company selector uses authenticated profile only`, erro `Cadastro original de empresas incompatível` em `seedOriginalQaCompanies` linha 37. Sem artefatos nessa execução. Responsabilidade do cadastro e montagem, não corrigida nesta branch.
- Web 48437538483: preflight aprovado; montagem completa 48434273684 ainda em andamento na consulta. Não equivale à homologação de três clientes com Neon real.
- Novo teste original com quatro tabelas operacionais (vistoria, respostas, não conformidades, plano) em três bancos de arquivo; servidor simulado; reinício, perda da resposta, conflito e decisão explícita. Resultado pendente.
- Atenção à integração: `tools/patch_neon_original_entry_qa_v1.py` é arquivo compartilhado com outras branches; preservar os patches de cadastro e Web e incorporar os dois hooks de sincronização (gate foreground e botão de conflito). Nenhum merge direto realizado.

## Integração desacoplada — 10/12
- A execução 48439052974 confirmou o cenário original nos dois sistemas e os sete grupos. PR 102 aberto, sem merge.
- Para reduzir conflito com cinco outras branches, a sincronização agora usa um pós-patch independente `tools/patch_neon_sync_integration_v1.py`. Conservar o bloco original do coordenador no script compartilhado, e chamar `bind_sync_integration(root,sources)` após os demais arquivos serem gravados. O pós-patch falha se a base de sync ou a tela inicial forem desconhecidas; não substitui o arquivo inteiro do cadastro/CIPA/Web/e-mail. Teste de montagem sem credenciais incluído na CI.
- Candidatos nativos 48520049770 aprovados, mas ainda sem RECEIVE_QA. Web ainda sem flags completas. Integração e teste real continuam necessários.

## Recebimento inicial de empresa já vinculada — revisão de segurança
A empresa semeada pelo login autorizado pode coincidir com uma linha do feed, sem versão local conhecida. A ponte passa a reconhecer somente a empresa do vínculo verificado, com nome presente e todos os campos recebidos iguais ao registro local; não executa escrita cadastral nem inscreve registros históricos. Divergência, campo desconhecido, nome ausente e registros históricos permanecem bloqueados. O teste verifica rollback, cursor, versão confirmada, recebimento do próximo registro e ausência de enfileiramento. Este cenário é preventivo, derivado da revisão do código, não uma falha observada em produção. Nova CI pendente.
