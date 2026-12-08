// Extracted from supplied gs central.txt; source SHA-256: 03b4dd0a95c3fe4239f80e898fc4386a5454d7d023329a315d753ae8a19b540f
// Original 16 modes, prompts, schemas, photo normalization and retry decisions.
// QA only: server must bind authentication, company authorization and private PGR resolver.
const GEMINI_API_BASE_URL='https://generativelanguage.googleapis.com/v1beta/models/';
export const ORIGINAL_AI_MODES=Object.freeze(['checklist_photo', 'safety_observation_photo', 'report_conclusion', 'report_review_chat', 'report_template_import', 'company_priorities', 'training_management', 'training_document_import', 'employee_pdf_import', 'medical_pdf_import', 'pgr_extract', 'pgr_question', 'checklist_builder', 'dds_suggestions', 'dds_generate', 'prevention_suggestions']);
export function createOriginalAiService({enabled=false,apiKey='',model='',fastModel:fastModelConfigured='',fallbackModels=[],authorize=async()=>false,resolvePgr=async()=>{throw Error('PGR not configured')},fetcher=globalThis.fetch,sleep=ms=>new Promise(r=>setTimeout(r,ms)),maxRequests=4,timeoutMs=60000}={}){
  if(!Array.isArray(fallbackModels)||fallbackModels.length>8||!Number.isInteger(maxRequests)||maxRequests<1||maxRequests>10||!Number.isInteger(timeoutMs)||timeoutMs<1||timeoutMs>120000)throw Error('invalid AI configuration');
  const allowedModels=new Set([model,fastModelConfigured,...fallbackModels].filter(Boolean));
  if([...allowedModels].some(x=>typeof x!=='string'||!/^gemini-[A-Za-z0-9_.-]+$/.test(x)))throw Error('invalid model');
  if(typeof apiKey!=='string'||typeof authorize!=='function'||typeof resolvePgr!=='function'||typeof fetcher!=='function')throw Error('invalid AI configuration');
  apiKey=apiKey.trim();
async function runAiAssistant_(payload) {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) return {ok:false,code:'AI_INVALID_REQUEST'};
  if (!enabled || !apiKey || !model || !fastModelConfigured) return {ok:false,code:'AI_NOT_CONFIGURED',message:'IA em homologação; configuração do provedor pendente.'};
  if (!(await authorize(payload))) return {ok:false,code:'AI_FORBIDDEN',message:'Acesso não autorizado.'};
  const requestStartedAt = Date.now();
  const deadline = requestStartedAt + timeoutMs;
  let requests = 0;
  const props = {getProperty: key => ({AUDITAR_AI_MODEL:model,AUDITAR_AI_FAST_MODEL:fastModelConfigured,AUDITAR_AI_FALLBACK_MODELS:fallbackModels.join(',')})[key]};
  if (!apiKey) {
    return {
      ok: false,
      code: 'AI_NOT_CONFIGURED',
      message: 'O Assistente IA ainda não foi configurado no Google Apps Script.'
    };
  }

  const mode = String(payload.mode || '').trim();
  if (['checklist_photo', 'safety_observation_photo', 'report_conclusion', 'report_review_chat', 'report_template_import', 'company_priorities', 'training_management', 'training_document_import', 'employee_pdf_import', 'medical_pdf_import', 'pgr_extract', 'pgr_question', 'checklist_builder', 'dds_suggestions', 'dds_generate', 'prevention_suggestions'].indexOf(mode) < 0) {
    return {ok: false, message: 'Tipo de análise de IA inválido.'};
  }

  const isPhotoMode = mode === 'checklist_photo' || mode === 'safety_observation_photo';
  // A Ronda Expressa envia rondaDeferred=true. Esse marcador isola o fallback
  // pós-ronda sem alterar o comportamento da IA de foto do Checklist.
  const isRondaDeferred = isPhotoMode && payload.rondaDeferred === true;
  const images = Array.isArray(payload.images) ? payload.images.slice(0, 4) : [];
  const imageBytes = images.reduce((total, image) => total + String(image || '').length, 0);
  if (imageBytes > 14000000) {
    return {ok: false, message: 'As fotos ultrapassaram o limite da análise. Use menos fotos ou imagens menores.'};
  }
  if (isPhotoMode && !images.length) {
    return {ok: false, message: 'Adicione pelo menos uma foto antes de analisar.'};
  }

  const document = String(payload.document || '');
  if (mode === 'employee_pdf_import' || mode === 'medical_pdf_import') {
    if (document.indexOf('data:application/pdf;base64,') !== 0) {
      return {ok: false, message: mode === 'medical_pdf_import'
        ? 'Selecione um PDF válido com o controle de periódicos.'
        : 'Selecione um PDF válido com a lista de funcionários.'};
    }
    if (document.length > 18000000) {
      return {ok: false, message: 'O PDF ultrapassou o limite da importação.'};
    }
  }

  if (mode === 'report_template_import') {
    if (document.indexOf('data:application/pdf;base64,') !== 0) {
      return {ok: false, message: 'Selecione um PDF válido com o modelo de relatório.'};
    }
    if (document.length > 18000000) {
      return {ok: false, message: 'O PDF do modelo ultrapassou o limite da análise.'};
    }
  }

  if (mode === 'training_document_import') {
    const extractedText = String(payload.extractedText || '').trim();
    const hasPdf = document.indexOf('data:application/pdf;base64,') === 0;
    if (!hasPdf && !extractedText) {
      return {ok: false, message: 'Selecione um PDF, Excel ou CSV com o registro do treinamento.'};
    }
    if (hasPdf && document.length > 18000000) {
      return {ok: false, message: 'O PDF ultrapassou o limite da importação.'};
    }
    if (extractedText.length > 220000) {
      return {ok: false, message: 'A planilha ficou grande demais para uma única análise.'};
    }
  }

  if ((mode === 'pgr_extract' || mode === 'pgr_question') && (!payload.driveFileId || !payload.companyId)) {
    return {ok: false, message: 'PGR ou empresa não identificados para a consulta.'};
  }

  const basePrompt = aiSafetyInstructions_() + '\n\n' + aiUserPrompt_(mode, payload);
  const parts = [{text: basePrompt}];
  let validImageCount = 0;

  images.forEach(image => {
    const value = String(image || '').trim();
    const match = value.match(/^data:(image\/[a-zA-Z0-9.+-]+);base64,([A-Za-z0-9+/=\r\n]+)$/);
    if (!match) return;

    let mimeType = String(match[1] || '').toLowerCase();
    if (mimeType === 'image/jpg') mimeType = 'image/jpeg';
    const supported = ['image/png', 'image/jpeg', 'image/webp', 'image/heic', 'image/heif'];
    if (supported.indexOf(mimeType) < 0) return;

    const data = String(match[2] || '').replace(/\s+/g, '');
    if (data.length < 32) return;
    parts.push({inlineData: {mimeType: mimeType, data: data}});
    validImageCount += 1;
  });

  if (isPhotoMode && validImageCount === 0) {
    return {
      ok: false,
      code: 'AI_IMAGE_FORMAT_INVALID',
      message: 'As fotos não chegaram em um formato compatível com a IA. Use JPG, PNG, WEBP, HEIC ou HEIF e tente novamente.'
    };
  }

  if (mode === 'report_template_import' || mode === 'employee_pdf_import' || mode === 'medical_pdf_import' || mode === 'training_document_import') {
    const match = document.match(/^data:(application\/pdf);base64,(.+)$/);
    if (match) {
      parts.push({inlineData: {mimeType: match[1], data: match[2]}});
    }
  }

  if (mode === 'pgr_extract' || mode === 'pgr_question') {
    try {
      const bytes = await resolvePgr({companyId:payload.companyId, fileId:payload.driveFileId});
      if (!(bytes instanceof Uint8Array) || bytes.length>13500000 || Buffer.from(bytes.subarray(0,5)).toString()!=='%PDF-') throw Error('PGR indisponível');
      parts.push({inlineData: {mimeType:'application/pdf',data:Buffer.from(bytes).toString('base64')}});
    } catch (error) {
      return {ok: false, message: 'PGR indisponível ou sem autorização.'};
    }
  }

  const maxOutputTokens = mode === 'report_template_import'
    ? 4800
    : mode === 'employee_pdf_import' || mode === 'medical_pdf_import' || mode === 'training_document_import'
    ? 12000
    : mode === 'pgr_extract' ? 9000
    : mode === 'pgr_question' ? 12000
    : mode === 'training_management' ? 3200
    : mode === 'dds_suggestions' ? 3600
    : mode === 'dds_generate' ? 3600
    : mode === 'prevention_suggestions' ? 5200
    : mode === 'checklist_builder' ? 6500
    : mode === 'report_conclusion' ? 7000
    : mode === 'report_review_chat' ? 9000
    : isPhotoMode ? 900 : 2200;

  const configuredModel = String(props.getProperty('AUDITAR_AI_MODEL') || 'gemini-3.5-flash-lite').trim();
  const fallbackProperty = String(props.getProperty('AUDITAR_AI_FALLBACK_MODELS') || '').trim();
  const configuredFallbacks = fallbackProperty
    ? fallbackProperty.split(',').map(function(value) { return String(value || '').trim(); }).filter(Boolean)
    : [];

  // Fotos usam um modelo rápido dedicado. O Flash-Lite 3.5 não é usado
  // nas fotos estruturadas; uma propriedade antiga é migrada em tempo de execução.
  const configuredFastModel = String(props.getProperty('AUDITAR_AI_FAST_MODEL') || 'gemini-3.5-flash').trim();
  const fastModel = configuredFastModel === 'gemini-3.5-flash-lite'
    ? 'gemini-3.5-flash'
    : configuredFastModel;
  // Fallback isolado da Ronda. O Checklist continua usando apenas fastModel.
  // Os modelos abaixo aceitam imagem; se um deles estiver indisponível, a Ronda
  // tenta o próximo sem alterar as demais rotas de IA.
  const rondaFallbackModels = ['gemini-3.5-flash-lite', 'gemini-2.5-flash']
    .concat(configuredFallbacks);
  const modelCandidates = isPhotoMode
    ? (isRondaDeferred
        ? [fastModel].concat(rondaFallbackModels)
        : [fastModel])
    : [configuredModel].concat(configuredFallbacks.length ? configuredFallbacks : ['gemini-3.5-flash-lite', 'gemini-2.5-flash']);
  const models = modelCandidates.filter(function(value, index, list) {
    return allowedModels.has(value) && list.indexOf(value) === index;
  });

  const transientStatuses = [408, 429, 500, 502, 503, 504];
  let lastStatus = 0;
  let lastApiMessage = '';
  let lastFinishReason = '';
  let schemaFallbackUsed = false;

  try {
    for (let modelIndex = 0; modelIndex < models.length; modelIndex++) {
      const candidateModel = models[modelIndex];
      let useSchema = true;
      let transientRetryUsed = false;
      let compactRetryUsed = false;
      let compactOutput = false;

      // Em fotos a primeira chamada é a normal. Uma segunda só ocorre se o Google
      // rejeitar o formato estruturado; erros de rede/sobrecarga não são repetidos.
      const maxAttempts = isPhotoMode ? 2 : 3;
      for (let attempt = 0; attempt < maxAttempts; attempt++) {
        const requestParts = parts.slice();
        if (!useSchema) {
          requestParts[0] = {
            text: basePrompt + '\n\n' + aiJsonFallbackInstruction_(mode) +
              (compactOutput
                ? '\nSeja compacto. Reduza explicações, evite repetições e limite listas aos itens mais importantes.'
                : '')
          };
        }

        const generationConfig = aiGenerationConfig_(mode, candidateModel, maxOutputTokens, useSchema);

        const body = {
          contents: [{role: 'user', parts: requestParts}],
          generationConfig: generationConfig
        };

        const endpoint = GEMINI_API_BASE_URL + encodeURIComponent(candidateModel) + ':generateContent';
        const geminiStartedAt = Date.now();
        if (++requests > maxRequests || Date.now() >= deadline) return {ok:false,code:'AI_TEMPORARILY_UNAVAILABLE',message:'Limite da tentativa atingido; registro preservado.'};
        const response = await fetcher(endpoint, {
          method:'POST',headers:{'Content-Type':'application/json','x-goog-api-key':apiKey},
          body:JSON.stringify(body),redirect:'error',signal:AbortSignal.timeout(Math.max(1,deadline-Date.now()))
        });

        const status = response.status;
        const geminiElapsedMs = Date.now() - geminiStartedAt;
        const raw = await response.text();
        if(raw.length>2000000) return {ok:false,code:'AI_INVALID_RESPONSE'};
        let parsed;
        try {
          parsed = JSON.parse(raw);
        } catch (_) {
          parsed = {};
        }

        lastStatus = status;
        lastApiMessage = parsed && parsed.error ? String(parsed.error.message || '') : '';

        if (status >= 200 && status < 300) {
          const outputText = extractGeminiText_(parsed);
          lastFinishReason = extractGeminiFinishReason_(parsed);
          if (!outputText) {
            if (useSchema) {
              useSchema = false;
              schemaFallbackUsed = true;
              continue;
            }
            if (lastFinishReason === 'MAX_TOKENS' && !compactRetryUsed) {
              compactRetryUsed = true;
              compactOutput = true;
              await sleep(250);
              continue;
            }
            break;
          }

          const result = parseAiJson_(outputText);
          if (result == null) {
            if (useSchema) {
              useSchema = false;
              schemaFallbackUsed = true;
              continue;
            }
            if (lastFinishReason === 'MAX_TOKENS' && !compactRetryUsed) {
              compactRetryUsed = true;
              compactOutput = true;
              await sleep(250);
              continue;
            }
            if (lastFinishReason === 'MAX_TOKENS') {
              return {
                ok: false,
                code: 'AI_OUTPUT_TOO_LONG',
                message: isPhotoMode
                  ? 'A resposta da IA ficou longa demais para concluir a análise das fotos. Tente novamente com menos fotos.'
                  : 'A resposta da IA ficou longa demais nesta tentativa. Tente novamente; o relatório não foi alterado.'
              };
            }
            break;
          }

          const normalizedResult = mode === 'checklist_photo'
            ? aiNormalizeChecklistPhotoResult_(result)
            : mode === 'safety_observation_photo'
              ? aiNormalizeSafetyObservationPhotoResult_(result)
              : result;

          if(isPhotoMode && !String(normalizedResult.description||'').trim()) return {ok:false,code:'AI_INVALID_RESPONSE'};
          return {
            ok: true,
            result: normalizedResult,
            model: candidateModel,
            fallbackUsed: candidateModel !== models[0],
            schemaFallbackUsed: schemaFallbackUsed,
            timing: {
              geminiMs: geminiElapsedMs,
              totalMs: Date.now() - requestStartedAt,
              images: validImageCount
            }
          };
        }

        // Modelo inexistente/desativado: não insiste nele; passa ao próximo.
        if (status === 404) break;

        // Se o modelo rejeitar o schema/response format, repete no mesmo modelo
        // sem schema rígido. Isso vale para foto, conclusão, plano e revisor crítico.
        if (status === 400 && useSchema && aiLooksLikeInvalidArgument_(lastApiMessage)) {
          useSchema = false;
          schemaFallbackUsed = true;
          await sleep(300);
          continue;
        }

        // Alguns modelos retornam 400 sem detalhar que o schema foi a causa.
        // Faz uma única tentativa sem schema antes de desistir daquele modelo.
        if (status === 400 && useSchema) {
          useSchema = false;
          schemaFallbackUsed = true;
          await sleep(300);
          continue;
        }

        if (transientStatuses.indexOf(status) >= 0) {
          if (isPhotoMode) break;
          if (!transientRetryUsed) {
            transientRetryUsed = true;
            await sleep(status === 429 ? 1200 : 800);
            continue;
          }
          break;
        }

        // Erro não transitório: 400/404 tenta o próximo modelo configurado.
        // Outros erros retornam a mensagem técnica.
        if (status === 400 || status === 404 || isPhotoMode) break;
        return {ok: false, message: ('A IA respondeu com erro ' + status + '.')};
      }
    }

    if (isPhotoMode) {
      // Mensagens próprias da Ronda, em UTF-8 correto. O Checklist mantém
      // exatamente o fluxo e as mensagens já existentes abaixo.
      if (isRondaDeferred) {
        if (transientStatuses.indexOf(lastStatus) >= 0) {
          return {
            ok: false,
            code: 'AI_TEMPORARILY_UNAVAILABLE',
            message: 'A IA da Ronda está temporariamente indisponível. O registro permanece salvo e pendente; tente analisar novamente depois.'
          };
        }
        if (lastStatus === 400) {
          return {
            ok: false,
            code: 'AI_PHOTO_INVALID_ARGUMENT',
            message: 'A IA da Ronda não conseguiu concluir esta foto mesmo após a tentativa de compatibilidade. O registro permanece salvo e pendente.'
          };
        }
        if (lastStatus === 404) {
          return {
            ok: false,
            code: 'AI_MODEL_NOT_AVAILABLE',
            message: 'O modelo de IA da Ronda não ficou disponível nesta tentativa. O registro permanece salvo e pendente para nova análise.'
          };
        }
        return {
          ok: false,
          code: 'AI_PHOTO_FAILED',
          message: 'Não foi possível concluir a análise da foto da Ronda. O registro permanece salvo e pendente para tentar novamente.'
        };
      }

      if (transientStatuses.indexOf(lastStatus) >= 0) {
        return {
          ok: false,
          code: 'AI_TEMPORARILY_UNAVAILABLE',
          message: 'A IA de fotos está temporariamente indisponível. Para evitar espera longa, o Auditar encerrou esta tentativa sem repetir o envio das fotos. Aguarde alguns instantes e tente de novo.'
        };
      }
      if (lastStatus === 400) {
        return {
          ok: false,
          code: 'AI_PHOTO_INVALID_ARGUMENT',
          message: 'A IA recusou o formato desta análise mesmo após a tentativa automática de compatibilidade. Tente novamente em alguns instantes.'
        };
      }
      if (lastStatus === 404) {
        return {
          ok: false,
          code: 'AI_MODEL_NOT_AVAILABLE',
          message: 'O modelo rápido de IA de fotos não ficou disponível nesta tentativa. Tente novamente em alguns instantes.'
        };
      }
      return {
        ok: false,
        code: 'AI_PHOTO_FAILED',
        message: 'Não foi possível concluir a análise das fotos. Nenhum dado da vistoria foi alterado.'
      };
    }

    if (transientStatuses.indexOf(lastStatus) >= 0) {
      return {
        ok: false,
        code: 'AI_TEMPORARILY_UNAVAILABLE',
        message: 'A IA está temporariamente sobrecarregada. O Auditar tentou novamente e também tentou um modelo alternativo. Aguarde alguns minutos e tente de novo.'
      };
    }
    if (lastStatus === 400) {
      return {
        ok: false,
        code: 'AI_INVALID_ARGUMENT',
        message: 'A IA rejeitou o formato da solicitação mesmo após a tentativa compatível. O Auditar não alterou o relatório.'
      };
    }
    if (lastStatus === 404) {
      return {
        ok: false,
        code: 'AI_MODEL_NOT_AVAILABLE',
        message: 'Nenhum dos modelos de IA configurados ficou disponível nesta tentativa. Tente novamente em alguns instantes.'
      };
    }
    if (lastFinishReason === 'MAX_TOKENS') {
      return {
        ok: false,
        code: 'AI_OUTPUT_TOO_LONG',
        message: 'A resposta da IA ficou longa demais nesta tentativa. Tente novamente; o relatório não foi alterado.'
      };
    }
    return {ok: false, message: ('A IA respondeu com erro ' + lastStatus + '.')};
  } catch (error) {
    return {ok: false, message: 'Falha ao consultar a IA.'};
  }
}


