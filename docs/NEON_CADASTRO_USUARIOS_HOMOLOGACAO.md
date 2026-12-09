# Cadastro de usuários — preparação no Neon

O arquivo 089 prepara técnicos e clientes novos para ativação separada, com empresas explícitas e conta previamente verificada pelo provedor. O usuário fica inativo mesmo com o vínculo preparado. Não cria senha, não altera contas existentes, não concede administração global, não modifica CIPA e não reativa cadastros antigos. Repetição só aceita cadastro idêntico ainda inativo. A função ainda não tem permissão para a API e não está ligada à tela original.

## Homologação necessária antes da exposição

- Confirmar conta do provedor e escopo da função, negar acesso público e API.
- Rejeitar sessão sem administração global, usuário não verificado, empresa arquivada, duplicidade e tentativa de elevar perfil.
- Confirmar cadastro sintético isolado, repetição idêntica, conflito de vínculo, ausência de acesso até ativação e revogação.
- Integrar fluxo de cadastro do provedor à tela original e ativação explícita; não armazenar senha na base SST.
- Testar técnico, cliente e membro CIPA separadamente. Nenhuma conta operacional criada por esta alteração.
