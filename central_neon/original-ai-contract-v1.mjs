// Original Auditar SST AI instructions and response schemas, extracted unchanged
// from source_overrides/Auditar_SST_v1_5_dashboard/painel_web_google_apps_script/Code.gs, Git blob 454d9e5fdaae48b129ea8c042b896060ad0eab19.
// This baseline is NOT proof of parity with the current assembled app.
// No network, credentials or deployment side effects in this module.
function aiSafetyInstructions_() {
  return [
    'Você auxilia um Técnico de Segurança do Trabalho brasileiro durante vistorias.',
    'Responda sempre em português do Brasil, com linguagem técnica clara e objetiva.',
    'A análise é um rascunho de apoio e nunca substitui inspeção presencial, medição, laudo, responsável legal ou decisão do técnico.',
    'Use somente os dados e evidências recebidos. Não invente medidas, materiais, proteções, atividades, agentes, pessoas ou fatos que não estejam visíveis ou informados.',
    'Quando algo não puder ser confirmado pela foto, registre isso em checksRequired ou nas limitações previstas para o tipo de análise.',
    'Não declare conformidade legal definitiva. Cite NRs apenas como referências prováveis a conferir na versão vigente.',
    'Priorize risco grave e iminente, necessidade de interrupção segura e isolamento quando a evidência justificar, sem exagerar.',
    'Nunca inclua CPF, diagnóstico médico ou dado pessoal sensível na resposta.'
  ].join(' ');
}

