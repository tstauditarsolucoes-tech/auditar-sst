# Auditar SST Web original no servidor único — candidato
Branch separada: feature/sst-web-fly-20261222, derivada da publicação do servidor
9ceceb55676537b067cc22b578ff0584d9c89626. Não substitui o site Web existente
nem a publicação Fly. Nenhum dado antigo será migrado.
 
A montagem reutiliza o job Windows original (v3.30.129), com os patches
de entrada e SQLite Web já existentes. Não gera EXE nem APK. O pipeline
executa a suíte original, a configuração de ambiente, o diagnóstico SQLite
em Chrome e a abertura do candidato sem rede real. O candidato, artefato
privado e ainda não operacional, é compilado explicitamente para
https://auditar-sst-prod.fly.dev com época sst-producao-limpa-20261222.
A central antiga permanece desativada nessa compilação. Gravação e
recebimento da vistoria são opt-ins explícitos do candidato; fotos,
assinaturas, relatórios, Ronda, CIPA e IA ainda exigem validação de paridade
e das rotas reais. A atualização de configuração não modifica o app instalado.
 
Antes de publicar: comprovar login e home ADM/técnico com API simulada
e/ou banco isolado, abertura e gravação sintética de vistoria/checklist,
reinício, sincronização e isolamento entre empresas. O antigo teste de
navegação 48794849405 falhou no login simulado (authentication_required);
não considerar a tela de login prova de paridade. Conferir também se o
bundle inicializa sem requisições legadas e não intercepta /api ou /cliente.
 
A futura raiz / servirá o Flutter aprovado; /cliente e /primeiro-acesso
continuam independentes, usando o mesmo servidor. Não publicar o pacote
UNVERIFIED, não recompilar a partir do JS minificado, não apontar os
dispositivos existentes para o banco limpo antes da validação.
