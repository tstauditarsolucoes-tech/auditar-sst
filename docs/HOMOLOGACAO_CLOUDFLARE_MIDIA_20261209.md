# Cloudflare R2 — evidência 09/12/2026
Branch exclusiva feature/sst-cloudflare-midia, base 683b6b5f2ffadef4ce02baf1c5d8304bbbe7d300.

## Prova real
A API Cloudflare confirmou bucket privado auditar-sst-homologacao, binding SST_MEDIA, workers.dev desativado, preview desativado e expiração anterior vencida. Foi renovada a janela QA por cinco minutos e ativada apenas a rota temporária. GET /api/qa/r2-binding retornou HTTP 200 e {"ok":true,"syntheticOnly":true,"r2Binding":true,"immutable":true,"integrity":true}. GET /, /api/qa/r2-binding?key=other e /api/v1/device/session retornaram 404. Após teste, workers.dev e previews novamente desativados e confirmados pela API. O objeto fixo é sintético; não foram transferidos dados de empresas. Não abrir o bucket ao público. O Worker implantado estava em revisão anterior do adaptador; esta prova valida somente infraestrutura e objeto sintético.

## Alterações propostas
Assinaturas PNG/JPEG de inspeções novas, recuperação interna por recibo R2 confirmado e dupla autorização, verificação de escopo, SHA-256, tamanho e MIME. Migração 091a é aditiva e preserva os bytes Neon e o bloqueio de EXECUTE; quotas R2 limitadas a 512 MiB totais e 30 MiB por empresa, serializadas. Sonda passa a negar vencimento inválido. Testes de regressão Node na branch exclusiva.

## Pendências / limites
Aplicar 091a somente no banco isolado, com testes de papéis, quotas concorrentes e transações revertidas; não liberar EXECUTE antes disso. Integrar o serviço de recuperação aos endpoints originais com JWT e política por registro; não publicar rotas nesta branch sem homologação. Validar ponta a ponta Android, Windows e Web com novos arquivos e falhas de conexão, inclusive Ronda e recuperação de relatórios externos. Outros formatos documentais além de PDF exigem confirmação do contrato original. Não alterar IA, Apps Script, Painel Cliente ou produção.

## Validação adicional
GitHub Actions: 22/22 testes passaram no commit 5a97ee557f6a6061944c380ac2786cf75e722c78, após corrigir sintaxe da primeira tentativa. Migração 091a aplicada exclusivamente à branch Neon `sst-cloudflare-midia-qa-20261209` (br-still-shape-bekdrile); teste `qa_r2_signature_receipts_rollback_v1.sql` passou com recibos sintéticos revertidos; EXECUTE segue bloqueado. A rota binária original ganha uma opção QA de R2 restrita a empresa nova explicitamente configurada. PUT só confirma depois do R2; falha mantém original Neon e retorna 503 para retry. GET usa recibo autorizado e fallback ao Neon original. Ronda, mídia externa, CIPA e produção não são alteradas por essa opção. Ainda exige teste com JWT real, binding Hyperdrive de QA e grant restrito em branch isolada.

## Resultado final desta rodada
- Commit de integração da rota original: 0edb9fe8ae219827cb7336c8a23ce59ca0dcd123.
- Sonda ampliada: 05a38860b9b7b496a56cb79fa61f9cd65aea2030. GitHub Actions 48392602567: 28 testes, 28 aprovados, zero falhas.
- Worker QA atualizado diretamente com os cinco módulos desse commit; versão Cloudflare feaed763-8869-4946-a763-8a6adb41ae3c, deployment a066b879-1e80-4e1a-8323-602a58d433c7. Após propagação, HTTP 200 confirmou gravação e leitura verificadas de PDF mínimo, fotografia PNG e assinatura PNG sintéticos, com bloqueio de sobrescrita. Três rotas fora do diagnóstico retornaram 404. workers.dev e previews desativados ao final e confirmados pela API. Nenhum arquivo real foi transferido. A sonda permanece com janela de expiração fechada, não é a API de produção.
- Neon isolado: migração 091a executada; fixtures de assinatura, empresa, quota e recibos revertidas; contagens verificadas: recibos=0, empresas sintéticas=0; EXECUTE do papel API continua revogado. Branch de teste preservada, sem alteração do banco compartilhado.
- Pendências reais: testar a rota completa com JWT real e Hyperdrive restrito de homologação, autorizar EXECUTE em ambiente isolado para teste de ponta a ponta, integrar Ronda Expressa e recuperação de evidências/relatórios externos, validar demais formatos originais e clientes Android/Windows/Web. Nenhuma publicação de produção ou merge na integração; Apps Script, IAs e Painel Cliente preservados.