function aiUserPrompt_(mode, payload) {
  if (mode === 'checklist_photo') {
    return [
      'Analise as fotos e o item do checklist abaixo.',
      'Empresa: ' + String(payload.companyName || 'não informada') + '.',
      'Setor ou área: ' + String(payload.area || 'não informado') + '.',
      'Item: ' + String(payload.question || '') + '.',
      'Categoria: ' + String(payload.category || '') + '.',
      'Referência cadastrada: ' + String(payload.reference || '') + '.',
      'Observação do técnico: ' + String(payload.technicianContext || 'nenhuma') + '.',
      'Gere uma sugestão curta para preencher a não conformidade, o risco identificado, a recomendação, a prioridade e um plano de ação inicial.'
    ].join('\n');
  }
  if (mode === 'safety_observation_photo') {
    return [
      'Analise a foto como apoio ao registro de uma condição insegura ou ato inseguro em SST.',
      'Empresa: ' + String(payload.companyName || 'não informada') + '.',
      'Tipo selecionado pelo técnico: ' + String(payload.observationKind || 'não informado') + '.',
      'Setor: ' + String(payload.sectorName || 'não informado') + '.',
      'Local exato: ' + String(payload.location || 'não informado') + '.',
      'Contexto já informado pelo técnico: ' + String(payload.technicianContext || 'nenhum') + '.',
      'Descreva somente fatos observáveis na imagem ou informados pelo técnico. Não identifique pessoas e não atribua culpa ou intenção.',
      'Sugira título curto, descrição objetiva, risco identificado, possível consequência, ação imediata segura quando aplicável, recomendação ou medida corretiva, prioridade e um plano de tratativa inicial.',
      'Quando a foto não for suficiente para confirmar algo, coloque a dúvida em checksRequired em vez de afirmar.'
    ].join('\n');
  }
  if (mode === 'training_management') {
    const objective = String(payload.objective || 'prioritize');
    const objectiveText = objective === 'groups'
      ? 'Sugira turmas práticas agrupando somente colaboradores que possuem a mesma necessidade de treinamento.'
      : objective === 'plan'
        ? 'Monte uma ordem prática para os próximos treinamentos, considerando urgência, vencimentos, novos colaboradores e possibilidade de agrupamento.'
        : 'Priorize as pendências de treinamento e explique de forma curta o que deve ser tratado primeiro.';
    return [
      'Atue como assistente de gestão de treinamentos em SST.',
      'A matriz de treinamentos recebida é a única fonte para definir quais treinamentos são obrigatórios por cargo. Não invente NR, obrigação, validade ou exigência que não esteja na matriz.',
      'Use apenas colaboradores, IDs, cargos, setores, pendências e treinamentos presentes nos dados recebidos.',
      'Nunca inclua CPF ou qualquer dado médico.',
      objectiveText,
      'Em suggestedGroups, use apenas participantIds que existam nas pendências recebidas e que realmente precisem do treinamento sugerido.',
      'Quando faltar matriz para algum cargo, informe em dataGaps e não conclua que determinado treinamento é obrigatório para esse cargo.',
      'Dados JSON:',
      JSON.stringify(payload.trainingData || {})
    ].join('\n');
  }
  if (mode === 'report_conclusion') {
    return [
      'Prepare observações gerais e uma conclusão profissional para um relatório de vistoria SST.',
      'Não invente achados. Use somente o resumo JSON abaixo.',
      JSON.stringify(payload.inspectionData || {})
    ].join('\n');
  }
  if (mode === 'employee_pdf_import') {
    return [
      'Leia a lista de funcionários deste PDF.',
      'Extraia somente as pessoas que fazem parte da lista atual de empregados.',
      'Para cada pessoa, informe nome completo, cargo ou função e setor quando estiver claramente indicado.',
      'Transcreva o nome e o cargo exatamente como aparecem no documento, sem resumir, corrigir ou trocar a nomenclatura.',
      'Ignore títulos, cabeçalhos, rodapés, assinaturas, responsáveis, totais e textos administrativos.',
      'Não invente pessoas nem complete nomes ou cargos ilegíveis.',
      'Não inclua CPF, matrícula, telefone, endereço, salário, dados médicos ou qualquer outro dado pessoal.'
    ].join('\n');
  }
  if (mode === 'medical_pdf_import') {
    return [
      'Leia este PDF de controle de exames ocupacionais.',
      'Extraia somente nome do trabalhador, cargo quando houver, data do último exame e data do próximo periódico.',
      'Transcreva o nome e o cargo exatamente como aparecem no documento.',
      'Converta datas válidas para AAAA-MM-DD. Use texto vazio quando uma data não estiver claramente informada.',
      'Não invente datas e não calcule vencimentos.',
      'Ignore diagnósticos, resultados clínicos, aptidão, CPF, matrícula, endereço, telefone e demais informações.'
    ].join('\n');
  }
  return [
    'Analise os indicadores agregados da empresa e aponte prioridades práticas para o técnico.',
    'Não invente causas e não inclua pessoas. Dados JSON:',
    JSON.stringify(payload.companyData || {})
  ].join('\n');
}

