import 'package:flutter/material.dart';

/// Roteiro educativo de observação visual, sem avaliação normativa automática.
/// O registro somente é enviado por um callback já autorizado pela sessão CIPA.
class CipaGuidedInspection {
  static const questions = <String, List<String>>{
    'Organização e circulação': <String>[
      'Existem obstáculos nas passagens de circulação?',
      'Há piso escorregadio ou abertura sem proteção visível?',
      'Há saída ou rota de emergência obstruída?',
    ],
    'Máquinas e equipamentos': <String>[
      'Há parte móvel de máquina acessível sem proteção aparente?',
      'Há cabos, tomadas ou painéis com dano visível?',
      'Há pessoas perto de máquinas sem separação aparente?',
    ],
    'Incêndio e emergência': <String>[
      'Há extintor com acesso obstruído?',
      'Há placa de emergência ilegível ou danificada?',
      'Há saída de emergência sem acesso livre?',
    ],
    'Ambiente e proteção': <String>[
      'Há atividade observada com proteção pessoal aparentemente ausente?',
      'Há poeira, fumaça ou calor incomum percebido de local seguro?',
      'Há materiais empilhados com risco aparente de queda?',
    ],
  };

  // Cada roteiro contém apenas três perguntas visuais e nenhuma medição.
  // Os textos descrevem situações possíveis, não irregularidades confirmadas.
  static const sectorQuestions = <String,List<String>>{
    'Panificação': <String>[
      'Há máquina com proteção aparentemente ausente?',
      'Há piso escorregadio ou passagem obstruída?',
      'Há extintor com acesso bloqueado?',
    ],
    'Cerâmica': <String>[
      'Há correia ou parte móvel acessível sem proteção visível?',
      'Há passagem perto do forno sem barreira ou aviso visível?',
      'Há canaleta ou abertura sem proteção aparente?',
    ],
    'Construção civil': <String>[
      'Há abertura ou borda elevada sem proteção visível?',
      'Há andaime com peça solta ou base aparentemente instável?',
      'Há circulação com materiais ou entulho obstruindo o caminho?',
    ],
    'Laticínios': <String>[
      'Há máquina com proteção visivelmente ausente?',
      'Há piso molhado na passagem?',
      'Há painel ou cabo elétrico com dano visível?',
    ],
    'Logística e depósitos': <String>[
      'Há materiais empilhados com risco aparente de queda?',
      'Há pedestres circulando perto de veículos sem separação?',
      'Há paletes danificados ou passagens obstruídas?',
    ],
    'Limpeza urbana': <String>[
      'Há operação de veículo sem sinalização aparente?',
      'Há área de trabalho sem isolamento visível de pedestres?',
      'Há ferramentas com proteção aparentemente ausente?',
    ],
    'Comércio e escritórios': <String>[
      'Há saída de emergência bloqueada?',
      'Há cabo elétrico danificado ou tomada com dano visível?',
      'Há piso ou escada com risco aparente de escorregão?',
    ],
  };

  static List<String> questionsFor(String category) =>
    questions[category] ?? sectorQuestions[category] ??
      (throw ArgumentError('Roteiro desconhecido'));

  static const help = <String,String>{
    'Organização e circulação':
      'Observe corredores, pisos e saídas sem entrar em áreas restritas.',
    'Máquinas e equipamentos':
      'Olhe de longe: nunca toque na máquina nem remova proteção.',
    'Incêndio e emergência':
      'Observe o acesso e a identificação, sem manusear equipamentos.',
    'Ambiente e proteção':
      'Não se exponha a poeira, calor, ruído ou áreas de movimentação.',
    'Panificação':
      'Veja máquinas e piso apenas de onde já é permitido circular.',
    'Cerâmica':
      'Não se aproxime de partes móveis nem entre sob ou dentro do forno.',
    'Construção civil':
      'Não suba em andaimes ou escadas para conferir uma situação.',
    'Laticínios':
      'Não abra painéis nem teste sensores ou proteções de máquinas.',
    'Logística e depósitos':
      'Mantenha distância de empilhadeiras e cargas elevadas.',
    'Limpeza urbana':
      'Não se aproxime de veículos em manobra ou áreas isoladas.',
    'Comércio e escritórios':
      'Não toque em instalações elétricas e mantenha rotas livres.',
  };

