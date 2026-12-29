# Ensaio da produção numa cópia descartável (29/12/2026)

Autorizado pelo Luan ("Pode sim"): copiar o banco de produção no Neon, aplicar as 20 migrações, conferir e apagar a cópia. A produção não foi alterada.

## Como foi feito

1. Ramo descartável `br-odd-star-be0fevfn` ("ensaio-producao-20261229"), criado a partir da produção `br-solitary-poetry-be269aeb` (LSN `0/2C7A740`, PostgreSQL 18).
2. Senha do dono trocada **só no ramo descartável**, para que nenhuma credencial da produção saísse do Neon.
3. As migrações rodaram a partir da máquina da homologação, que alcança o Neon, por `tools/preproducao_v1/ensaio.mjs`. Os arquivos vieram do GitHub no commit fixo `0951018565c92918172ebe0757e312e9f74530d1`. O endereço do ramo foi lido uma vez de um arquivo privado e apagado na hora.
4. Ramo apagado no fim; arquivos temporários removidos da máquina.

## Resultado

| Etapa | Resultado |
|---|---|
| Ida: 20 migrações na ordem do plano (com `20261229-r2-primary-companies.sql` na posição do R2) | 20/20 OK, cerca de 2 segundos no total, nenhuma guarda recusou |
| Verificador de pré-produção depois da ida | 50/50 OK |
| Contagem fixa do esquema que o servidor confere | 91 tabelas e 151 funções: prontidão "ready" |
| R2 por empresa na cópia | lista vazia e total de 512 MiB: nada muda até o passo 4.1 |
| Volta: 18 retornos em ordem inversa (seção 2.2 do plano) | 18/18 OK |
| Comparação com a produção depois da volta | funções e políticas idênticas (impressão `f9e33fb7…`, 151 funções); ficam, de propósito, as quatro tabelas vazias da diretoria e do manual do grupo, cujos retornos preservam histórico |
| Ida de novo, depois da volta | 20/20 OK, verificador 50/50, contagem "ready" |
| Produção depois do ensaio (somente leitura) | mesma impressão das funções, 223 relações, 0 empresas |

## O que isso garante e o que não

- Garante: a ordem das migrações, as guardas e os retornos funcionam sobre o banco real da produção, e o servidor fica pronto depois delas.
- Não testa: servidor e apps de produção, dados reais (o banco está vazio) e a troca de chaves no Fly. Isso fica para a passagem autorizada.
