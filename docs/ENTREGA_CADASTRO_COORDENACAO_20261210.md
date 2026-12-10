# Entrega à coordenação — Cadastro de empresas e usuários (10/12/2026)

## Escopo e evidências

Branch exclusiva: `feature/sst-cadastro-usuarios`. Referência revisada antes desta entrega: `0240341f50d5b3d7efb683157617f5217cc80030`.
Base: `feature/neon-central-integracao-20261207`, commit de origem `683b6b5f2ffadef4ce02baf1c5d8304bbbe7d300`.
Comparação com a integração no momento da revisão: 69 commits à frente, zero atrás, 28 arquivos alterados. Nenhum merge feito aqui.

### Testes efetivamente confirmados

- GitHub Actions [48519802222](https://github.com/tstauditarsolucoes-tech/auditar-sst/actions/runs/48519802222): registration, flutter-registration, original-company-writer e registration-host-smoke concluídos com sucesso.
- Em 10/12, oito suítes SQL executadas novamente na branch Neon exclusiva `br-nameless-hat-beir83ow`, todas aprovadas, com fixtures revertidas:
  - original-cadastro-usuarios-qa.sql
  - original-cadastro-email-qa.sql
  - original-cadastro-api-privileges-qa.sql
  - original-company-lifecycle-qa.sql
  - original-device-provider-session-qa.sql
  - original-registration-scope-qa.sql
  - original-technician-invites-qa.sql
  - original-registration-host-privileges-qa.sql
- Testes Flutter: cliente, interface em análise estática, SQLite real de reconciliação; montagem original base 3.29.66 para os métodos de cadastro. Não comprovam instalação dos binários finais nem login real.
- Função Neon exclusiva `cadastroqa`, implantação 3 concluída. HTTPS 200 em /api/health; rotas cadastrais bloqueadas. A variável protegida de conexão não foi configurada por bloqueio da ferramenta. As flags DB_CHECK, escrita e login estão desativadas. Não usar credenciais de proprietário nem colocar senha em código, chat ou logs.

## Migrações e conflitos de integração

Manter dependências lógicas nesta ordem, independentemente da numeração final:

1. 092-original-cadastro-usuarios.sql (edição e preparação)
2. 093-original-cadastro-email-detail.sql (e-mail verificado e detalhe)
3. 094-original-company-lifecycle.sql (registro de origem, diretório e ciclo de vida)
4. 095-original-device-provider-session.sql (verificação de provedor no perfil)
5. 096-original-registration-scope.sql (escopo integral de empresas e revogação)
6. 097-original-technician-invitations.sql (solicitações de convite)

Colisão identificada em `feature/sst-email-relatorios`: `092-original-report-email-history.sql`. A coordenação deve reservar e renumerar conforme a ordem global, verificar o manifesto de migrações, sem reaplicar migrações já instaladas ou alterar o banco compartilhado sem validação. Nenhuma numeração foi alterada nesta branch para preservar rastreabilidade do banco QA.

Arquivos comuns identificados por comparação de cada branch com a integração:

| Frente | Arquivos comuns com cadastro |
|---|---|
| Android/Windows | tools/patch_neon_original_entry_qa_v1.py |
| Cloudflare mídia | nenhum na comparação atual |
| E-mail relatórios | feature_sources/neon_device_auth_v1.dart; tools/patch_neon_original_entry_qa_v1.py |
| Minha CIPA | feature_sources/neon_browser_transport_v1.dart; feature_sources/neon_device_auth_test_v1.dart; feature_sources/neon_device_auth_v1.dart; tools/patch_neon_original_entry_qa_v1.py |
| Sincronização | tools/patch_neon_original_entry_qa_v1.py |
| Web | tools/patch_neon_original_entry_qa_v1.py |
| Coordenação integrada 20261210 | tools/patch_neon_original_entry_qa_v1.py |

Arquivo comum não significa conflito textual confirmado. A coordenação deve fazer merge em branch de integração própria, preservar os hooks de todas as frentes e executar testes da montagem integral. Não substituir o arquivo inteiro pela versão de uma frente.

## Critérios de aceite pendentes (não declarar concluído)

- Configurar credencial da role restrita no segredo da função exclusiva; verificar dbConnected no preflight mantendo as flags de escrita/login fechadas.
- Revisar os GRANTs mínimos já testados temporariamente, aplicar somente no ambiente QA após a verificação real; validar JWT e OTP do provedor.
- Testar uma conta ADM autorizada e um técnico real de homologação, incluindo ativação/desativação, tentativa de acesso a empresa não autorizada e reentrada.
- Configurar provisionamento do provedor e envio real do convite. A solicitação interna não envia e-mail.
- Validar isolamento de todos os leitores/escritores locais antes de habilitar alteração de status de empresa na interface. A consulta de ativas/arquivadas está implementada; exclusão física bloqueada no modo Neon.
- Confirmar a equivalência das permissões originais, inclusive política dinâmica de todas as empresas, atualmente seleção explícita de empresas existentes.
- Executar instalação/uso Android, Windows e Web na montagem integrada. Nenhuma implantação de produção, migração de registros de teste históricos, alteração nas IAs, Apps Script ou Painel do Cliente.

A entrega é para revisão e integração controlada, não aceite de produção. Evidências detalhadas: [homologação cadastro](HOMOLOGACAO_CADASTRO_USUARIOS_20261209.md).
