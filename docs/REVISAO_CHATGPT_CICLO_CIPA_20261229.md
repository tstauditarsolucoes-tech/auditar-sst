# Revisão independente — ciclo de acesso da Minha CIPA (29/12/2026)

Base imutável: `b4eb68fb333f4163cbd8ab1235167cfa8f6c5818`. Revisão estática, sem alterar a Minha CIPA. Arquivos lidos: migração 20261229-cipa-member-access-lifecycle e retorno, cipa-staff-runtime, cipa-member-runtime, first-access-runtime, os três .dart.txt referenciados pelo montador Minha CIPA, checks.sql e documentação do ciclo. Consultas exclusivamente de catálogo no ramo QA confirmaram o corpo de cipa_member_scope(), cipa_mandates_v1(), constraints e índices; nenhum dado de pessoas foi lido. Não executei a bateria SQL nem reproduzi corridas no banco; os cenários abaixo são deduções de código, com testes propostos para o Claude em PostgreSQL descartável.

## Resumo

O revoke individual tem escopo correto (empresa + mandato + membro), lock da linha, desativação lógica e auditoria atômica. A rechecagem de escopo a cada nova requisição permite negar um JWT ainda válido depois da revogação. O sync na mesma transação do salvamento é uma boa direção. O fluxo comum e os testes 261/261 comunicados pelo Claude são evidência importante, mas não cobrem todas as ordens concorrentes nem os estados de convites.

### CICLO-01 — Alta — recondução pode sobreviver ao encerramento concorrente

**Evidência:** SQL linhas 145–160, 180–182, 209–235: save lê o mandato sem FOR SHARE/UPDATE, depois cria vínculo ativo; sync só atualiza os vínculos existentes naquele momento. cipa_member_scope() real (md5 c82b6fb7c0e4b40cabe1f44c778555d2) filtra empresa ativa, vínculo ativo e datas, mas não o estado do mandato. A tabela real cipa_member_links não tem FK para mandato nem constraint que obrigue seu status a ser ativo.

**Entrada → resultado errado:** integrante reconduzível, novo mandato em vigor. Sessão A inicia save e lê o mandato ativo; pausa antes de inserir vínculo. Sessão B encerra o mesmo mandato e executa sync, que ainda não vê o novo vínculo; commit. A prossegue e registra vínculo com datas e status da versão antiga; commit. O dashboard da sessão existente pode encontrar um único vínculo atual embora o mandato esteja encerrado. É uma hipótese concorrente a reproduzir; não implica vazamento já observado.

**Sugestão:** lock de empresa e mandato em ordem consistente com cipa_mandates_v1 (empresa antes do mandato; analisar também a trava global e o accept), revalidar estado/data após espera; cipa_member_scope deve exigir mandato ativo/vigente por (company_id, id) como defesa em profundidade, não depender exclusivamente de sincronização de cópias. Testar as duas ordens de commit, a prorrogação concorrente e JWT aberto. Não aplicar apenas um lock invertendo a ordem dos existentes.

### CICLO-02 — Alta (lacuna de teste de isolamento; código atual correto) — ID do mandato não é globalmente único

**Evidência real:** chave primária de cipa_mandates_v1 é (company_id, id); único índice adicional é (company_id, establishment_key) WHERE status = 'active'. Nenhum índice único somente em id. No ciclo, sync seleciona corretamente WHERE company_id=p_company AND id=... (linha 147). O relatório do Claude considerou equivalente o mutante sem filtro de empresa porque id seria único; o esquema não garante isso.

**Entrada → resultado errado no mutante:** empresas A e B cadastram o mesmo UUID M (API aceita UUID fornecido pelo cliente), A ativa até dezembro e B encerrada hoje. sync(A,M) sem o filtro lê uma linha não determinada e pode truncar/inativar vínculos de A usando as datas/status de B. O WHERE das atualizações ainda impede gravar linhas de B, mas não impede usar metadados de B para modificar A.

**Sugestão:** conservar o filtro atual e criar duas empresas com o mesmo UUID, status/datas diferentes, e pelo menos um vínculo por empresa; provar que o sync de A só lê A e B fica intacta. O mutante deve falhar em ao menos uma ordem de inserção/execução; não aceitar a equivalência. O teste é independente de a UI gerar UUID aleatório.