return runAiAssistant_;
}

function aiGenerationConfig_(mode, model, maxOutputTokens, useSchema) {
  const modelName = String(model || '').toLowerCase();
  const generationConfig = {
    maxOutputTokens: maxOutputTokens
  };

  // Gemini 3.x usa o formato atual documentado pela API REST.
  if (modelName.indexOf('gemini-3.') === 0) {
    // Reduz consumo de tokens de raciocínio em respostas operacionais/estruturadas.
    generationConfig.thinkingConfig = {thinkingLevel: 'low'};
    if (useSchema) {
      generationConfig.responseFormat = {
        text: {
          mimeType: 'application/json',
          schema: aiOutputSchema_(mode)
        }
      };
    }
    return generationConfig;
  }

  // Compatibilidade com Gemini 2.x/2.5.
  generationConfig.responseMimeType = 'application/json';
  if (useSchema) {
    generationConfig.responseJsonSchema = aiOutputSchema_(mode);
  }
  return generationConfig;
}

function aiJsonFallbackInstruction_(mode) {
  if (mode === 'checklist_photo' || mode === 'safety_observation_photo') {
    return aiPhotoJsonFallbackInstruction_(mode);
  }

  if (mode === 'report_review_chat') {
    return [
      'A saída estruturada não ficou disponível nesta tentativa.',
      'Retorne SOMENTE um objeto JSON válido, sem markdown nem texto fora do JSON.',
      'Use as chaves: answer, verdict, reviewBeforeEmission, findings, questionsForTechnician.',
      'findings deve ser uma lista de objetos com severity, category, target, issue, whyItMatters, suggestedCorrection e confidence.',
      'Limite findings aos 12 problemas mais relevantes e questionsForTechnician a no máximo 6 perguntas.',
      'verdict deve ser: Sem erro material aparente, Revisão recomendada ou Revisão importante antes de emitir.'
    ].join(' ');
  }

  if (mode === 'report_conclusion') {
    return [
      'A saída estruturada não ficou disponível nesta tentativa.',
      'Retorne SOMENTE um objeto JSON válido, sem markdown nem texto fora do JSON.',
      'Use as chaves: generalNotes, conclusion, criticalSummary, limitations, actionPlanSuggestions.',
      'limitations deve ser lista de texto.',
      'actionPlanSuggestions deve ser lista de objetos com ncId, answerId, nonConformity, locationDetail, correctiveAction, responsible, priority e suggestedDeadlineDays.',
      'Se não houver ação a sugerir, retorne actionPlanSuggestions como lista vazia.'
    ].join(' ');
  }

  return [
    'A saída estruturada não ficou disponível nesta tentativa.',
    'Retorne SOMENTE JSON válido, sem markdown e sem texto antes ou depois.',
    'Mantenha exatamente o conteúdo pedido no prompt e use chaves simples e previsíveis.'
  ].join(' ');
}

