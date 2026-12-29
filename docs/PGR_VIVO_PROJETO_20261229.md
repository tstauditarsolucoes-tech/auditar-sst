# PGR vivo no Auditar SST: projeto

Projeto do Luan, recebido em 29/12/2026 (PDF "PGR vivo no Auditar SST: projeto", 5 páginas). Transcrito aqui para ficar junto da documentação. A programação só começa quando a homologação atual terminar, em branch separada e só no ambiente de homologação.

## O que é e por quê

O app passa a acompanhar se o PGR está sendo cumprido, em vez de só guardar e consultar o PDF. Na maioria das empresas o plano de ação do PGR não sai do papel, porque ninguém tem nome, prazo nem cobrança.

O projeto dá certo se:

- o técnico descobrir falhas do PGR antes de entregar;
- as ações forem concluídas com foto ou documento;
- nada precisar ser digitado duas vezes.

Ficam fora: exames, ASO, PCMSO e eSocial, que continuam no eSO. O PGR oficial também continua no eSO; o app acompanha a execução.

## Como vai ser usado

1. **Subir o PGR na empresa.** O app reconhece o modelo do eSO e separa cargos, riscos com nível, medidas e plano de ação.
2. **Conferir.** O app mostra o que está faltando ou solto.
3. **Ajustar.** O técnico edita, divide, junta, cria ou descarta ações. Responsável e prazo podem ser aplicados a várias de uma vez.
4. **Publicar.** Só então o cliente vê as ações no plano que já usa, com a etiqueta PGR.
5. **Conferir na visita.** Ao escolher o setor, aparecem as ações pendentes e os riscos mais graves dali.
6. **Cobrar.** Um botão abre o WhatsApp com a lista de pendências pronta; o técnico confere e envia.

Tela de conferência (exemplo):

```
PGR Blocos Livramento        vigência 07/2026 a 07/2028
2 riscos Intoleráveis sem ação          [Ver]
5 ações sem responsável                 [Ver]
2 ações sem prazo                       [Ver]
2 ações com várias tarefas juntas       [Ver]
[Ajustar plano]  [Publicar no painel]
```

Risco sem ação (exemplo):

```
Atropelamento · Operador de Trator Agrícola · Intolerável
Medidas do PGR: limite de 10 km/h, placas, sinalização
Página 126
[Criar ação]  [Já está coberto]
```

Pendência na visita (exemplo):

```
Instalar placas de velocidade no pátio · PGR · atrasada
Responsável: (nome)   Prazo: (data)
[Feito + foto]  [Em andamento]  [Não feito]
```

## Regras

### Leitura

- O que não estiver no PGR fica em branco e marcado. O app nunca inventa prazo, responsável ou risco.
- Cada item guarda a página e o texto original ao lado da edição.
- Se a leitura falhar em alguma parte, o app avisa quais páginas conferir.

### Conferência

- Risco Intolerável ou Substancial precisa de uma ação ligada a ele ou da marca "já está coberto", com o motivo.
- A IA pode sugerir a ligação entre risco e ação. Quem confirma é o técnico.
- Uma ação só pode ser publicada com responsável e prazo. As outras ficam como rascunho.

### Andamento

- O cliente envia a evidência e o técnico valida, como já funciona hoje.
- Ação que se repete, como inspeção de extintores, gera uma pendência por período.
- Depois de ligada pelo técnico, a ação recebe baixa automática do treinamento ou da inspeção de extintor lançada no app.
- "Não feito" só vira NC se o técnico escolher.
- Ação do PGR não entra na contagem de NC do cliente.

### Versões e acesso

- Em PGR revisado, aparece só o que é novo, mudou ou saiu. O andamento já registrado não se perde.
- Ação criada no app fica marcada "atualizar no eSO" até o técnico confirmar.
- Técnico com acesso à empresa e administrador editam e publicam. O cliente só responde.
- A baixa na visita funciona sem internet. Ler e publicar o PGR exigem conexão.

## O que já existe e o que muda

O painel já resolve boa parte da cobrança; a leitura do PGR é o que mais muda.

| Parte | Hoje | Mudança |
|---|---|---|
| Leitura do PGR | A IA extrai cargos, riscos e treinamentos, até 8 riscos por cargo | Ler também nível, medidas e plano de ação, sem esse limite |
| Conferência | Compara os cargos do PGR com o cadastro | Cruzar risco com ação e apontar falhas |
| Plano do painel | Toda ação nasce de NC em vistoria publicada | Aceitar ação com origem PGR |
| Resposta do cliente | Foto, andamento e pedido de prazo | Reaproveitar |
| Visita | O PGR serve como guia de consulta | Mostrar pendências e dar baixa |
| Treinamentos e extintores | Módulos próprios | Ligar à ação do PGR |
| WhatsApp | A incluir | Botão com mensagem pronta |

## Caminhos avaliados

A proposta é ler o PGR do eSO por regra e deixar a IA para os outros modelos.

| Caminho | A favor | Contra | Decisão |
|---|---|---|---|
| Regra para o eSO, IA para o resto | Rápido, sem custo de IA no eSO, não inventa | Precisa de ajuste se o eSO mudar o modelo | Proposto |
| Só IA | Um caminho para qualquer PGR | Pode cortar documento longo; tem custo e exige mais conferência | Descartado |
| Vistoria fictícia para levar o plano ao painel | Menos mudança no banco | Suja o histórico e os indicadores de NC | Descartado |

## Entregas

Cada entrega já serve sozinha.

1. **Leitura e conferência.** Só o técnico vê; o painel do cliente não muda.
2. **Plano no painel.** Edição, publicação e ações que se repetem.
3. **Visita.** Pendências por setor, baixa com foto e ligação com treinamentos e extintores.
4. **Cobrança.** Botão do WhatsApp e relatório do que foi cumprido.

Depois da entrega 3, teste de 60 dias com um cliente real. A medida é quantas ações foram concluídas com evidência.

## Teste da leitura

O PGR da Blocos Livramento, de 159 páginas, é o primeiro caso de teste. A leitura precisa chegar a estes números:

| Item | Esperado |
|---|---|
| Cargos com riscos | 29 |
| Riscos com nível | 214 |
| Intoleráveis | 2 |
| Substanciais | 8 |
| Ações no cronograma | 15 |
| Ações sem responsável | 5 |
| Ações sem prazo | 2 |

Os totais de riscos vieram de uma leitura automática de teste. As 15 ações e os 2 riscos Intoleráveis foram conferidos nas páginas.

## O que confirmar

- Exigir ação só para Intolerável e Substancial, ou também para Moderado? Neste PGR, os Moderados são 91.
- Responsável e prazo devem mesmo ser obrigatórios para publicar?
- Qualquer técnico da empresa pode publicar, ou só o administrador?
- Quais outros dois ou três PGRs do eSO, de empresas diferentes, podem servir de teste?

## Decisões do Luan (29/12/2026)

- Ação ligada (ou a marca "já está coberto", com o motivo) é exigida só para risco **Intolerável e Substancial**. Moderado aparece como aviso, sem bloquear a publicação.
- **Responsável e prazo são obrigatórios** para publicar uma ação no painel do cliente. Sem eles, a ação fica como rascunho.
- **Técnico com acesso à empresa e administrador** publicam o plano do PGR no painel. O cliente só responde.

## Pendente para começar a entrega 1

- PDF do PGR da Blocos Livramento (caso de teste).
- Dois ou três PGRs do eSO de outras empresas.
- Fim da homologação atual.

Ponto de partida no código atual: a leitura de hoje fica em `lib/services/pgr_service.dart` do app (envio do PDF e análise pela IA no servidor).