  static String summary({
    required String place,
    required String category,
    required List<String> answers,
    required String observation,
  }) {
    final questionsForCategory=questionsFor(category);
    if(answers.length!=questionsForCategory.length) {
      throw ArgumentError('Roteiro incompleto');
    }
    final safePlace=place.trim();
    if(safePlace.length<2 || safePlace.length>120) {
      throw ArgumentError('Local inválido');
    }
    const allowed=<String>['Sim','Não','Não sei/não verifiquei'];
    if(answers.any((a)=>!allowed.contains(a))) {
      throw ArgumentError('Resposta inválida');
    }
    if(observation.trim().length>250) {
      throw ArgumentError('Observação muito longa');
    }
    final reported=answers.where((answer)=>answer=='Sim').length;
    final unknown=answers.where((answer)=>
      answer=='Não sei/não verifiquei').length;
    final lines=<String>[
      'VISTORIA ORIENTADA DA CIPA — OBSERVAÇÃO VISUAL',
      'Setor/local: $safePlace',
      'Tema: $category',
      'Situações informadas para conferência: $reported. '
        'Respostas não verificadas: $unknown.',
      for(var i=0;i<answers.length;i++)
        '${questionsForCategory[i]} Resposta: ${answers[i]}.',
      if(observation.trim().isNotEmpty)
        'Observação do membro: ${observation.trim()}',
      'Registro encaminhado para conferência técnica; respostas não '
        'comprovam conformidade, não constituem laudo e não encerram ações.',
    ];
    final result=lines.join('\n');
    if(result.length>1200) {
      throw ArgumentError('Registro ultrapassa limite do servidor');
    }
    return result;
  }
}


class CipaGuidedInspectionDialog extends StatefulWidget {
  const CipaGuidedInspectionDialog({
    super.key,required this.onSend,
    this.initialCategory,this.initialPlace,
    this.memberName='',this.companyName='',
    this.memberRole='',this.mandateLabel='',
    this.embedded=false,this.initialDraft,this.onSaveDraft,this.onClose,
  });
  final Future<void> Function(String place,String note) onSend;
  final String? initialCategory,initialPlace;
  final String memberName,companyName,memberRole,mandateLabel;
  final bool embedded;
  final Map<String,dynamic>? initialDraft;
  final Future<void> Function(Map<String,dynamic>)? onSaveDraft;
  final VoidCallback? onClose;

  @override
  State<CipaGuidedInspectionDialog> createState()=>
    _CipaGuidedInspectionDialogState();
}

