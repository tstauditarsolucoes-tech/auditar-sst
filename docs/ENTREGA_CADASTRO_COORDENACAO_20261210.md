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

## Integração na Central existente — 11/12/2026

A pedido do usuário, não é mais necessário condicionar a entrega à configuração da conexão na função isolada cadastroqa. A Central auditarsst (branch br-noisy-mode-bess53yc, implantação ativa 48 no momento da consulta) já possui as variáveis SST_DATABASE_URL, SST_LOGIN_LIMIT_SECRET, SST_SYNC_EPOCH e configuração de autenticação, conforme metadados consultados sem ler valores. Isso não comprova a execução das rotas novas.

- 2a08695: módulo registration-central-qa-v1.mjs usa o mesmo postgresOptions e preflight da Central, mesmas variáveis protegidas, role restrita e TLS; verifica privilégios cadastrais antes de encaminhar ao native-router existente.
- db7cbf6: integração ao adaptador central existente sem modificar a ordem das outras rotas. Flag SST_CENTRAL_REGISTRATION_QA, independente de SST_CENTRAL_REGISTRATION_LOGIN_QA. Ambas fechadas por padrão. Exclusivas da branch de homologação e do origin central. A preparação direta por UUID e alteração de status de empresa continuam fora da allowlist; sessão existente fica no adaptador anterior. Login opt-in usa o limitador durável existente com bucket compartilhado de QA, não confia em cabeçalhos de IP.
- e3413ee / 751af76: testes de roteamento, bloqueio padrão, produção, origem, JWT, preflight, privilégios, rate limiter e fechamento de recursos; CI inclui regressão do adaptador central original.
- **Não publicar a versão desta branch sobre a Central atual.** O adaptador central ativo evoluiu em outras frentes. A coordenação deve reconciliar os hooks na montagem integrada, preservar todas as rotas de autenticação existentes (inclusive SST_ADMIN_LOGIN_QA), aplicar migrações 092–099 na ordem global revisada, conferir GRANTs de modo controlado, testar o preflight e só então habilitar as duas flags no ambiente de homologação com a credencial já configurada.
- O preflight cadastral exige admin_users e nove funções cadastrais, sem concessão direta aos helpers/tabelas; a função de status de empresa fica fora da rota central até isolamento local. Nenhum GRANT permanente foi aplicado aqui.
- PR #104 continua rascunho, sem merge; nenhuma publicação ou modificação no servidor central ativo, produção ou outras branches. A conexão existente será reutilizada pela coordenação; não há necessidade de copiar sua senha para outro host. Login real e convites do provedor continuam pendentes.

## Revisão da coordenação — integração incremental

- A branch de coordenação, no commit 24facfa2cba5c0a043cc65cedbd83168ab31041e, já contém o ancestral 85f022c7867d061fcb5a8195778c1342dd06bc65 do cadastro. Restava o conjunto posterior de cinco commits de reutilização da Central. A revisão anterior na seção de conferência final descrevia a situação antiga.
- CI 48813506605: quatro grupos aprovados, inclusive Flutter.
- Consulta somente leitura no banco compartilhado br-noisy-mode-bess53yc confirmou ausência das tabelas de enrollment/convites e das funções create_v3/lock_scope. A incorporação de código não implica aplicação das migrações; a coordenação deve resolver a ordem global antes de qualquer GRANT ou liberação.
- 6fef7f5: ensaio automatizado em checkout temporário da coordenação fixado no commit acima. Aplica somente três hooks no adaptador e copia os dois módulos novos, verifica que a reversão exata restaura o arquivo original byte a byte e executa testes cadastrais e regressão da Central. Nenhuma alteração na branch de coordenação pelo ensaio.
- Manter a PR 104 como histórico do pacote completo; encaminhar o delta em PR rascunho com base na branch da coordenação. Não mesclar automaticamente. O teste de compatibilidade do checkout fixado não comprova a compatibilidade de todos os commits futuros nem login real.

## Conferência após incorporação à coordenação (11/12/2026)

- Comparação com coordenação no commit 96d42d8547e45150f62dd30e9c9902679426b747: ancestral comum 70cbb7c566cb065cd67cc9d2a3e70541cf8ecf79, incluindo os hooks de reutilização da Central. Restavam, antes deste complemento, somente CI de compatibilidade e documentação na branch cadastral. Conferência do adaptador integrado confirmou os hooks cadastrais e o código de e-mail preservado.
- A coordenação reservou os arquivos 092–099 para cadastro e 100 para histórico de e-mail, eliminando a colisão de nomes na montagem. O banco compartilhado ainda não continha as tabelas/funções cadastrais na consulta de metadados; isso não comprova aplicação das migrações.
- Seis workflows da coordenação no commit d4209c7facd1d898bebf8820eb35dff7b776422a concluídos com sucesso, inclusive cadastro, roteador central, pacote Neon Functions, sincronização, e-mail e pacote Cloudflare.
- 5fc1296: décima primeira suíte SQL, original-central-registration-grants-qa.sql, executada com sucesso exclusivamente na branch Neon de cadastro. Concede temporariamente as nove funções cadastrais necessárias, além do admin_users já existente, exercita cadastro, convites, ativação e desativação sob auditar_sst_api, nega execução direta de helpers e função de status empresarial, verifica ausência de acesso direto às tabelas, reverte fixtures e concessões. O teste não simula o login real da role de conexão.
- O próximo passo de execução pertence à coordenação: aplicar a sequência global em homologação, verificar preflight do servidor existente e liberar o cadastro de modo controlado. Nenhuma alteração de banco compartilhado, produção ou merge realizada por esta frente.
