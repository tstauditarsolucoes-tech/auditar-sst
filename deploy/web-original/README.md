# Auditar SST original — publicação Web de homologação

Projeto Vercel isolado: auditar-sst-web (prj_7rceUWsSN44YTaUgv1vWjBTeBkRA).
Não vincular nem modificar o projeto auditar-sst (Painel do Cliente).
O código é montado pelo mesmo fluxo Windows, sem criar outra interface.

## Bloqueios de publicação
- A execução 48391279639 falhou na adaptação da tela Usuários antes da compilação Web. A correção cae6cc7 restringe a adaptação à classe principal da tela. Os testes rápidos da execução 48434306344 foram aprovados; a montagem integral corrigida 48434273684 deve comprovar o login original visível no Chrome e a transação/reabertura do SQLite sintético.
- O transporte Web original exige HTTPS e igualdade entre a origem configurada e a página. Um artefato compilado com o domínio Neon não permite login no domínio Vercel.
- Após aprovação diagnóstica, gerar **novo artefato de homologação** do mesmo código montado, com SST_NEON_ORIGIN=https://auditar-sst-web.vercel.app e sem SST_WEB_SQLITE_SMOKE. Confirmar que a rota /api/v1/ funciona como proxy de mesma origem, sem cache de respostas privadas ou redirecionamento de autenticação.
- Não habilitar gravações de produção nem importar dados legados. Validar contas de homologação ADM/técnico, permissões, biblioteca, menus e persistência antes de declarar paridade.
- O template vercel.json desta pasta deve ser copiado para a raiz do artefato build/web, não para a raiz do repositório nem do Painel do Cliente.
- Confirmar destino pelo ID do projeto; não conectar automaticamente o GitHub à Vercel enquanto o fluxo original depende da montagem Windows.
- A publicação deve usar artefato aprovado, credenciais do ambiente protegido e destino exclusivo. Não guardar credenciais no repositório. Nenhum deploy foi feito nesta etapa.

## Comando de compilação do candidato de homologação
A partir do app original já montado e adaptado para Web (não da raiz):
```sh
flutter build web --no-pub --dart-define=SST_NEON_PILOT=false --dart-define=SST_NEON_ORIGINAL_QA=true --dart-define=SST_NEON_ORIGIN=https://auditar-sst-web.vercel.app --dart-define=SST_NEON_EPOCH=sst-homologacao-20261208-v1
```
Os flags de gravação permanecem desabilitados até a aprovação de sync e persistência por conta. O diagnóstico isolado é insuficiente para comprovar a autenticação real.

## Evidências e limites de homologação — 09/12/2026
- O domínio `auditar-sst-web.vercel.app` está vinculado e verificado na Vercel para o ID do projeto exclusivo acima. Verificação do domínio não equivale à publicação de um aplicativo.
- O inventário da montagem anterior identificou 83 arquivos de telas originais, 183 chamadas File, 64 Platform e 23 Directory. São pontos de auditoria, não 270 defeitos confirmados; as chamadas protegidas ou incompatíveis com Web precisam ser distinguidas.
- O teste Chrome atual verifica montagem visual, login visível, transação SQLite sintética e ausência de gravações durante a inicialização; não comprova sessão autenticada, acesso ADM, acesso técnico nem isolamento do banco real por usuário.
- Antes de publicar, validar no aplicativo montado: autenticação HTTPS de mesma origem; abertura do banco individual após login; alternância de perfis sem vazamento de dados; menus e biblioteca; anexos, relatórios e funções dependentes de APIs nativas. Não tratar a existência de arquivos de telas como paridade funcional.

## Evidência e entrega controlada
- Domínio auditar-sst-web.vercel.app verificado no projeto Vercel exclusivo; sem implantação na última consulta.
- O fluxo 48786049937 gera o artefato `web-original-vercel-QA-CANDIDATE` somente após aprovação da execução diagnóstica, empacotamento com manifesto SHA-256 e teste do candidato sem probe sintético. Não utilizar `web-original-candidate-UNVERIFIED` nem o artefato `web-neon-QA-COMPILE-ONLY-NAO-PUBLICAR` para hospedagem.
- Conferir o manifesto do artefato `web-original-vercel-QA-evidence`, o commit e o projeto antes de qualquer implantação. Não encaminhar credenciais para o GitHub ou para o navegador. Não usar domínio do Painel do Cliente.
- Após a implantação controlada, confirmar HTTPS, rota de API sem cache, tela de login, sessão individual ADM e técnico, empresas autorizadas, isolamento local, biblioteca e menus. Sem evidência real de acesso não declarar homologação completa.