### CICLO-03 — Média/alta — convite pendente de mandato encerrado prende a nova emissão

**Evidência:** pending/accept exigem mandato ativo e vigente (39–45, 78–83); sync não encerra convites pendentes (145–161); save encerra somente expires_at<=now() e depois verifica conflito de e-mail pendente (188–201). Cliente/diretoria verificam pendente e vigente pela expiração, não por estado do mandato.

**Entrada → resultado errado:** trabalhador convidado ontem, ainda não aceitou. Técnico encerra mandato A hoje e cria B; primeiro acesso do convite A já é indisponível. Convidar o mesmo e-mail para B retorna 23505 por até 14 dias, e o mesmo e-mail também pode bloquear convite de outro perfil. É possível contornar manualmente selecionando A e cancelando; não é perda de dados, mas o roteiro de renovação não cobre essa situação.

**Sugestão:** no encerramento terminal do mandato, transicionar convites ainda pendentes daquele par empresa/mandato para cancelados, mantendo histórico e registrando motivo; fazer atomicamente, com ordem de travas compatível com accept/cancel/save. Se optar por cancelamento manual, exibir claramente o mandato anterior e uma mensagem com o procedimento sem expor dados de outra empresa. Testar um pendente e um aceito no fechamento, novo convite em B, e tentativa de aceitar o antigo após fechamento.

### CICLO-04 — Média — fallback 22023 permite salvar sem sincronizar

**Evidência:** cipa-staff-runtime.mjs 126–134: qualquer SQLSTATE 22023 durante sync é tratado como função antiga. Também não valida o retorno ok/status/mandateId. Além disso, o sync está condicionado a allowInvites.

**Entrada → resultado errado:** em versão pré-migração, ou após retorno só da função, servidor ainda expõe a tela de encerramento. PUT encerra mandato, sync lança invalid mode 22023, runtime desfaz só o savepoint e confirma PUT; membro continua com vínculo antigo e acesso. Com flag de convites retirada, mas acesso de membro mantido, o mesmo ocorre sem chamada sync. No caso normal migrado o payload atual é válido; risco de transição/rollback ou regressão.

**Sugestão:** remover fallback quando o ciclo estiver habilitado; usar capability/readiness explícita (fingerprint/versão do contrato) para só habilitar encerramento e acesso quando sync disponível; verificar resposta sem mascarar 22023; o desligamento independente da criação de convites não deve interromper sincronização de vínculos existentes. Testar função antiga, erro 22023 inesperado e resposta ok=false, e combinação de flags; manter todas as rotas QA fechadas na produção por enquanto.

### CICLO-05 — Média — conflito legado aparece somente depois de alterar a senha do provedor

**Evidência:** a migração nova faz verificações cruzadas em save/accept, mas não em pending (32–51). first-access-runtime.mjs pendingInvite agrega somente respostas available=true. Cliente atualizado retorna unavailable quando existe outro convite vigente. 

**Entrada → resultado errado:** fixture anterior às guardas com pendentes CIPA e cliente para o mesmo e-mail, ambos válidos. A consulta de cliente retorna indisponível pelo conflito; CIPA pode retornar disponível. O fluxo de primeiro acesso poderá enviar/verificar código e alterar senha do provedor, mas o accept CIPA lança 23505; usuário termina sem acesso, após etapa de senha. Com duas respostas disponíveis, a agregação bloqueia corretamente; esta lacuna é especificamente a assimetria das guardas. Não há concessão indevida no accept.

**Sugestão:** aplicar no pending CIPA a mesma recusa de conflitos vigentes, ou implementar consulta única e atômica que diferencie conflito de ausência antes de qualquer efeito no Auth. Testar registros legados cliente+CIPA e diretoria+CIPA, e convites vencidos que não bloqueiam. Preservar respostas externas genéricas.

### CICLO-06 — Média — título permitido ao criar mandato é recusado no convite

**Evidência:** app device_auth_methods 21–28 e consultation_state 166 permitem 300 caracteres; função real cipa_mandates_v1 e CHECK da tabela aceitam 1..300, mas save/accept do convite limitam título a 200 (83/182) e cipa_member_links também tem CHECK de 200.

