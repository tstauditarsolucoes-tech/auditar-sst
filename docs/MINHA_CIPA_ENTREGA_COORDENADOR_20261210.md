# Entrega da branch Minha CIPA — 10/12/2026

## Escopo
Branch feature/sst-minha-cipa; referência de integração 683b6b5f2ffadef4ce02baf1c5d8304bbbe7d300. Último conjunto funcional 81d1a0fcf5cf1fd2be5b8729a282dad13fe8c76f. Comparação antes deste documento: 25 commits à frente, 0 atrás, sem merge. Somente CIPA. Não houve alteração em produção, dados de clientes, Apps Script ou IAs.

## Evidências verificadas
- Rascunhos e fotos: execução 48435443165, Linux/Windows, app isolado de integrante.
- Contratos e interface de consulta ADM/técnico, reuniões, vistorias, pareceres, ações e fotografias: 48594100097, sucesso, análise de código e testes de transporte/contratos Chrome, não fluxo humano completo.
- API administrativa e bloqueios de escopo: 48593963535, sucesso, testes simulados.
- SQL candidato de contas: 48593641583, sucesso, PostgreSQL descartável e rollback.
- Validação fotográfica: 48592702036 e 48592814980, sucesso.
- Montagem integral Android/Windows/Web: execução solicitada neste commit via gatilho da branch. Não declarar aprovação antes de verificar todos os jobs e artefatos.

## Coordenação obrigatória
Revisar arquivos compartilhados neon_device_auth_v1.dart, neon_browser_transport_v1.dart, neon-functions-entry-v1.mjs, patch_neon_original_entry_qa_v1.py, workflow de montagem; preservar alterações paralelas. Mudança no workflow integral é somente inclusão desta branch no gatilho. Revisar o diff antes de merge. A proposta de contas fica em central_neon/candidates: reservar número sem colisão, validar com equipe cadastro, manter sem grants até aprovação, não aplicar fixture/teste no Neon. Não habilitar flags de escrita indiscriminadamente.

## Bloqueios para homologação real
- Hospedagem membro e staff limitada a IDs de QA; não é liberação geral. Configurar somente contas sintéticas autorizadas, com provedor verificado.
- A UI ADM está fechada por padrão; flags de conta/validação e grants ainda não ativados. Identificadores de trabalhador/provedor manuais; seletor depende da integração com cadastro original. Não criar credenciais nesta branch.
- O app de integrante foi testado isoladamente em Linux/Windows; confirmar sua entrada, navegação e instalação na montagem original. O offline protegido é Android/Windows, não Web, e exige sessão autenticada previamente. Não declarar paridade Web/offline.
- Conferir delegação de presença, publicação/exportação de ata e assinatura dos membros em conta real; testes isolados anteriores não substituem fluxo de ponta a ponta. Confirmar vínculo ADM/técnico, isolamento entre empresas e mandatos, autenticação e revogação.
- Conferir antes/depois real, envio, reconsulta de integridade, orientação e validação técnica humana; integração com R2 é responsabilidade da branch de mídia. Sem importação de registros antigos.

## Critério de aceite final
Montagem integral verde, artefatos instaláveis, testes reais de login e escopo, presença/ata/assinatura, vistoria, ação, recomendações e fotografias; reconexão e preservação de rascunhos; sem regressão das funcionalidades originais. Coordenador registra merge, migrações, evidências e limitações. Esta entrega é para revisão, não aprovação de produção.
