# Acesso ADM/técnico — candidato de homologação
- Nova entrada /api/v1/cipa/staff/companies/{company}/... separada das rotas de integrante; reaproveita router e funções SQL existentes.
- Fechada por padrão, restrita à origem/branch Neon e empresa/mandato QA; escrita com flag independente, sem ativação nesta entrega. Leituras de integrantes, reuniões, presença, atas, ações, vistorias, recomendações e fotos conforme IDs QA configurados. Acesso à votação individual não incluído.
- Verificação JWT antes de abrir banco e autorização staff via cipa_staff_overview_v1 na mesma transação de cada operação. O SQL continua verificando empresa, revisão e permissões.
- Não criar contas, alterar vínculos de produção, efetuar deploy nem modificar IA, Apps Script ou painel.
- Pendente: conexão da tela original administrativa/técnica com autenticação Neon, mapeamento de IDs legados para UUIDs e testes reais dos perfis, incluindo permissões específicas. A rota está apenas preparada no código, sem configuração ou liberação.