class _CipaGuidedInspectionDialogState
    extends State<CipaGuidedInspectionDialog> {
  final place=TextEditingController();
  final observation=TextEditingController();
  String category=CipaGuidedInspection.questions.keys.first;
  List<String?> answers=<String?>[];
  int page=0; // 0 identificação, 1..3 perguntas, 4 conferência
  bool sending=false;
  String error='';

  @override void initState() {
    super.initState();
    final proposed=widget.initialCategory;
    if(proposed!=null &&
       (CipaGuidedInspection.questions.containsKey(proposed) ||
        CipaGuidedInspection.sectorQuestions.containsKey(proposed))) {
      category=proposed;
    }
    final initial=widget.initialPlace?.trim()??'';
    if(initial.length>=2&&initial.length<=120)place.text=initial;
    _resetAnswers();
    final d=widget.initialDraft;
    if(d!=null){
      final c=d['category'],p=d['place'],o=d['observation'],a=d['answers'];
      if(c is String&&(CipaGuidedInspection.questions.containsKey(c)||CipaGuidedInspection.sectorQuestions.containsKey(c))&&p is String&&p.length<=120&&o is String&&o.length<=250&&a is List&&a.length==3&&a.every((v)=>v==null||const ['Sim','Não','Não sei/não verifiquei'].contains(v))){
        category=c;place.text=p;observation.text=o;answers=a.cast<String?>();
      }
    }
  }
  void _resetAnswers() {
    answers=List<String?>.filled(
      CipaGuidedInspection.questionsFor(category).length,null);
  }
  @override void dispose() {
    place.dispose();
    observation.dispose();
    super.dispose();
  }

  void _next() {
    if(sending)return;
    if(page==0&&place.text.trim().length>=2) {
      setState(()=>page=1);
    } else if(page>=1&&page<=3&&answers[page-1]!=null) {
      setState(()=>page=page+1);
    }
  }

  Map<String,dynamic> _draft()=>{'category':category,'place':place.text,'observation':observation.text,'answers':List<String?>.of(answers)};
  Future<void> _saveLocal() async {
    if(sending||widget.onSaveDraft==null)return;
    setState((){sending=true;error='';});
    try{await widget.onSaveDraft!(_draft());if(mounted)setState(()=>error='Rascunho salvo neste dispositivo. Não enviado.');}
    catch(_){if(mounted)setState(()=>error='Não foi possível salvar o rascunho protegido.');}
    finally{if(mounted)setState(()=>sending=false);}
  }
  Future<void> _send() async {
    if(sending||page!=4||place.text.trim().length<2||
        answers.any((answer)=>answer==null))return;
    setState(() {sending=true;error='';});
    try {
      final note=CipaGuidedInspection.summary(
        place:place.text,category:category,
        answers:answers.cast<String>(),observation:observation.text);
      if(widget.onSaveDraft!=null)await widget.onSaveDraft!(_draft());
      await widget.onSend(place.text.trim(),note);
      if(mounted){if(widget.embedded){widget.onClose?.call();}else{Navigator.of(context).pop(true);}}
    } catch (_) {
      if(mounted)setState(()=>error='Envio não confirmado. '
        'Confira a conexão e consulte o histórico antes de tentar novamente.');
    } finally {
      if(mounted)setState(()=>sending=false);
    }
  }

  @override Widget build(BuildContext context) {
    final questions=CipaGuidedInspection.questionsFor(category);
    final step=page;
    final answered=answers.where((a)=>a!=null).length;
    final content=SizedBox(width:460,child:SingleChildScrollView(
        child:Column(
          mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.stretch,
          children:[
            if(step==0)...[
              const Text('Primeiro, confira onde vai observar. '
                'Seu cadastro já vem da sessão individual.'),
              const SizedBox(height:10),
              if(widget.memberName.isNotEmpty)
                Text('Integrante: ${widget.memberName}',
                  style:const TextStyle(fontWeight:FontWeight.w600)),
              if(widget.memberRole.isNotEmpty)
                Text('Função na CIPA: ${widget.memberRole}'),
              if(widget.companyName.isNotEmpty)
                Text('Empresa: ${widget.companyName}'),
              if(widget.mandateLabel.isNotEmpty)
                Text('Mandato: ${widget.mandateLabel}'),
              const SizedBox(height:12),
              TextField(controller:place,maxLength:120,
                onChanged:(_)=>setState((){}),
                decoration:const InputDecoration(
                  labelText:'Setor ou local observado',
                  hintText:'Ex.: Produção — corredor',
                  border:OutlineInputBorder())),
              DropdownButtonFormField<String>(
                isExpanded:true,
                value:category,
                decoration:const InputDecoration(
                  labelText:'Escolha o setor ou tema',
                  border:OutlineInputBorder()),
                items:[
                  for(final name in <String>[
                    ...CipaGuidedInspection.questions.keys,
                    ...CipaGuidedInspection.sectorQuestions.keys,
                  ]) DropdownMenuItem(
                    value:name,
                    child:Text(name,overflow:TextOverflow.ellipsis)),
                ],
                onChanged:sending?null:(next) {
                  if(next==null)return;
                  setState((){category=next;_resetAnswers();});
                }),
              const SizedBox(height:12),
              const Text('Serão apenas 3 perguntas, uma por vez. '
                'Observe somente de um local seguro. Não se aproxime '
                'de máquinas, fornos, instalações elétricas ou bordas.'),
            ],
            if(step>=1&&step<=3)...[
              Text('Pergunta $step de 3',
                style:const TextStyle(fontWeight:FontWeight.w700)),
              const SizedBox(height:10),
              LinearProgressIndicator(value:answered/3),
              const SizedBox(height:20),
              Text(questions[step-1],style:const TextStyle(
                fontWeight:FontWeight.w700,fontSize:20)),
              const SizedBox(height:14),
              for(final answer in const [
                'Sim','Não','Não sei/não verifiquei',
              ]) Card(
                margin:const EdgeInsets.only(bottom:8),
                child:RadioListTile<String>(
                  key:ValueKey('answer-${step-1}-$answer'),
                  contentPadding:const EdgeInsets.symmetric(
                    horizontal:12,vertical:7),
                  title:Text(answer,style:const TextStyle(fontSize:16)),
                  value:answer,groupValue:answers[step-1],
                  onChanged:sending?null:(next)=>
                    setState(()=>answers[step-1]=next),
                )),
              const SizedBox(height:12),
              ExpansionTile(
                tilePadding:EdgeInsets.zero,
                title:const Text('O que observar com segurança?'),
                children:[
                  Padding(padding:const EdgeInsets.all(12),
                    child:Text(CipaGuidedInspection.help[category] ??
                      'Observe apenas de um lugar seguro.')),
                ],
              ),
              if(answers[step-1]=='Sim')
                const Text('Se perceber perigo imediato, afaste-se '
                  'e avise o responsável. Não tente corrigir.'),
            ],
            if(step==4)...[
              const Text('Confira suas respostas',
                style:TextStyle(fontWeight:FontWeight.w700,fontSize:18)),
              const SizedBox(height:8),
              Text('Local: ${place.text.trim()}'),
              Text('Tema: $category'),
              const Divider(),
              for(var i=0;i<questions.length;i++)...[
                Text(questions[i],
                  style:const TextStyle(fontWeight:FontWeight.w600)),
                Text('Resposta: ${answers[i]}'),
                const SizedBox(height:8),
              ],
              if(answers.contains('Sim'))
                const Text('Uma ou mais situações precisam de avaliação. '
                  'Não se aproxime ou tente corrigir por conta própria.',
                  style:TextStyle(fontWeight:FontWeight.w600)),
              const SizedBox(height:8),
              TextField(controller:observation,maxLength:250,maxLines:3,
                decoration:const InputDecoration(
                  labelText:'Quer acrescentar algo? (opcional)',
                  border:OutlineInputBorder())),
              const Text('A equipe técnica receberá o relato. '
                'As respostas não comprovam conformidade e não encerram '
                'não conformidades. Não inclua nomes ou dados de saúde. '
                'É necessária internet para enviar. ',
                style:TextStyle(fontSize:12)),
            ],
            if(error.isNotEmpty)
              Text(error,style:TextStyle(
                color:Theme.of(context).colorScheme.error)),
          ],
        )));
    final actions=<Widget>[
        TextButton(
          onPressed:sending?null:(){if(widget.embedded){widget.onClose?.call();}else{Navigator.pop(context,false);}},
          child:const Text('Cancelar')),
        if(widget.onSaveDraft!=null)OutlinedButton.icon(onPressed:sending?null:_saveLocal,icon:const Icon(Icons.save_outlined),label:const Text('Salvar offline')),
        if(step>0)OutlinedButton(
          onPressed:sending?null:()=>setState(()=>page=page-1),
          child:const Text('Voltar')),
        if(step<4)FilledButton(
          onPressed:sending||
            (step==0&&place.text.trim().length<2)||
            (step>=1&&answers[step-1]==null)?null:_next,
          child:Text(step==0?'Começar':step==3?
            'Conferir respostas':'Próxima')),
        if(step==4)FilledButton.icon(
          onPressed:sending||answers.any((a)=>a==null)?null:_send,
          icon:const Icon(Icons.send_outlined),
          label:Text(sending?'Enviando...':'Enviar para análise')),
      ];
    if(widget.embedded)return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[const Text('Minha Vistoria CIPA',style:TextStyle(fontWeight:FontWeight.bold)),content,Wrap(spacing:8,runSpacing:8,children:actions)])));
    return AlertDialog(title:const Text('Minha Vistoria CIPA'),content:content,actions:actions);
  }
}