function aiLooksLikeInvalidArgument_(message) {
  return /invalid argument|invalid_argument|request contains an invalid argument|schema|response.?schema/i.test(String(message || ''));
}

function aiPhotoJsonFallbackInstruction_(mode) {
  if (mode === 'safety_observation_photo') {
    return [
      'A saída estruturada não ficou disponível nesta tentativa.',
      'Retorne SOMENTE um objeto JSON válido, sem markdown e sem texto antes ou depois.',
      'Use exatamente estas chaves: title, description, risk, possibleConsequence, recommendation, immediateAction, correctiveAction, responsibleProfile, suggestedDeadlineDays, priority, likelyReferences, checksRequired, confidence.',
      'priority deve ser Baixa, Média, Alta ou Crítica. confidence deve ser Baixa, Média ou Alta.',
      'likelyReferences e checksRequired devem ser listas de texto. suggestedDeadlineDays deve ser número inteiro de 0 a 365.'
    ].join(' ');
  }
  return [
    'A saída estruturada não ficou disponível nesta tentativa.',
    'Retorne SOMENTE um objeto JSON válido, sem markdown e sem texto antes ou depois.',
    'Use exatamente estas chaves: description, risk, recommendation, immediateAction, correctiveAction, responsibleProfile, suggestedDeadlineDays, priority, likelyReferences, checksRequired, confidence.',
    'priority deve ser Baixa, Média, Alta ou Crítica. confidence deve ser Baixa, Média ou Alta.',
    'likelyReferences e checksRequired devem ser listas de texto. suggestedDeadlineDays deve ser número inteiro de 0 a 365.'
  ].join(' ');
}

