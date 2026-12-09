# Auditar SST original — publicação Web de homologação

Projeto Vercel isolado: auditar-sst-web (prj_7rceUWsSN44YTaUgv1vWjBTeBkRA).
Não vincular nem modificar o projeto auditar-sst (Painel do Cliente).
O código é montado pelo mesmo fluxo Windows, sem criar outra interface.

## Bloqueios de publicação
- A execução 48391279639 deve comprovar a montagem, o login original visível no Chrome e a transação/reabertura do SQLite sintético.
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
