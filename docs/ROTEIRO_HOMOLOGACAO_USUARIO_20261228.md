# Roteiro de homologação para o usuário (28/12/2026)

Tudo aqui é **homologação**: endereço `https://auditar-sst-qa.fly.dev`, banco e arquivos de
teste. A produção e os aplicativos instalados hoje não mudam. Use as empresas
**QA FICTÍCIA A/B** e e-mails seus. Não use dados de clientes reais.

## Onde baixar (GitHub, logado; os arquivos ficam 14 dias)

| O quê | Onde |
|---|---|
| Android do técnico (Fly QA) | execução **52430011414** (ou 52370019314, sem a gestão da Minha CIPA): `android-flyqa-release-assinado` |
| Windows do técnico (Fly QA) | mesma execução: `windows-flyqa-release-completo`. Descompacte e abra `auditar_sst.exe` |
| Minha CIPA (Android do integrante) | execução **52425515385**: `android-minha-cipa-flyqa-assinado` |

As páginas ficam em `github.com/tstauditarsolucoes-tech/auditar-sst/actions/runs/<número>`;
os arquivos estão no fim da página. Os apps de homologação instalam ao lado dos atuais e
não os substituem.

## 1. Entrada por perfil

- **Técnico**: Web, Android e Windows. Entrar e ver as empresas liberadas.
- **ADM**: Web (Central ADM). Entrar e ver usuários e empresas.
- **Cliente**: `/cliente` (Painel do Cliente). Ver só a própria empresa.
- **Integrante da CIPA**: `/minha-cipa` ou o app Minha CIPA. Ver só a CIPA da própria empresa.

## 2. Documentos técnicos entre aparelhos

1. No aparelho A, abra Central de Relatórios SST → empresa → Documentos de risco. Comece
   uma APR e saia.
2. No aparelho B, com o mesmo técnico, abra a mesma tela: o rascunho continua.
3. No aparelho A, faça um NR-12 com foto e assinatura e arquive.
4. Em uns 5 segundos o documento aparece no histórico do aparelho B, com a foto e a
   assinatura.

## 3. Publicação automática

- Finalize uma vistoria com a opção de publicar marcada.
- Ela aparece no Painel do Cliente da empresa.
- Rascunhos e vistorias com conflito não são publicados.

## 4. Convite de cliente

1. Na Central ADM → clientes, convide um e-mail seu para a QA FICTÍCIA A.
2. Em `/primeiro-acesso`, envie o código, confirme, peça o código da senha e crie a senha.
3. Entre em `/cliente` com o e-mail e a senha.

## 5. Minha CIPA

1. **Técnico**:
   - cadastre um trabalhador na QA FICTÍCIA A e sincronize;
   - abra CIPA → ícone de nuvem (**Consultar Minha CIPA**) → Consultar mandatos;
   - use o mandato de teste ou **Novo mandato**, e selecione-o.
2. Em **Integrantes** → **Convidar integrante**:
   - escolha o trabalhador;
   - informe um e-mail seu que ainda não tenha conta no sistema;
   - escolha a função;
   - marque a conferência e registre.
3. **Integrante**:
   - no app Minha CIPA, toque em **Primeiro acesso** (ou abra
     `/minha-cipa/primeiro-acesso`);
   - confirme o código e crie a senha;
   - volte e entre com o e-mail e a senha.
4. **Técnico**:
   - agende uma reunião e designe o integrante;
   - o integrante confirma a realização, a presença e a ata.

Anote o que não funcionar: tela, perfil, aparelho e horário. Esses dados bastam para
achar o problema no servidor.