function aiNormalizeChecklistPhotoResult_(value) {
  const src = value && typeof value === 'object' ? value : {};
  return {
    description: String(src.description || src.descricao || src.nonConformity || src.naoConformidade || ''),
    risk: String(src.risk || src.risco || ''),
    recommendation: String(src.recommendation || src.recomendacao || ''),
    immediateAction: String(src.immediateAction || src.acaoImediata || ''),
    correctiveAction: String(src.correctiveAction || src.acaoCorretiva || ''),
    responsibleProfile: String(src.responsibleProfile || src.responsavel || src.responsible || ''),
    suggestedDeadlineDays: aiSafeDeadlineDays_(src.suggestedDeadlineDays != null ? src.suggestedDeadlineDays : src.prazoDias),
    priority: aiSafePriority_(src.priority || src.prioridade),
    likelyReferences: aiStringArray_(src.likelyReferences || src.referenciasProvaveis || src.nrReferences || src.referenciasNormativas),
    checksRequired: aiStringArray_(src.checksRequired || src.verificacoesNecessarias || src.checks),
    confidence: aiSafeConfidence_(src.confidence || src.confianca)
  };
}

function aiNormalizeSafetyObservationPhotoResult_(value) {
  const src = value && typeof value === 'object' ? value : {};
  return {
    title: String(src.title || src.titulo || ''),
    description: String(src.description || src.descricao || ''),
    risk: String(src.risk || src.risco || ''),
    possibleConsequence: String(src.possibleConsequence || src.possivelConsequencia || src.consequence || ''),
    recommendation: String(src.recommendation || src.recomendacao || ''),
    immediateAction: String(src.immediateAction || src.acaoImediata || ''),
    correctiveAction: String(src.correctiveAction || src.acaoCorretiva || ''),
    responsibleProfile: String(src.responsibleProfile || src.responsavel || src.responsible || ''),
    suggestedDeadlineDays: aiSafeDeadlineDays_(src.suggestedDeadlineDays != null ? src.suggestedDeadlineDays : src.prazoDias),
    priority: aiSafePriority_(src.priority || src.prioridade),
    likelyReferences: aiStringArray_(src.likelyReferences || src.referenciasProvaveis || src.nrReferences || src.referenciasNormativas),
    checksRequired: aiStringArray_(src.checksRequired || src.verificacoesNecessarias || src.checks),
    confidence: aiSafeConfidence_(src.confidence || src.confianca)
  };
}

function aiSafeDeadlineDays_(value) {
  const number = Math.round(Number(value));
  if (!isFinite(number)) return 0;
  return Math.max(0, Math.min(365, number));
}

function aiSafePriority_(value) {
  const raw = String(value || '').trim().toLowerCase();
  if (raw === 'baixa') return 'Baixa';
  if (raw === 'alta') return 'Alta';
  if (raw === 'crítica' || raw === 'critica') return 'Crítica';
  return 'Média';
}