**Entrada → resultado errado:** título de 201 caracteres, mandato criado com sucesso, trabalhador sincronizado, convite recusado 42501. O texto atualmente sugere erro de sincronização ou mandato fora de vigor, embora ambos estejam corretos. Alterar pelo backend o título de um mandato com acesso para >200 também impede novos aceites. Título de mandato alterado ainda deixa mandate_title copiado nos vínculos preexistentes sem sync desse campo.

**Sugestão:** decidir tamanho canônico (ex.: 200), validar antes da criação e tratar registros anteriores sem truncar silenciosamente; ou ampliar com migração e testar todas as superfícies. Definir se mandate_title deve acompanhar a revisão ou ser snapshot histórico, com UI coerente. Testar 200/201/300 e renomear mandato com integrante aceito.

### CICLO-07 — Baixa/média — datas do dispositivo vs. data autorizativa do servidor

**Evidência:** consultation_state.dart.txt 91/99/140 e device_auth_methods 61–68 usam DateTime.now() do equipamento e enviam a data; SQL calcula today em America/Fortaleza. cipa_mandates_v1 permite status ativo com início futuro, mas endMandate recusa localmente today anterior ao início.

**Entrada → resultado errado:** notebook em fuso diferente na virada da meia-noite ou relógio atrasado, ou mandato ativo cadastrado com início amanhã. Botão Encerrar mandato é oferecido; o método pode recusar localmente ou gravar data diferente da data operacional. Ainda pode bloquear a criação de novo mandato ativo no estabelecimento. O sync encerra acesso com base no servidor, mas o histórico de data da UI pode divergir.

**Sugestão:** utilizar data canônica do servidor no comando de encerramento, exibir data efetiva; tratar explicitamente mandato ativo futuro (cancelar transição sem data inválida). Testes com dois fusos, relógio divergente e início futuro.

### CICLO-08 — Baixa — status e recuperação após interrupção

**Evidência:** consultation_state.dart.txt 38–48, 78–81, 99–104: escrita e nova leitura na mesma tentativa UI; se só a leitura falhar, emissão/encerramento pode ter ocorrido, mas a tela alerta que não foi confirmado. O backend list devolve pendentes/aceitos e access calcula datas do vínculo (119–121), não consulta status do mandato/empresa; quando o encerramento hoje inativa um vínculo iniciado hoje, aparece revoked (mesma legenda do desligamento individual).

**Entrada → resultado errado:** PUT/POST retorna sucesso, rede cai na leitura seguinte. Mensagem de resultado incerto aparece apesar de mutação confirmada. Integrante revogado pode permanecer na lista antiga; novo clique recebe 409. Mandato encerrado no dia de início pode aparecer como acesso encerrado individualmente; é discrepância de apresentação, não nova concessão.

**Sugestão:** separar confirmação da mutação e erro de atualização de lista (refazer lista apenas), preservar geração de sessão; distinguir causa/status por contrato, com estado do mandato/empresa quando aplicável. Testar perda de resposta de escrita vs. falha apenas no GET; não repetir automaticamente mutação incerta.

## Aceite prioritário

1. CICLO-01, 02, 04: testes reais com duas conexões e produção bloqueada até decisão/correção. CICLO-02 corrige a alegação de equivalência, não exige alteração da proteção já presente.
2. CICLO-03, 05, 06: adicionar regressões ao fluxo completo antes de abrir cadastros reais.
3. Confirmar política de reativar alguém revogado no mesmo mandato (hoje é terminal naquele mandato; recondução em outro funciona). Testar encerramento com JWT mantido: dashboard, leitura de PDF/foto, envio/assinatura após commit. Requisição já iniciada antes da revogação não é necessariamente cancelada; definir a semântica esperada e testar corrida com ação de escrita.
4. Retorno da função não restaura datas/links que já mudaram; deve manter o acesso fechado e dados históricos intactos; o retorno operacional precisa incluir flags e bloqueio de escritas.

A documentação registra hipóteses testáveis e achados comprovados por leitura do código/metadados. Nenhuma correção de código da Minha CIPA foi aplicada; Claude decide e testa isoladamente.
