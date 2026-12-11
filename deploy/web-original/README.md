# Auditar SST original — homologação Web

**Estado em 11/12/2026: publicado para homologação; paridade operacional não comprovada.**

- Endereço: https://auditar-sst-web.vercel.app
- Projeto Vercel exclusivo: auditar-sst-web (prj_7rceUWsSN44YTaUgv1vWjBTeBkRA).
- Implantação: dpl_E5GfZ69eVLDjBX3uqeekDSqo97az (READY).
- Commit original compilado: 648045d3dc0e28e671b58b94d796caa1407e90d2.
- Branch de distribuição estática: release/sst-web-homologacao-648045d.
- Commit estático: 1206c475125407d34cf62c3bc65ffdbe4b9d5fd2.
- Não modificar o projeto auditar-sst (Painel do Cliente), Apps Script ou IAs. A interface deriva da montagem Windows original, não de um aplicativo alternativo.

## Evidências

| Execução GitHub | Resultado e limite |
|---|---|
| 48520055645 | SQLite Web 1.3.2 passou no laboratório; 1.0.0 reproduziu falha. |
| 48592125794 | Montagem original, login visível e SQLite sintético passaram no Chrome isolado. |
| 48793541300 | Pacote sem diagnóstico sintético: 44 arquivos, manifesto SHA-256, login visível e exportação aprovados. |
| 48793916720 | Transferência do pacote exato para branch estática aprovada. |
| 48794467417 | Cinco arquivos essenciais online com SHA-256 idêntico ao manifesto, GET de sessão anônima HTTP 401, Chrome no domínio real com tela original e sem gravações. |
| 48794849405 | Testes com respostas de API simuladas para ADM e técnico iniciados; resultado ainda não confirmado nesta revisão. |

## Roteiro de homologação real

Usar contas individuais autorizadas e empresas de homologação, sem importar registros antigos. Não incluir senhas, tokens, fotografias de clientes ou dados pessoais nas evidências. Registrar resultado por etapa, dispositivo, data e código de erro sanitizado.

| Passo | Perfil | Critério de aceite |
|---|---|---|
| 1. Abrir o domínio em janela privativa | Ambos | Tela original, sem erro de inicialização. |
| 2. Entrar com e-mail completo e senha | ADM | Home original, papel ADM e escopo autorizado. |
| 3. Conferir empresas e menu de usuários | ADM | Lista correspondente aos vínculos; nenhuma operação de escrita nesta fase. |
| 4. Sair e entrar com outra conta | Técnico | Home original, apenas empresas permitidas, sem menus administrativos indevidos. |
| 5. Abrir biblioteca e pesquisar um modelo | Ambos | Conteúdo disponível e retorno à home sem travar. |
| 6. Abrir Ronda, Vistoria, DDS e Treinamentos | Ambos | Telas carregam sem exceções de API nativa; não salvar registros reais. |
| 7. Alternar novamente contas | Ambos | Nenhum dado da conta anterior aparece. |
| 8. Testar persistência de rascunho e sincronização | Técnico | Somente em empresa de teste autorizada; confirmar fila, recuperação e isolamento. |
| 9. Testar foto, PDF e assinatura | Ambos | Somente dados fictícios e empresa autorizada; validar integridade e permissões. |

A autenticação real depende das contas existentes. Não criar, resetar ou coletar credenciais sem autorização específica. A rejeição HTTP 401 de sessão anônima não prova autenticação real nem isolamento entre contas. Testes simulados não substituem essa homologação.

## Reproduzir compilação candidata

A partir do app original montado e adaptado para Web:
```sh
flutter build web --no-pub --dart-define=SST_NEON_PILOT=false --dart-define=SST_NEON_ORIGINAL_QA=true --dart-define=SST_NEON_ORIGIN=https://auditar-sst-web.vercel.app --dart-define=SST_NEON_EPOCH=sst-homologacao-20261208-v1
```

Manter flags de gravação não homologadas desabilitados. O transporte Web exige HTTPS e igualdade entre origem compilada e página. Usar apenas o pacote aprovado, sem source maps, com manifesto verificado e projeto de destino conferido. Nunca distribuir os artefatos de diagnóstico ou UNVERIFIED. O inventário de chamadas File, Directory e Platform contém pontos de auditoria, não uma lista de defeitos confirmados. Não declarar paridade por mera existência de telas.