function aiSafeConfidence_(value) {
  const raw = String(value || '').trim().toLowerCase();
  if (raw === 'baixa') return 'Baixa';
  if (raw === 'alta') return 'Alta';
  return 'Média';
}

function aiStringArray_(value) {
  if (Array.isArray(value)) {
    return value.map(function(item) { return String(item || '').trim(); }).filter(Boolean).slice(0, 20);
  }
  const text = String(value || '').trim();
  return text ? [text] : [];
}

function parseAiJson_(value) {
  const raw = String(value || '').trim();
  if (!raw) return null;
  const attempts = [raw];
  const unfenced = raw
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/i, '')
    .trim();
  if (unfenced && unfenced !== raw) attempts.push(unfenced);
  const firstObject = unfenced.indexOf('{');
  const lastObject = unfenced.lastIndexOf('}');
  if (firstObject >= 0 && lastObject > firstObject) {
    attempts.push(unfenced.substring(firstObject, lastObject + 1));
  }
  for (let i = 0; i < attempts.length; i++) {
    try {
      const parsed = JSON.parse(attempts[i]);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) return parsed;
    } catch (_) {}
  }
  return null;
}

function extractGeminiFinishReason_(response) {
  try {
    const candidates = response && Array.isArray(response.candidates) ? response.candidates : [];
    return candidates.length ? String(candidates[0].finishReason || '') : '';
  } catch (_) {
    return '';
  }
}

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
  if (mode === 'dds_suggestions') {
    return [
      'Atue como assistente de prevenção e DDS para a empresa ' + String(payload.companyName || '') + '.',
      'Analise somente os dados reais enviados pelo aplicativo: não conformidades abertas, ações pendentes, observações de segurança, acidentes/incidentes, lacunas de treinamento, PGR já analisado e DDS recentes.',
      'Sugira entre 3 e 5 temas de DDS que façam sentido AGORA. Não faça uma lista genérica e não invente risco, acidente, setor, atividade ou obrigação.',
      'Dê maior peso a risco grave, reincidência, situação recente, ação atrasada, incidente/acidente e achados de campo. Use o PGR como apoio quando houver análise disponível.',
      'Evite repetir tema aplicado recentemente, salvo quando houver reincidência ou risco relevante; nesse caso explique por que deve ser reforçado.',
      'Para cada tema, explique em uma frase simples por que ele foi sugerido e cite de 1 a 4 bases curtas em evidence, por exemplo: "NC aberta no setor Produção" ou "PGR: risco de ruído".',
      'priority deve ser Baixa, Média, Alta ou Crítica. Crítica somente quando os dados enviados sustentarem urgência excepcional.',
      'Monte também uma programação de até 5 DDS para a próxima semana, distribuindo os temas de forma prática e sem inventar fatos novos.',
      'Se os dados forem insuficientes, informe em dataGaps. As sugestões são apoio ao Técnico de Segurança e devem ser revisadas antes de aplicar.',
      'Dados atuais JSON:',
      JSON.stringify(payload.ddsData || {})
    ].join('\n');
  }
  if (mode === 'dds_generate') {
    return [
      'Prepare um DDS curto, prático e fácil de entender para trabalhadores da empresa ' + String(payload.companyName || '') + '.',
      'Tema escolhido pelo Técnico: ' + String(payload.topic || '') + '.',
      'Motivo da sugestão: ' + String(payload.reason || '') + '.',
      'Evidências resumidas: ' + JSON.stringify(payload.evidence || []) + '.',
      'Use os dados atuais enviados somente para contextualizar o tema. Não invente acidente, fato, pessoa, medida, EPI ou obrigação que não esteja sustentado pelos dados.',
      'Escreva em linguagem simples, apropriada para uma conversa de 5 a 10 minutos no início do trabalho.',
      'O DDS deve explicar por que o assunto importa, os principais cuidados e comportamentos seguros, e terminar com 3 perguntas simples para participação dos trabalhadores.',
      'Não transforme o DDS em laudo ou texto jurídico. Se citar norma, trate-a apenas como referência a conferir e somente quando houver base nos dados.',
      'Em sourceNotes indique de forma curta quais registros do app sustentaram o conteúdo. Em limitations informe o que precisa ser confirmado pelo Técnico.',
      'Dados atuais JSON:',
      JSON.stringify(payload.ddsData || {})
    ].join('\n');
  }
  if (mode === 'prevention_suggestions') {
    const focus = String(payload.focus || 'general');
    const focusText = focus === 'safety_observations'
      ? 'Dê prioridade aos atos e condições inseguras registrados, usando os demais módulos apenas para confirmar recorrência, gravidade e contexto.'
      : focus === 'non_conformities'
        ? 'Dê prioridade às não conformidades abertas e às ações relacionadas, cruzando com observações, incidentes e histórico para evitar sugestões isoladas.'
        : focus === 'incidents'
          ? 'Dê prioridade aos incidentes e ocorrências, buscando medidas preventivas coerentes com os demais registros e sem atribuir culpa.'
          : focus === 'improvements'
            ? 'Dê prioridade a novas oportunidades de melhoria e evite repetir melhorias que já estejam registradas como sugeridas, planejadas, em execução ou realizadas.'
            : 'Analise os módulos em conjunto e priorize os pontos que mais merecem atenção preventiva agora.';
    return [
      'Atue como IA de prevenção para apoiar um Técnico de Segurança do Trabalho.',
      'Empresa: ' + String(payload.companyName || '') + '.',
      focusText,
      'Use SOMENTE os registros reais recebidos do aplicativo: atos e condições inseguras, não conformidades, planos de ação, incidentes, treinamentos, vistorias, melhorias já registradas, DDS recentes e PGR já analisado.',
      'Identifique padrões, reincidências e oportunidades práticas de melhoria. Não invente fatos, pessoas, causas, medições, EPI, obrigação legal ou risco que não esteja sustentado pelos dados.',
      'Sugira entre 3 e 6 melhorias. Para cada uma, informe o problema observado, a melhoria proposta, ação imediata quando aplicável, prevenção para evitar repetição, prioridade, setor sugerido quando houver base, evidências curtas e próximos passos úteis.',
      'Quando houver repetição do mesmo problema, destaque como recorrente. Quando os dados não permitirem afirmar recorrência, use Não determinado.',
      'Evite duplicar uma melhoria que já esteja registrada em existingImprovements; se ela ainda estiver pendente, trate como acompanhamento e não como nova melhoria.',
      'Próximos passos podem sugerir DDS, inspeção, treinamento, verificação, plano de ação ou acompanhamento, mas somente quando fizer sentido pelos dados.',
      'A IA apenas sugere. O Técnico revisa, edita, aceita ou descarta.',
      'Dados atuais JSON:',
      JSON.stringify(payload.preventionData || {})
    ].join('\n');
  }
  if (mode === 'pgr_extract') {
    return [
      'Leia o PGR anexado da empresa ' + String(payload.companyName || '') + '.',
      'Use o documento como fonte principal para identificar cargos/funções, setores, atividades e riscos ocupacionais.',
      'Não invente cargo, risco, setor, atividade, agente ou exposição que não esteja sustentado pelo PGR.',
      'Para cada cargo, sugira treinamentos SST que merecem avaliação do Técnico com base nas atividades e riscos encontrados. As sugestões NÃO são declaração de obrigatoriedade legal.',
      'Não defina validade de treinamento. Não crie colaboradores nem dados pessoais.',
      'Mantenha a resposta compacta: no máximo 60 cargos, 8 riscos e 12 treinamentos sugeridos por cargo.',
      'Quando o documento usar GHE/GES em vez de cargo individual, deixe isso claro em dataGaps ou limitations.',
      'Em sourceHints indique capítulo, seção, quadro, inventário de riscos ou página quando conseguir localizar com segurança.'
    ].join('\n');
  }
  if (mode === 'pgr_question') {
    return [
      'Responda SOMENTE com base no PGR anexado da empresa ' + String(payload.companyName || '') + '.',
      'Pergunta do Técnico: ' + String(payload.question || '') + '.',
      'Se o PGR não trouxer informação suficiente, diga claramente que não foi localizado no documento.',
      'Não transforme uma referência do PGR em conclusão legal definitiva.',
      'Quando a pergunta pedir EPI, proteções ou Ordem de Serviço para muitos cargos, organize por cargo/função/setor, evite repetir o mesmo texto e mantenha cada bloco objetivo para não cortar a resposta.',
      'Em sourceHints informe onde conferir a resposta no PGR (página, seção, quadro ou título) somente quando houver segurança.'
    ].join('\n');
  }
  if (mode === 'checklist_builder') {
    return [
      'Crie um checklist de Segurança e Saúde no Trabalho com base no pedido do técnico abaixo.',
      'Pedido: ' + String(payload.request || '') + '.',
      'Gere um nome curto e profissional, uma categoria, uma referência geral e entre 8 e 40 perguntas objetivas.',
      'Cada pergunta deve verificar apenas um ponto e ser adequada para uso em vistoria de campo.',
      'Organize por categorias quando fizer sentido.',
      'Use referências de NRs somente quando forem razoavelmente aplicáveis e trate-as como referência a conferir, nunca como garantia de conformidade legal.',
      'Não invente medições, limites ou requisitos específicos quando o pedido não fornecer contexto suficiente.',
      'Prioridade deve ser Baixa, Média, Alta ou Crítica conforme o potencial de risco do item.',
      'Evite perguntas repetidas, genéricas demais ou que dependam de documentos que não foram mencionados.'
    ].join('\n');
  }
  if (mode === 'report_template_import') {
    return [
      'Analise este PDF como MODELO VISUAL de relatório de Segurança e Saúde no Trabalho.',
      'O objetivo é adaptar o padrão visual e estrutural ao gerador de relatórios do Auditar, não copiar o conteúdo factual do relatório.',
      'Identifique: presença de capa; estilo do cabeçalho; posição e quantidade aproximada de fotos; uso de resumo/indicadores; checklist detalhado; conclusão; assinaturas; rodapé; cores predominantes; hierarquia visual e tipo de relatório.',
      'Classifique templateClass como Executivo, Fotográfico, Técnico, Obra, NR-12 ou Personalizado.',
      'primaryColor e secondaryColor devem ser cores hexadecimais no formato #RRGGBB. Use aproximações seguras quando a cor exata não puder ser determinada.',
      'headerStyle deve ser classico, compacto ou impacto. logoMode deve ser ambas, auditar, cliente ou nenhuma. signatureStyle deve ser app, linhas ou ocultar.',
      'photoColumns deve ser 1, 2 ou 3 e representar a organização de evidências mais parecida com o PDF.',
      'Em detectedSections liste as seções observadas no documento.',
      'Em adaptations explique o que precisa ser adaptado porque o gerador do Auditar não reproduz livremente qualquer layout.',
      'Em warnings informe elementos que precisam de conferência humana, como logos, fontes específicas, gráficos complexos ou elementos visuais que não possam ser inferidos com segurança.',
      'Não invente logos, textos legais, registros profissionais, nomes de empresas, assinaturas ou conteúdo técnico do documento.',
      'O modelo gerado deve ser apropriado para apresentação à gerência e preservar legibilidade em A4.'
    ].join('\n');
  }

  if (mode === 'report_review_chat') {
    return [
      'Atue como um revisor técnico sênior e cético de relatórios de Segurança e Saúde no Trabalho.',
      'Seu objetivo principal é encontrar problemas antes da emissão, não elogiar nem validar o relatório por padrão.',
      'Responda diretamente à pergunta do Técnico e confronte premissas quando os dados não sustentarem a conclusão.',
      'Procure ativamente: contradição entre status e texto; NCs duplicadas; conclusão mais forte que as evidências; local genérico ou ausente; ação sem responsável/prazo; prioridade ou prazo sem coerência aparente; ação concluída sem registro da solução; referência normativa genérica, duvidosa ou não sustentada; termos que possam soar como determinação legal automática; diferenças entre contagens, NCs e planos de ação.',
      'Não invente fatos, fotos, locais, números de itens de NR, exigências legais, medições ou interpretações normativas específicas.',
      'Se uma referência normativa precisar de confirmação, diga explicitamente "referência a conferir" em vez de criar item ou obrigação.',
      'Classifique cada achado como Baixa, Média, Alta ou Crítica e informe sua confiança. Use Crítica somente quando a inconsistência puder comprometer seriamente a decisão técnica ou a segurança.',
      'Quando faltar informação de campo, faça uma pergunta ao Técnico em questionsForTechnician em vez de preencher por suposição.',
      'Se o Técnico pedir uma reescrita, forneça o texto sugerido em suggestedCorrection do achado correspondente e explique o motivo.',
      'reviewBeforeEmission deve ser true quando houver achado Alta/Crítica ou uma contradição material que mereça correção antes de emitir. Isso é recomendação de revisão, não bloqueio automático.',
      'Histórico recente da conversa: ' + JSON.stringify(payload.history || []),
      'Pergunta atual do Técnico: ' + String(payload.question || ''),
      'Dados atuais do relatório:',
      JSON.stringify(payload.inspectionData || {})
    ].join('\n');
  }
  if (mode === 'report_conclusion') {
    return [
      'Revise o relatório de vistoria SST e prepare observações gerais, conclusão profissional e propostas de plano de ação.',
      'Não invente achados, locais, responsáveis nominais, normas, medições ou providências que não sejam sustentadas pelos dados.',
      'Em actionPlanSuggestions gere somente ações para não conformidades ou itens parciais ainda abertos e sem plano de ação equivalente já registrado.',
      'Para cada ação preserve ncId e answerId recebidos. Se o local exato não estiver informado, retorne locationDetail vazio para o Técnico preencher antes de aprovar.',
      'correctiveAction deve dizer objetivamente o que fazer; responsible deve ser um perfil/função responsável; priority deve ser Baixa, Média, Alta ou Crítica; suggestedDeadlineDays deve ser inteiro entre 0 e 365.',
      'Evite duplicar providências para o mesmo problema. Não determine interdição formal automaticamente. Quando houver necessidade de retirar equipamento de uso, descreva como medida preventiva sujeita à confirmação do Técnico.',
      'Na conclusão evite expressões como "provavelmente conforme" ou "diretrizes prováveis". Diferencie fatos registrados de recomendações e deixe claro que a decisão técnica final é do profissional responsável.',
      'Use somente o resumo JSON abaixo.',
      JSON.stringify(payload.inspectionData || {})
    ].join('\n');
  }
  if (mode === 'training_document_import') {
    return [
      'Leia este registro de treinamento e extraia somente o que estiver claramente documentado.',
      'A empresa selecionada no aplicativo é: ' + String(payload.companyName || '') + '.',
      'Identifique NR/código, nome do treinamento, data, vencimento/reciclagem quando existir, carga horária, instrutor e participantes.',
      'Converta datas válidas para AAAA-MM-DD. Quando um dado não estiver claro, retorne texto vazio em vez de inventar.',
      'Para participantes, inclua somente pessoas que aparecem como treinandos, participantes ou presentes. Não inclua instrutor, responsável técnico, assinantes administrativos ou pessoas citadas fora da lista de participantes.',
      'Transcreva o nome do participante como aparece no documento. Retorne CPF somente quando ele estiver claramente associado àquela pessoa; caso contrário use texto vazio.',
      'Cargo/função deve ser retornado somente quando estiver indicado. Não deduza cargo pelo nome ou setor.',
      'Não invente NR, validade legal, carga horária, instrutor ou participantes. A validade/reciclagem só deve ser preenchida se o próprio registro trouxer uma data de vencimento/validade.',
      'Use confidence como Alta, Média ou Baixa conforme a clareza geral da leitura.',
      'Em warnings, liste ambiguidades importantes, campos ausentes ou trechos que precisam de conferência humana.',
      String(payload.extractedText || '').trim()
        ? 'Conteúdo extraído da planilha:\n' + String(payload.extractedText || '')
        : 'O conteúdo está anexado em PDF.'
    ].join('\n');
  }
  if (mode === 'employee_pdf_import') {
    return [
      'Leia a lista de funcionários deste PDF.',
      'Extraia somente as pessoas que fazem parte da lista atual de empregados.',
      'Para cada pessoa, informe nome completo, cargo ou função e setor quando estiver claramente indicado.',
      'Considere como setor também colunas ou campos equivalentes como Departamento, Área, Lotação, Unidade, Unidade/Setor e Centro de Trabalho.',
      'Se o setor aparecer como título de um bloco, associe-o somente às pessoas daquele bloco. Não copie setor de outro grupo.',
      'Quando o documento não informar o setor daquela pessoa, retorne sector como texto vazio.',
      'Transcreva nome, cargo e setor exatamente como aparecem no documento, sem resumir, corrigir ou trocar a nomenclatura.',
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
  if (mode === 'dds_suggestions') {
    return {
      type: 'object',
      properties: {
        situation: {type: 'string'},
        suggestions: {
          type: 'array',
          minItems: 3,
          maxItems: 5,
          items: {
            type: 'object',
            properties: {
              title: {type: 'string'},
              priority: {type: 'string', enum: ['Baixa', 'Média', 'Alta', 'Crítica']},
              reason: {type: 'string'},
              objective: {type: 'string'},
              evidence: {type: 'array', items: {type: 'string'}, maxItems: 4}
            },
            required: ['title', 'priority', 'reason', 'objective', 'evidence']
          }
        },
        weeklyPlan: {
          type: 'array',
          maxItems: 5,
          items: {
            type: 'object',
            properties: {
              day: {type: 'string'},
              topic: {type: 'string'},
              reason: {type: 'string'}
            },
            required: ['day', 'topic', 'reason']
          }
        },
        dataGaps: {type: 'array', items: {type: 'string'}},
        warning: {type: 'string'}
      },
      required: ['situation', 'suggestions', 'weeklyPlan', 'dataGaps', 'warning']
    };
  }
  if (mode === 'dds_generate') {
    return {
      type: 'object',
      properties: {
        title: {type: 'string'},
        whyNow: {type: 'string'},
        durationMinutes: {type: 'integer', minimum: 3, maximum: 15},
        introduction: {type: 'string'},
        keyPoints: {type: 'array', items: {type: 'string'}, minItems: 3, maxItems: 8},
        safeBehaviors: {type: 'array', items: {type: 'string'}, minItems: 3, maxItems: 8},
        questions: {type: 'array', items: {type: 'string'}, minItems: 3, maxItems: 3},
        closing: {type: 'string'},
        sourceNotes: {type: 'array', items: {type: 'string'}, maxItems: 6},
        limitations: {type: 'string'}
      },
      required: ['title', 'whyNow', 'durationMinutes', 'introduction', 'keyPoints', 'safeBehaviors', 'questions', 'closing', 'sourceNotes', 'limitations']
    };
  }
  if (mode === 'prevention_suggestions') {
    return {
      type: 'object',
      properties: {
        summary: {type: 'string'},
        patterns: {type: 'array', items: {type: 'string'}, maxItems: 6},
        suggestions: {
          type: 'array',
          minItems: 3,
          maxItems: 6,
          items: {
            type: 'object',
            properties: {
              title: {type: 'string'},
              priority: {type: 'string', enum: ['Baixa', 'Média', 'Alta', 'Crítica']},
              recurrence: {type: 'string', enum: ['Pontual', 'Recorrente', 'Não determinado']},
              problem: {type: 'string'},
              improvement: {type: 'string'},
              immediateAction: {type: 'string'},
              prevention: {type: 'string'},
              suggestedSector: {type: 'string'},
              evidence: {type: 'array', items: {type: 'string'}, maxItems: 4},
              nextSteps: {type: 'array', items: {type: 'string'}, maxItems: 5}
            },
            required: ['title', 'priority', 'recurrence', 'problem', 'improvement', 'immediateAction', 'prevention', 'suggestedSector', 'evidence', 'nextSteps']
          }
        },
        dataGaps: {type: 'array', items: {type: 'string'}, maxItems: 6},
        warning: {type: 'string'}
      },
      required: ['summary', 'patterns', 'suggestions', 'dataGaps', 'warning']
    };
  }
  if (mode === 'pgr_extract') {
    return {
      type: 'object',
      properties: {
        summary: {type: 'string'},
        roles: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              role: {type: 'string'},
              sectors: {type: 'array', items: {type: 'string'}},
              activities: {type: 'string'},
              risks: {
                type: 'array',
                items: {
                  type: 'object',
                  properties: {
                    description: {type: 'string'},
                    category: {type: 'string'},
                    sourceHint: {type: 'string'}
                  },
                  required: ['description', 'category', 'sourceHint']
                }
              },
              suggestedTrainings: {
                type: 'array',
                items: {
                  type: 'object',
                  properties: {
                    code: {type: 'string'},
                    title: {type: 'string'},
                    reason: {type: 'string'},
                    confidence: {type: 'string', enum: ['Baixa', 'Média', 'Alta']}
                  },
                  required: ['code', 'title', 'reason', 'confidence']
                }
              },
              sourceHints: {type: 'array', items: {type: 'string'}}
            },
            required: ['role', 'sectors', 'activities', 'risks', 'suggestedTrainings', 'sourceHints']
          }
        },
        dataGaps: {type: 'array', items: {type: 'string'}},
        sourceHints: {type: 'array', items: {type: 'string'}},
        warning: {type: 'string'}
      },
      required: ['summary', 'roles', 'dataGaps', 'sourceHints', 'warning']
    };
  }
  if (mode === 'pgr_question') {
    return {
      type: 'object',
      properties: {
        answer: {type: 'string'},
        sourceHints: {type: 'array', items: {type: 'string'}},
        limitations: {type: 'string'}
      },
      required: ['answer', 'sourceHints', 'limitations']
    };
  }
  if (mode === 'checklist_builder') {
    return {
      type: 'object',
      properties: {
        name: {type: 'string'},
        category: {type: 'string'},
        reference: {type: 'string'},
        items: {
          type: 'array',
          minItems: 8,
          maxItems: 40,
          items: {
            type: 'object',
            properties: {
              category: {type: 'string'},
              question: {type: 'string'},
              reference: {type: 'string'},
              priority: {type: 'string', enum: ['Baixa', 'Média', 'Alta', 'Crítica']}
            },
            required: ['category', 'question', 'reference', 'priority']
          }
        },
        warning: {type: 'string'}
      },
      required: ['name', 'category', 'reference', 'items', 'warning']
    };
  }
  if (mode === 'report_template_import') {
    return {
      type: 'object',
      properties: {
        name: {type: 'string'},
        description: {type: 'string'},
        templateClass: {type: 'string', enum: ['Executivo', 'Fotográfico', 'Técnico', 'Obra', 'NR-12', 'Personalizado']},
        primaryColor: {type: 'string'},
        secondaryColor: {type: 'string'},
        headerTitle: {type: 'string'},
        headerStyle: {type: 'string', enum: ['classico', 'compacto', 'impacto']},
        logoMode: {type: 'string', enum: ['ambas', 'auditar', 'cliente', 'nenhuma']},
        footerText: {type: 'string'},
        photoColumns: {type: 'integer', minimum: 1, maximum: 3},
        signatureStyle: {type: 'string', enum: ['app', 'linhas', 'ocultar']},
        showCover: {type: 'boolean'},
        showSummary: {type: 'boolean'},
        showChecklistDetails: {type: 'boolean'},
        layoutSummary: {type: 'string'},
        detectedSections: {type: 'array', items: {type: 'string'}},
        adaptations: {type: 'array', items: {type: 'string'}},
        warnings: {type: 'array', items: {type: 'string'}},
        confidence: {type: 'string', enum: ['Baixa', 'Média', 'Alta']}
      },
      required: [
        'name', 'description', 'templateClass', 'primaryColor',
        'secondaryColor', 'headerTitle', 'headerStyle', 'logoMode',
        'footerText', 'photoColumns', 'signatureStyle', 'showCover',
        'showSummary', 'showChecklistDetails', 'layoutSummary',
        'detectedSections', 'adaptations', 'warnings', 'confidence'
      ]
    };
  }

  if (mode === 'report_review_chat') {
    return {
      type: 'object',
      properties: {
        answer: {type: 'string'},
        verdict: {type: 'string', enum: ['Sem erro material aparente', 'Revisão recomendada', 'Revisão importante antes de emitir']},
        reviewBeforeEmission: {type: 'boolean'},
        findings: {
          type: 'array',
          maxItems: 20,
          items: {
            type: 'object',
            properties: {
              severity: {type: 'string', enum: ['Baixa', 'Média', 'Alta', 'Crítica']},
              category: {type: 'string'},
              target: {type: 'string'},
              issue: {type: 'string'},
              whyItMatters: {type: 'string'},
              suggestedCorrection: {type: 'string'},
              confidence: {type: 'string', enum: ['Baixa', 'Média', 'Alta']}
            },
            required: ['severity', 'category', 'target', 'issue', 'whyItMatters', 'suggestedCorrection', 'confidence']
          }
        },
        questionsForTechnician: {type: 'array', maxItems: 8, items: {type: 'string'}}
      },
      required: ['answer', 'verdict', 'reviewBeforeEmission', 'findings', 'questionsForTechnician']
    };
  }
  if (mode === 'report_conclusion') {
    return {
        type: 'object',
        properties: {
          generalNotes: {type: 'string'},
          conclusion: {type: 'string'},
          criticalSummary: {type: 'string'},
          limitations: {type: 'array', items: {type: 'string'}},
          actionPlanSuggestions: {
            type: 'array',
            maxItems: 40,
            items: {
              type: 'object',
              properties: {
                ncId: {type: 'string'},
                answerId: {type: 'string'},
                nonConformity: {type: 'string'},
                locationDetail: {type: 'string'},
                correctiveAction: {type: 'string'},
                responsible: {type: 'string'},
                priority: {type: 'string', enum: ['Baixa', 'Média', 'Alta', 'Crítica']},
                suggestedDeadlineDays: {type: 'integer', minimum: 0, maximum: 365}
              },
              required: ['ncId', 'answerId', 'nonConformity', 'locationDetail', 'correctiveAction', 'responsible', 'priority', 'suggestedDeadlineDays']
            }
          }
        },
        required: ['generalNotes', 'conclusion', 'criticalSummary', 'limitations', 'actionPlanSuggestions']
    };
  }
  if (mode === 'training_document_import') {
    return {
      type: 'object',
      properties: {
        code: {type: 'string'},
        title: {type: 'string'},
        trainingDate: {type: 'string'},
        expiryDate: {type: 'string'},
        workload: {type: 'string'},
        instructor: {type: 'string'},
        confidence: {type: 'string'},
        warnings: {type: 'array', items: {type: 'string'}},
        participants: {
          type: 'array',
          items: {
            type: 'object',
            properties: {
              name: {type: 'string'},
              cpf: {type: 'string'},
              role: {type: 'string'}
            },
            required: ['name', 'cpf', 'role']
          }
        }
      },
      required: ['code', 'title', 'trainingDate', 'expiryDate', 'workload', 'instructor', 'confidence', 'warnings', 'participants']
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

export {aiSafetyInstructions_,aiUserPrompt_,aiOutputSchema_,aiGenerationConfig_};
