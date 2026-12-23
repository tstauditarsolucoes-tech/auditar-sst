# Auditoria de paridade do Auditar SST Web — 23/12/2026

Escopo autorizado: somente homologação. O usuário informou que a Web de produção parece antiga e citou os novos modelos de relatório e a investigação de acidente guiada. Não alterar produção ou os aplicativos Android/Windows. Não iniciar novo Actions sem aprovação.

## Fonte de referência verificada no GitHub

- Candidato nativo compilado em 10/12/2026: commit `eaba0df6731e71d250f8b4c89a479cca3f0af67b`, execução [48520049770](https://github.com/tstauditarsolucoes-tech/auditar-sst/actions/runs/48520049770), jobs Windows e Android aprovados, artefatos `16396185074` e `16394188815` disponíveis nesta consulta.
- O roteiro da montagem integral confirma Android 3.29.203+345 (depois de 3.29.202+344) e Windows 3.30.129+316. Não confundir candidatos de QA com versão instalada pelo usuário.
- A referência do pacote Web de produção no manifesto é `52fd883e5ab21b735f41b7f41e8210c4dd0fc685`; o GitHub confirma que é descendente do commit nativo, 426 commits à frente e zero atrás. A montagem Web usa checkpoint `17621877070` (SHA-256 `9896df9b62f98258a37cda9934faaa267b7b289b79c374fd1ae618280d19c29a`), versão 3.30.129+316. A fonte descompactada contém 241 arquivos Dart. A linhagem comum não prova paridade de execução ou de todos os ramos paralelos.
- A branch `feature/minha-cipa-meet-presenca-20261127` é divergente; revisar o que foi/ não incorporado antes de efetivar Minha CIPA. Não fazer merge indiscriminado.
- A compilação de gestão de mídia da homologação 51412499919 passou nos jobs build e stage, inclusive teste no Chrome com central simulada, banco descartável e isolamento de alvos. Branch QA de publicação `release/sst-fly-homologacao`, commit `41f181fd257f7ab43a0156b19fad9511fcde8618`. Não houve deploy. O checkpoint original expira em 30/12/2026; preservar cópia verificada em armazenamento privado antes da expiração.

## Recursos localizados no código original

A Central de Relatórios SST, antes acessível por Empresas → empresa → Central de Relatórios SST, contém os modelos Máquinas e equipamentos (NR-12), Obras e canteiros (NR-18), Inspeção visual elétrica (NR-10), Trabalho em altura (NR-35), Investigação guiada de acidente/incidente e Relatório gerencial mensal. Também contém APR, PT, AR e PET NR-33 guiados, Ronda Expressa e Vistoria. A investigação preserva seis etapas, nove perguntas, fontes verificáveis, cinco porquês, plano de prevenção e revisão do técnico. Os modelos e as etapas não foram removidos do checkpoint.

## Lacunas confirmadas por inspeção e teste de rota local

| Recurso | Evidência | Estado |
|---|---|---|
| Central de Relatórios | `company_detail_screen.dart` → `SstReportCenterScreen`, mas não havia módulo direto na home Web | Atalho Web preparado neste patch |
| Relatórios de campo, investigação e histórico | `sst_report_center_screen.dart`, `sst_report_center_pdf.dart`, `sst_report_center_history_screen.dart` usam `File`, `Directory` e `getApplicationDocumentsDirectory()` para foto/assinatura | Incompatibilidade Web concreta; adaptação local preparada |
| IA visual e demais 16 modos originais | Cliente chama `/api/v1/companies/:id/ai/assistant`; Fly bloqueia rota | Integrar router original com orçamento atômico, política de privacidade, credencial e fornecedor autorizados; nunca ligar implicitamente |
| E-mail de PDF e histórico | Cliente chama `/reports/email` e `/reports/email/history`; Fly bloqueia | Integrar envio autorizado e ledger de idempotência; teste sem destinatários reais |
| Minha CIPA | `SST_CIPA_MEMBER_ORIGINAL_QA` ausente da build Web Fly; login do integrante condicionado à flag e rotas dashboard/equipe bloqueadas | Fase posterior, restaurar apenas depois de revisar permissões e ramo divergente |
| Agenda, obras, biblioteca, rascunhos operacionais e relatórios gerenciais online | Routers especializados existem no código, mas não todos são admitidos no estágio Fly; alguns recursos têm operação local | Inventariar por endpoint e testar cada fluxo em duas empresas |
| Publicação/arquivos de vistorias | Produção não tem flags de publicação; QA possui, nova gestão mídia passou CI | Não confundir CI com homologação real; aplicar migração de gestão somente QA após conferência |

## Correção candidata deste turno (somente Web, sem recompilar)

`tools/patch_original_web_field_reports_v1.py`: acrescenta atalho para a Central de Relatórios na home Web com seleção apenas de empresa autorizada; mantém a navegação de empresa existente e não altera textos/modelos do guia. Usa `sst_field_web_media_v1.dart` para persistir imagens Web localmente no SQLite por usuário, empresa e tipo de relatório, com chaves opacas, limites, verificação SHA-256, rechecagem da sessão e preservação de evidências arquivadas. Fotos são reprocessadas para JPEG; a assinatura permanece PNG. PDF e histórico usam as referências locais verificadas, sem omissão silenciosa. A IA de acidente tem mensagem explícita de indisponibilidade no navegador até existir backend autorizado; a análise manual continua. Não há upload, sincronização R2, envio de e-mail ou compartilhamento novo deste módulo. A cota local é 30 MiB por empresa/usuário; não há exclusão automática. A próxima etapa deverá integrar armazenamento principal R2 e sincronização dos relatórios, sem confundir os arquivos locais com vistoria publicada.

A cadeia completa dos oito patches foi aplicada sobre o ZIP original em cópia descartável e aprovou todos os anchors; Python compilou o patch. Apenas cinco fontes de UI/PDF foram alteradas e dois arquivos (adaptador e teste Dart) adicionados à montagem; código de modelos, guia, banco central e builds nativas preservado. **Não foi possível executar Flutter/Dart localmente neste ambiente**. O teste de mídia está incluído na futura compilação QA; sem novo Actions neste turno (a única autorização já foi usada). O patch não está contido no pacote QA anterior 41f181f; não publicar esse pacote como versão integral.

## Aceite da próxima rodada — não declarar paridade sem evidência

1. ADM/técnico: acessar a Central de Relatórios direto e via empresa; abrir todos os seis modelos e APR, AR, PT e PET. Cliente não obtém acesso técnico. Provar isolamento A/B.
2. Investigação: percorrer seis etapas, sujeitar respostas à revisão, anexar fotografias e assinar, gerar PDF e reabrir depois de recarregar. Testar limite, perda de sessão, corrupção e novo rascunho sem destruir arquivo histórico. Validar PDF da visita arquivada com as mesmas imagens.
3. Comparar inventário de navegação (scripts `audit_navigation_inventory_v1.py`, `audit_navigation_destinations_v1.py` do candidato nativo) e recursos de campo, modelos PDF, DDS, treinamentos, PGR, CIPA, checklists, Agenda, extintores, cadastro e pré-admissão, Central ADM, indicadores, ferramentas e integração de cliente. Não retirar atalhos nem mudar layout nativo.
4. Integrar as rotas fechadas prioritárias de operações, IA e e-mail preservando autenticação, autorização por empresa, controles de privacidade, orçamento e logs. Testar provedores apenas com dados fictícios e consentimento; não criar serviços pagos.
5. Publicar em QA somente após configuração de segredos QA, aprovação de compilação e testes isolados. Verificar R2, testar login real dos perfis de QA, concluir publicação/retirada estáveis. Validar Android, Windows e Web antes de qualquer promoção.

## Infraestrutura pendente

Fly QA ligado à branch de release, deploy automático desligado. A senha do papel nativo Neon QA foi trocada, mas o Fly ainda precisa recebê-la com segurança; o token R2 temporário não instalado foi revogado. O console Neon foi autenticado pelo usuário e a branch QA correta foi aberta; não se exibiram segredos. Não mexer em produção, nem recriar token indiscriminadamente. As contas fictícias existentes aguardam ativação pelo Neon Auth. E-mails `.invalid` não recebem verificação; não falsificar confirmação.

## Continuação — testes reais do candidato e correção de navegação

- O usuário aprovou uma compilação adicional. Execução [51417152652](https://github.com/tstauditarsolucoes-tech/auditar-sst/actions/runs/51417152652): montagem integral, **20 testes Dart** (9 + 5 + 3 + 3), compilação Web JavaScript e empacotamento QA aprovados. O teste Chrome de navegação falhou **antes** da vistoria, com `Original checklist module not visible`; o stage foi corretamente bloqueado. Não houve avanço da release nem deploy.
- A evidência de navegador do artefato 17698398969 confirma que a sessão foi autenticada na central sintética e o atalho de relatórios apareceu. A biblioteca de checklists estava mais abaixo na lista lateral virtualizada. A inclusão anterior no meio da lista deslocava os módulos originais; não indica remoção do módulo.
- Correção: acrescentar novo item depois dos 17 módulos existentes e oferecer ação independente no banner desktop e no corpo compacto/mobile. Exigir login ADM/técnico no atalho, no seletor de empresa e no adaptador de imagens. Preservar o acesso por empresa, a ordem anterior da navegação e os aplicativos nativos.
- O teste local de navegação compara o código original imediatamente anterior ao patch com o código montado: verifica os 17 IDs na ordem original, um único item novo anexado e ações Web independentes. Cadeia completa de oito patches aplicada, Python e Node verificados, 22 testes API/rota/mídia aprovados localmente. O Chromium local não possui o executável de navegador instalado; não declarar um teste visual local como aprovado.
- O teste Chrome proposto agora rola a navegação lateral, abre a biblioteca de checklists, retorna à home, abre o seletor do centro técnico, verifica os seis modelos e os documentos operacionais e navega pelas seis etapas da investigação antes de executar a vistoria, mídia e retirada. Não reduz os requisitos de navegação; verifica o destino real e continua a bloquear a release se falhar. O pacote compilado fica disponível para diagnóstico quando o empacotamento passar, mesmo se o teste de navegador falhar; nunca é promovido sem build inteiramente aprovada.
- A função de gestão de compartilhamento de mídia de `20261223-publication-media-management.sql` foi aplicada **apenas** à branch Neon QA `br-snowy-lab-besdjf1f`, em transação com guardas de versão/permissões. Corpo e ACL comparados após a migração; cinco empresas e quatro vistorias fictícias permaneceram intactas.
- Preservada cópia privada do artefato original como `Auditar-SST-Fonte-Original-checkpoint-17621877070.zip` (SHA-256 já registrado acima) antes da expiração em 30/12. O workflow continua dependendo do artefato GitHub disponível até essa data; a cópia privada permite reconstrução futura, não é um novo build.
- O painel Fly não confirmou a gravação da nova conexão QA: o formulário de edição ficou sem finalizar e a importação em lote não habilitou revisão. A consulta de metadados confirmou que o segredo ainda tinha a versão anterior; o servidor QA permanece suspenso. Não ativar nem publicar enquanto DB e R2 exclusivos de QA não estiverem efetivamente cadastrados e verificados.

### Outra lacuna confirmada para a próxima fase

O DDS original possui captura desenhada, captura facial e PDF com evidências, mas a coleta usa `StorageService.persistPngBytes`, o formulário usa `File.existsSync/Image.file` e o PDF depende de arquivos nativos. Isso impede considerar o DDS Web integral. A correção deve separar evidência desenhada local de prova facial, garantir autorização por usuário/empresa/documento, preservar o PDF nativo, rejeitar emissão como assinada quando a prova estiver indisponível, e homologar antes de liberar dados biométricos. APR, PT, AR e PET usam um modelo separado de assinatura vinculada ao conteúdo e também precisam de teste Web integral. Não habilitar IA, e-mail, facial ou rota de cliente por simples remoção de bloqueios.

## Continuação — falha da execução 51419726059 (Claude, 23/12 ~17h)

- Causa: o teste procurava o modelo "Investigação guiada de acidente/incidente" por texto exato. Na Web, o item é um `ListTile` com título e subtítulo; o Flutter junta os dois num único nó de acessibilidade ("Investigação guiada de acidente/incidente Assistente em seis etapas, coleta de evidências e PDF revisado."). O modelo estava na tela (a verificação dos sete modelos passou antes); só o localizador falhava.
- Correção em `tools/test_fly_original_publication_media_v1.mjs`: o localizador aceita, quando pedido, um nó que comece exatamente pelo título (nó exato continua tendo prioridade) e registra `CONTROL_NOT_FOUND_DIAGNOSTIC` antes de falhar. Nenhuma verificação foi retirada. Acrescentada a abertura de "APR, PT, AR e PET guiados" com os quatro documentos (APR, PT, AR e PET).
- Teste local, sem Actions, com Chrome e a central simulada do próprio teste, sobre o último pacote de homologação publicado (`release/sst-fly-homologacao`, `41f181f`, compilado de `59d75f3`, ainda sem o atalho da home). O caminho até a Central foi o original: Empresas → empresa → Central de Relatórios SST.
  - Localizador exato: não encontra o modelo; localizador corrigido: encontra.
  - Investigação guiada: formulário carregado e as seis etapas percorridas.
  - APR, PT, AR e PET guiados: tela aberta com os quatro documentos e o assistente passo a passo.
  - ADM e técnico veem a Central com os nove itens (Ronda Expressa, Vistoria, quatro roteiros NR, investigação, APR/PT/AR/PET e relatório gerencial mensal).
  - O teste completo seguiu até o fim: vistoria, foto, assinaturas, publicação, compartilhamento de foto e PDF, lista e retirada (`SYNTHETIC_ONLINE_INSPECTION_OK`).
- Conclusão para o usuário: os relatórios novos existem no código original da Web, mas só por Empresas → empresa → Central de Relatórios SST. O atalho direto na home e o armazenamento Web de fotos e assinaturas desses relatórios estão no candidato `a7d1e48` e seguintes, ainda não publicados.
- Pendente: nova compilação no Actions (exige autorização). O workflow só roda quando o próprio arquivo do workflow muda neste branch.
