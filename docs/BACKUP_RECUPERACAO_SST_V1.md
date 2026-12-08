# Backup e recuperação — Auditar SST

## Estado atual

Neon de homologação: PostgreSQL 18; 75 tabelas no schema auditar_sst com RLS. A conta exclusiva auditar_sst_backup ainda não existe. Não há confirmação de destino externo privado nem chave pública age do custodiante. O backup automático de dados reais permanece desabilitado.

## Procedimento proposto (homologação antes de produção)

1. Definir um custodiante autorizado para a chave privada age. Gerar e guardar a chave fora do servidor e fora do GitHub; copiar somente a chave pública para a configuração de backup.
2. Provisionar o papel exclusivo de backup com leitura de todos os dados necessários ao dump. Validar RLS, privilégios futuros, proteção da credencial e limites de conexão; não reutilizar a conta API nem a conta de proprietário.
3. Configurar libpq service e pgpass privados, TLS verify-full, destino fora da árvore pública e capacidade suficiente. O script atual confere o host exclusivo de homologação. Não mudar esse host para produção sem homologação e revisão.
4. Executar tools/backup_sst_server_v1.py manualmente com as variáveis SST_BACKUP_ENABLED, SST_ENVIRONMENT, SST_BACKUP_PGSERVICE, SST_BACKUP_DB_HOST, SST_BACKUP_DB_ROLE, SST_BACKUP_AGE_RECIPIENT, SST_BACKUP_DIR, PGSERVICEFILE e PGPASSFILE. Nunca imprimir credenciais. Verificar o SHA-256 do arquivo cifrado.
5. Restaurar apenas em banco vazio e isolado, usando versão compatível de PostgreSQL. Conferir contagens, hashes de fotografias e PDFs, funções, políticas, relacionamentos, autenticação e relatórios. Não substituir o banco ativo.
6. Após aprovação, usar timer diário com conta de serviço dedicada, às 02h00 America/Fortaleza, sem sobreposição e com alerta de falha. A janela e a retenção (proposta: 7 diários e 4 semanais) precisam ser validadas conforme espaço e contrato. Não habilitar exclusão automática agora.

O novo teste tools/test_sst_backup_restore_roundtrip_v1.sh cria PostgreSQL 18 descartável sem rede, gera dados fictícios e chave temporária, usa pg_dump, age e pg_restore reais, compara conteúdo e RLS e rejeita arquivo truncado. Não acessa Neon e não publica artefatos. Não equivale à restauração de um backup real.

## Escopo complementar

O dump do schema não substitui backup dos arquivos de armazenamento de objetos, configurações de identidade, código, segredos (cofre separado) nem dos rascunhos offline dos instaláveis. Inventariar objetos e gerar manifesto com hash, copiar de modo privado e conferir restauração conjunta. Preservar dados locais e Apps Script até a validação completa.