function aiOutputSchema_(mode) {
  if (mode === 'checklist_photo') {
    return {
        type: 'object',
        properties: {
          description: {type: 'string'},
          risk: {type: 'string'},
          recommendation: {type: 'string'},
          immediateAction: {type: 'string'},
          correctiveAction: {type: 'string'},
          responsibleProfile: {type: 'string'},
          suggestedDeadlineDays: {type: 'integer', minimum: 0, maximum: 365},
          priority: {type: 'string', enum: ['Baixa', 'Média', 'Alta', 'Crítica']},
          likelyReferences: {type: 'array', items: {type: 'string'}},
          checksRequired: {type: 'array', items: {type: 'string'}},
          confidence: {type: 'string', enum: ['Baixa', 'Média', 'Alta']}
        },
        required: ['description', 'risk', 'recommendation', 'immediateAction', 'correctiveAction', 'responsibleProfile', 'suggestedDeadlineDays', 'priority', 'likelyReferences', 'checksRequired', 'confidence']
    };
  }
  if (mode === 'safety_observation_photo') {
    return {
      type: 'object',
      properties: {
        title: {type: 'string'},
        description: {type: 'string'},
        risk: {type: 'string'},
        possibleConsequence: {type: 'string'},
        recommendation: {type: 'string'},
        immediateAction: {type: 'string'},
        correctiveAction: {type: 'string'},
        responsibleProfile: {type: 'string'},
        suggestedDeadlineDays: {type: 'integer', minimum: 0, maximum: 365},
        priority: {type: 'string', enum: ['Baixa', 'Média', 'Alta', 'Crítica']},
        likelyReferences: {type: 'array', items: {type: 'string'}},
        checksRequired: {type: 'array', items: {type: 'string'}},
        confidence: {type: 'string', enum: ['Baixa', 'Média', 'Alta']}
      },
      required: ['title', 'description', 'risk', 'possibleConsequence', 'recommendation', 'immediateAction', 'correctiveAction', 'responsibleProfile', 'suggestedDeadlineDays', 'priority', 'likelyReferences', 'checksRequired', 'confidence']
    };
  }
  if (mode === 'training_management') {
    return {
      type: 'object',
      properties: {
        summary: {type: 'string'},
        priorities: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              title: {type: 'string'},
              detail: {type: 'string'},
              urgency: {type: 'string', enum: ['Baixa', 'Média', 'Alta']}
            },
            required: ['title', 'detail', 'urgency']
          }
        },
        suggestedGroups: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              trainingCode: {type: 'string'},
              trainingTitle: {type: 'string'},
              participantIds: {type: 'array', items: {type: 'string'}},
              reason: {type: 'string'}
            },
            required: ['trainingCode', 'trainingTitle', 'participantIds', 'reason']
          }
        },
        plan: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              order: {type: 'integer', minimum: 1, maximum: 20},
              action: {type: 'string'},
              training: {type: 'string'},
              reason: {type: 'string'}
            },
            required: ['order', 'action', 'training', 'reason']
          }
        },
        dataGaps: {type: 'array', items: {type: 'string'}},
        warning: {type: 'string'}
      },
      required: ['summary', 'priorities', 'suggestedGroups', 'plan', 'dataGaps', 'warning']
    };
  }
  if (mode === 'report_conclusion') {
    return {
        type: 'object',
        properties: {
          generalNotes: {type: 'string'},
          conclusion: {type: 'string'},
          criticalSummary: {type: 'string'},
          limitations: {type: 'array', items: {type: 'string'}}
        },
        required: ['generalNotes', 'conclusion', 'criticalSummary', 'limitations']
    };
  }
  if (mode === 'employee_pdf_import') {
    return {
      type: 'object',
      properties: {
        employees: {
          type: 'array',
          items: {
            type: 'object',
                properties: {
              name: {type: 'string'},
              role: {type: 'string'},
              sector: {type: 'string'}
            },
            required: ['name', 'role', 'sector']
          }
        }
      },
      required: ['employees']
    };
  }
  if (mode === 'medical_pdf_import') {
    return {
      type: 'object',
      properties: {
        records: {
          type: 'array',
          items: {
            type: 'object',
                properties: {
              name: {type: 'string'},
              role: {type: 'string'},
              lastExamDate: {type: 'string'},
              nextExamDate: {type: 'string'}
            },
            required: ['name', 'role', 'lastExamDate', 'nextExamDate']
          }
        }
      },
      required: ['records']
    };
  }
  return {
      type: 'object',
      properties: {
        situation: {type: 'string'},
        priorities: {type: 'array', items: {type: 'string'}},
        nextActions: {type: 'array', items: {type: 'string'}},
        dataGaps: {type: 'array', items: {type: 'string'}}
      },
      required: ['situation', 'priorities', 'nextActions', 'dataGaps']
  };
}

function extractGeminiText_(response) {
  const candidates = response && Array.isArray(response.candidates) ? response.candidates : [];
  if (!candidates.length) return '';
  const parts = candidates[0].content && Array.isArray(candidates[0].content.parts)
    ? candidates[0].content.parts
    : [];
  const texts = [];
  for (let i = 0; i < parts.length; i++) {
    if (typeof parts[i].text === 'string') texts.push(parts[i].text);
  }
  return texts.join('');
}

export {aiSafetyInstructions_,aiUserPrompt_,aiOutputSchema_,extractGeminiText_};
