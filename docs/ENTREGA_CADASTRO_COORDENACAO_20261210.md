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

## Complemento de segurança transacional

- Commit 256f8e3: migração 098-original-registration-atomic-scope.sql aplicada exclusivamente na branch Neon de cadastro. Revalida e bloqueia as linhas de autoridade ADM e seus vínculos de empresa durante a preparação/edição de técnicos, em conjunto com o advisory lock de cadastro. Preserva a revogação de vínculos de empresas arquivadas e não concede execução da função interna à API.
- Commit 91477ce: nona suíte SQL, original-registration-atomic-scope-qa.sql, executada com sucesso. Testou presença do advisory lock, rejeição de administrador/empresa alheios, duplicidade, empresa arquivada para ativação, vínculo revogado e administrador inativo, ausência de permissão direta da API e rollback dos registros de teste. Não é teste de duas sessões concorrentes reais.
- As oito suítes SQL anteriores foram repetidas após a migração 098, todas aprovadas.
- A sequência lógica cadastral passa a ser 092–098; 098 depende de 096. A numeração final segue sujeita à coordenação. PR #104 permanece rascunho, sem merge.
- Nenhuma credencial de servidor foi configurada, nenhum convite real enviado e nenhuma alteração fora da branch exclusiva realizada. As pendências operacionais registradas acima permanecem.

## Complemento — escopo dos convites (10/12/2026)

- CI 48564987872 concluído com sucesso após a rodada anterior.
- 698d7e5: migração 099-original-invite-atomic-scope.sql aplicada somente no Neon de cadastro; solicitação e conclusão/cancelamento de convite passam a revalidar e manter a autoridade administrativa dentro da transação. Depende de 097 e 098.
- 32756b7: décima suíte SQL original-invite-atomic-scope-qa.sql aprovada. Rejeita conclusão e novos convites em empresa arquivada, cancela convite arquivado apenas com vínculo válido, permite nova solicitação após restauração e verifica que falhas não criam identidade nem concedem acesso. Fixtures revertidas, nenhum e-mail enviado.
- Nove suítes anteriores executadas novamente após 099 e aprovadas. Não é teste de concorrência real de duas sessões.
- Sequência lógica cadastral 092–099. Numeração final sob responsabilidade da coordenação. PR #104 permanece rascunho. Pendências de credencial protegida, login real, equivalência das permissões, arquivamento na interface e montagem integral permanecem; não houve mudança de produção.

## Conferência final da entrega e bloqueio operacional

- CI 48565913855, commit 13d66a5: quatro grupos concluídos com sucesso.
- Consulta real ao banco exclusivo: zero registros nas tabelas de novos cadastros empresariais, técnicos e convites; 1 ADM ativo e zero técnicos ativos. Nenhum resíduo de fixtures nas três tabelas.
- Consulta real de privilégios: as 10 funções cadastrais, o helper de bloqueio e a preparação direta por UUID não possuem EXECUTE para PUBLIC nem auditar_sst_api. As roles auditar_sst_api e auditar_sst_native_login não têm superuser, bypassrls, createrole ou createdb. A primeira não permite login. Isso confirma o estado fechado, não o acesso da aplicação ao banco.
- Função cadastroqa: implantação ativa 3 concluída. Metadados não incluem SST_DATABASE_URL. Nenhuma tentativa de contornar a restrição de credenciais. Falta configurar o segredo no ambiente protegido da função e validar a conexão real antes de qualquer liberação de escrita/login.
- PR #104: aberta, rascunho, não mesclada, mergeable com a base original no momento da consulta. A branch de coordenação ainda não contém as alterações cadastrais. A ausência de conflito com a base original não certifica compatibilidade com as demais frentes.
- Não ampliar funcionalidades nem habilitar acessos por pressão de prazo. Os critérios de aceite pendentes acima devem ser cumpridos antes de declarar conclusão. Próxima ação indispensável: configuração autorizada e protegida da conexão do host QA; nenhuma senha em chat.
