import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'neon_device_auth_v1.dart';
import 'neon_external_reports_v1.dart';

class NeonCompanyFollowup extends StatefulWidget{
 const NeonCompanyFollowup({super.key,required this.auth,required this.company});
 final NeonDeviceAuth auth;
 final DeviceCompany company;
 @override State<NeonCompanyFollowup> createState()=>_NeonCompanyFollowupState();
}
class _NeonCompanyFollowupState extends State<NeonCompanyFollowup>{
 final site=TextEditingController();
 String priority='',status='',source='';
 DateTimeRange? period;
 Map<String,dynamic>? result;
 Map<String,String> applied={};
 bool busy=false;
 String error='';
 bool get allowed=>const ['admin','tecnico'].contains(widget.auth.profile?.role)&&(widget.auth.profile?.companies.any((c)=>c.id==widget.company.id&&const ['technician','auditar_admin'].contains(c.role))??false);
 @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)load(reset:true);});}
 @override void dispose(){site.dispose();super.dispose();}
 String day(DateTime d)=>d.toIso8601String().split('T').first;
 String statusLabel(dynamic x)=>const {'open':'Pendente','awaiting_validation':'Aguardando validação','resolved':'Resolvida','overdue':'Vencida'}[x]??'Não informado';
 String priorityLabel(dynamic x)=>const {'critical':'Imediata','high':'Alta','medium':'Média','low':'Baixa'}[x]??'Não informada';
 String originLabel(dynamic x)=>x=='external_report'?'Relatório externo':'Vistoria';
 String due(dynamic x){
  if(x is! String||x.isEmpty)return 'Sem prazo definido';
  final d=DateTime.tryParse(x);if(d==null)return 'Prazo não disponível';
  final fortaleza=d.toUtc().subtract(const Duration(hours:3));
  return 'Prazo: '+day(fortaleza);
 }
 Future<void> load({bool reset=false,int offset=0})async{
  if(busy||!allowed)return;
  final query=reset?<String,String>{if(site.text.trim().isNotEmpty)'site':site.text.trim(),if(priority.isNotEmpty)'classification':priority,if(status.isNotEmpty)'status':status,if(source.isNotEmpty)'source':source,if(period!=null)'from':day(period!.start),if(period!=null)'to':day(period!.end)}:{...applied};
  query['offset']=offset.toString();
  setState((){busy=true;error='';result=null;});
  try{
   final r=await widget.auth.companyFollowup(widget.company.id,filters:query);
   if(mounted&&allowed)setState((){applied=query;result=r;});
  }catch(_){if(mounted)setState(()=>error='Não foi possível carregar o acompanhamento. Nenhum dado antigo será exibido.');}
  finally{if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);}}}
 }
 Future<void> dateRange()async{
  final now=DateTime.now();
  final selected=await showDateRangePicker(context:context,firstDate:DateTime(1990),lastDate:now,initialDateRange:period);
  if(!mounted||selected==null)return;
  if(selected.end.difference(selected.start).inDays>730){setState(()=>error='Selecione um intervalo de até 731 dias.');return;}
  setState(()=>period=selected);
 }
 Future<void> reports()async{
  await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>NeonExternalReports(auth:widget.auth,company:widget.company)));
  if(!mounted)return;
  if(!allowed){Navigator.of(context).pop();return;}
  await load(offset:0);
 }
 Future<void> timeline(Map row)async{
  if(busy||!allowed)return;
  setState(()=>busy=true);
  try{
   final d=await widget.auth.findingTimeline(widget.company.id,row['id'] as String);
   if(!mounted||!allowed)return;
   final events=d['events'] as List;
   await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text('Tratativas — '+row['title'].toString()),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    if(d['hasEarlier']==true)const Text('Exibindo até 150 registros recentes.'),
    if(events.isEmpty)const Text('Nenhuma tratativa registrada.'),
    for(final e in events.whereType<Map>())Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(e['author']?.toString()??'Autor',style:const TextStyle(fontWeight:FontWeight.bold)),
     Text(e['at']?.toString()??''),Text(e['message']?.toString()??''),
     if((e['responsible']?.toString()??'').isNotEmpty)Text('Responsável: '+e['responsible'].toString()),
     if((e['dueDate']?.toString()??'').isNotEmpty)Text('Prazo informado: '+e['dueDate'].toString()),
     const Divider(),
    ])),
   ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
  }catch(_){if(mounted)setState(()=>error='Não foi possível carregar o histórico de tratativas.');}
  finally{if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);}}}
 }
 Future<void> actionPlan(Map row)async{
  if(busy||!allowed)return;
  setState((){busy=true;error='';});
  var changed=false;
  try{
   final fid=row['id'] as String;
   final p=await widget.auth.findingAction(widget.company.id,fid);
   if(!mounted||!allowed)return;
   final edit=p['canEdit']==true;
   final responsible=TextEditingController(text:p['responsible']?.toString()??'');
   final action=TextEditingController(text:p['action']?.toString()??p['recommendation']?.toString()??'');
   final reason=TextEditingController();
   final existing=DateTime.tryParse(p['dueAt']?.toString()??'');
   DateTime? deadline;
   if(existing!=null){
    final local=existing.toUtc().subtract(const Duration(hours:3));
    deadline=DateTime(local.year,local.month,local.day);
   }
   final form=GlobalKey<FormState>();
   try{
    final save=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
     title:const Text('Plano de ação'),
     content:SizedBox(width:520,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(row['title'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
      Text(edit?'Defina a ação corretiva, responsável e prazo.':'Consulta somente leitura: ocorrência não está aberta para edição.'),
      TextFormField(controller:responsible,readOnly:!edit,maxLength:120,decoration:const InputDecoration(labelText:'Responsável pela adequação'),validator:(v)=>v==null||v.trim().isEmpty?'Informe o responsável.':null),
      TextFormField(controller:action,readOnly:!edit,maxLength:2000,maxLines:4,decoration:const InputDecoration(labelText:'Ação corretiva'),validator:(v)=>v==null||v.trim().isEmpty?'Informe a ação.':null),
      OutlinedButton.icon(onPressed:!edit?null:()async{
       final picked=await showDatePicker(context:ctx,initialDate:deadline??DateTime.now(),firstDate:DateTime(1990),lastDate:DateTime(2100,12,31));
       if(picked!=null&&ctx.mounted)update(()=>deadline=picked);
      },icon:const Icon(Icons.calendar_today),label:Text(deadline==null?'Definir prazo':'Prazo: '+day(deadline!))),
      if(edit)TextFormField(controller:reason,maxLength:500,maxLines:2,decoration:const InputDecoration(labelText:'Motivo da alteração'),validator:(v)=>v==null||v.trim().length<5?'Informe o motivo (mínimo 5 caracteres).':null),
      const Divider(),
      const Text('Histórico de alterações',style:TextStyle(fontWeight:FontWeight.bold)),
      if((p['history'] as List).isEmpty)const Text('Nenhuma alteração registrada.'),
      for(final h in (p['history'] as List).whereType<Map>())Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Text(h['at'].toString()),Text('Responsável: '+h['responsible'].toString()),Text('Ação: '+h['action'].toString()),Text('Prazo: '+h['dueDate'].toString()),Text('Motivo: '+h['reason'].toString()),const Divider(),
      ])),
     ])))),
     actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Fechar')),
      if(edit)FilledButton(onPressed:(){if(form.currentState?.validate()==true&&deadline!=null)Navigator.pop(ctx,true);else if(deadline==null)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Defina o prazo.')));},child:const Text('Revisar e salvar')),
     ])));
    if(!mounted||!allowed||save!=true||deadline==null)return;
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmar plano de ação?'),content:Text('Responsável: '+responsible.text.trim()+'\nPrazo: '+day(deadline!)+'\nAção: '+action.text.trim()),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
    if(!mounted||!allowed||confirm!=true)return;
    await widget.auth.saveFindingAction(widget.company.id,fid,operationId:const Uuid().v4(),baseRevision:p['revision'] as int,responsible:responsible.text,action:action.text,dueDate:day(deadline!),reason:reason.text,confirmed:true);
    changed=true;
    if(mounted&&allowed)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Plano de ação atualizado.')));
   }finally{responsible.dispose();action.dispose();reason.dispose();}
  }catch(e){if(mounted)setState(()=>error='Não foi possível confirmar o plano. Consulte a ocorrência novamente antes de repetir.');}
  finally{if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);if(changed)await load(offset:0);}}}
 }
 Future<void> corrections(Map row)async{
  if(busy||!allowed)return;
  setState((){busy=true;error='';});
  var changed=false;
  try{
   final fid=row['id'] as String;
   final d=await widget.auth.correctionHistory(widget.company.id,fid);
   if(!mounted||!allowed)return;
   final entries=(d['items'] as List).whereType<Map>().toList();
   final selected=await showDialog<Map>(context:context,builder:(ctx)=>AlertDialog(
    title:const Text('Histórico de adequações'),
    content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
     if(entries.isEmpty)const Text('Nenhuma adequação encaminhada.'),
     for(final e in entries)ListTile(title:Text(e['description'].toString()),subtitle:Text((const {'pending':'Aguardando validação','approved':'Aprovada','rejected':'Rejeitada'}[e['status']]??'')+'\n'+(e['review_reason']?.toString()??'')),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(ctx,e)),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
   if(!mounted||!allowed||selected==null)return;
   final cid=selected['id'] as String;
   final images=<String,Uint8List>{};
   for(final p in (selected['photos'] as List).whereType<Map>()){
    final kind=p['kind'] as String;
    final bytes=await widget.auth.correctionPhoto(widget.company.id,fid,cid,kind);
    final codec=await ui.instantiateImageCodec(bytes);
    try{final frame=await codec.getNextFrame();frame.image.dispose();}finally{codec.dispose();}
    images[kind]=bytes;
   }
   if(!mounted||!allowed)return;
   final canReview=selected['status']=='pending'&&row['status']=='awaiting_validation'&&images.containsKey('after');
   final reason=TextEditingController();
   final String? decision;
   try{
    decision=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
     title:const Text('Conferir adequação'),
     content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(selected['description'].toString()),
      for(final kind in ['before','after'])...[
       const SizedBox(height:12),Text(kind=='before'?'Antes':'Depois',style:const TextStyle(fontWeight:FontWeight.bold)),
       if(images[kind]!=null)Image.memory(images[kind]!,fit:BoxFit.contain,width:480,height:220,errorBuilder:(_,__,___)=>const Text('Não foi possível exibir a fotografia.'))else const Text('Fotografia não enviada nesta adequação.'),
      ],
      if(canReview)...[
       const Text('Confira a evidência e a adequação antes de decidir.'),
       TextField(controller:reason,maxLength:4000,maxLines:3,onChanged:(_)=>update((){}),decoration:const InputDecoration(labelText:'Justificativa (obrigatória ao rejeitar)')),
      ]else if(selected['status']=='pending')const Text('Validação indisponível nesta tela: atualize a ocorrência ou solicite a evidência Depois.'),
     ]))),
     actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar')),
      if(canReview)TextButton(onPressed:reason.text.trim().isEmpty?null:()=>Navigator.pop(ctx,'rejected'),child:const Text('Rejeitar')),
      if(canReview)FilledButton(onPressed:()=>Navigator.pop(ctx,'approved'),child:const Text('Aprovar')),
     ])));
    if(!mounted||!allowed||decision==null)return;
    final confirm=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
     title:Text(decision=='approved'?'Confirmar aprovação?':'Confirmar rejeição?'),
     content:Text(decision=='approved'?'A ocorrência será concluída.':'A pendência será reaberta para nova adequação.'),
     actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
    if(!mounted||!allowed||confirm!=true)return;
    await widget.auth.reviewCorrection(widget.company.id,fid,cid,operationId:const Uuid().v4(),decision:decision,reason:reason.text.trim(),confirmed:true);
    changed=true;
    if(mounted&&allowed)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(decision=='approved'?'Adequação aprovada.':'Adequação rejeitada.')));
   }finally{reason.dispose();}
  }catch(_){if(mounted)setState(()=>error='Não foi possível confirmar a operação. Atualize o histórico antes de tentar novamente.');}
  finally{if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);if(changed)await load(offset:0);}}}
 }
 Widget choice(String label,String value,Map<String,String> choices,ValueChanged<String?> onChange)=>DropdownButtonFormField<String>(value:value,decoration:InputDecoration(labelText:label),items:choices.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:busy?null:onChange);
 Widget stats(Map s)=>Wrap(spacing:8,runSpacing:8,children:[
  for(final entry in const {'total':'Total','open':'Pendentes','overdue':'Vencidas','awaitingValidation':'Em validação','resolved':'Resolvidas','immediate':'Imediatas','possibleRecurrences':'Possíveis reincidências','external':'De relatórios externos'}.entries)
   Chip(label:Text(entry.value+': '+(s[entry.key]?.toString()??'—'))),
 ]);
 Widget item(Map row)=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
  Text(row['title'].toString(),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
  Text(priorityLabel(row['priority'])+' • '+statusLabel(row['status'])),
  Text(originLabel(row['source'])+' • '+(row['site']?.toString()??'Local não informado')),
  Text(due(row['due_at'])),
  if(row['possible_recurrence_visits'] is num&&row['possible_recurrence_visits']>1)Text('Possível reincidência: '+row['possible_recurrence_visits'].toString()+' vistorias no período.'),
  ExpansionTile(tilePadding:EdgeInsets.zero,title:const Text('Detalhes e recomendações'),children:[
   Text(row['description']?.toString()??''),const SizedBox(height:8),
   Text(row['recommendation']?.toString()??'Sem recomendação registrada.'),
  ]),
  TextButton.icon(onPressed:busy?null:()=>actionPlan(row),icon:const Icon(Icons.assignment_outlined),label:const Text('Plano de ação')),
  TextButton.icon(onPressed:busy?null:()=>timeline(row),icon:const Icon(Icons.history),label:const Text('Ver tratativas')),
  TextButton.icon(onPressed:busy?null:()=>corrections(row),icon:const Icon(Icons.fact_check_outlined),label:const Text('Evidências e validação')),
 ])));
 @override Widget build(BuildContext context){
  final r=result,offset=(r?['offset'] as int?)??0,total=(r?['total'] as int?)??0;
  final rows=(r?['items'] as List?)??[];
  return Scaffold(appBar:AppBar(title:const Text('Acompanhamento da empresa')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
   Text(widget.company.name,style:Theme.of(context).textTheme.titleLarge),
   const Text('Vistorias publicadas e relatórios externos. Visão técnica de homologação.'),
   OutlinedButton.icon(onPressed:busy?null:reports,icon:const Icon(Icons.file_open),label:const Text('Relatórios externos')),
   OutlinedButton.icon(onPressed:busy?null:()async{
    await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>NeonCompanyAgenda(auth:widget.auth,company:widget.company)));
    if(mounted&&!allowed)Navigator.of(context).pop();
   },icon:const Icon(Icons.event_note),label:const Text('Agenda de visitas')),
   choice('Prioridade',priority,const {'':'Todas','Imediata':'Imediata','Alta':'Alta','Média':'Média','Baixa':'Baixa'},(v)=>setState(()=>priority=v??'')),
   choice('Situação',status,const {'':'Todas','open':'Pendente','awaiting_validation':'Aguardando validação','resolved':'Resolvida','overdue':'Vencida'},(v)=>setState(()=>status=v??'')),
   choice('Origem',source,const {'':'Todas','inspection':'Vistoria','external_report':'Relatório externo'},(v)=>setState(()=>source=v??'')),
   TextField(controller:site,enabled:!busy,maxLength:500,decoration:const InputDecoration(labelText:'Obra ou setor (nome exato)')),
   OutlinedButton(onPressed:busy?null:dateRange,child:Text(period==null?'Período: últimos 365 dias':day(period!.start)+' até '+day(period!.end))),
   Wrap(spacing:8,children:[
    FilledButton(onPressed:busy?null:()=>load(reset:true),child:const Text('Aplicar filtros')),
    TextButton(onPressed:busy?null:(){setState((){priority='';status='';source='';site.clear();period=null;});load(reset:true);},child:const Text('Limpar filtros')),
   ]),
   if(busy)const LinearProgressIndicator(),
   if(error.isNotEmpty)Text(error),
   if(r!=null)...[
    const Divider(),Text('Período consultado: '+r['from'].toString()+' a '+r['to'].toString()),
    if(r['summary'] is Map)stats(r['summary'] as Map),
    Text('Registros encontrados: '+total.toString()),
    if(rows.isEmpty)const Text('Nenhuma ocorrência no recorte aplicado.'),
    for(final row in rows.whereType<Map>())item(row),
    Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
     TextButton(onPressed:busy||offset==0?null:()=>load(offset:offset-20),child:const Text('Anterior')),
     Text(total==0?'0':(offset+1).toString()+'–'+(offset+rows.length).toString()),
     TextButton(onPressed:busy||offset+20>=total||offset+20>100000?null:()=>load(offset:offset+20),child:const Text('Próxima')),
    ]),
   ],
  ])));
 }
}

class NeonCompanyAgenda extends StatefulWidget{
 const NeonCompanyAgenda({super.key,required this.auth,required this.company});
 final NeonDeviceAuth auth;
 final DeviceCompany company;
 @override State<NeonCompanyAgenda> createState()=>_NeonCompanyAgendaState();
}
class _NeonCompanyAgendaState extends State<NeonCompanyAgenda>{
 bool busy=false;
 String error='',filter='';
 Map<String,dynamic>? agenda;
 bool get allowed=>widget.auth.profile?.companies.any((c)=>c.id==widget.company.id)==true;
 bool get admin=>widget.auth.profile?.globalAdmin==true;
 static const labels={'planned':'Planejada','in_progress':'Em andamento','blocked':'Impedida','done':'Concluída','cancelled':'Cancelada'};
 String stamp(dynamic raw){
  final d=DateTime.tryParse(raw?.toString()??'');
  if(d==null)return 'Não definido';
  final local=d.toUtc().subtract(const Duration(hours:3));
  String two(int n)=>n.toString().padLeft(2,'0');
  return '${two(local.day)}/${two(local.month)}/${local.year} às ${two(local.hour)}:${two(local.minute)}';
 }
 @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)load();});}
 Future<void> load()async{
  if(busy||!allowed)return;
  setState((){busy=true;error='';agenda=null;});
  try{
   final d=await widget.auth.companyAgenda(widget.company.id);
   if(mounted&&allowed)setState(()=>agenda=d);
  }catch(_){if(mounted)setState(()=>error='Não foi possível consultar a agenda.');}
  finally{if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);}}}
 }
 Future<void> createVisit()async{
  if(busy||!allowed||!admin)return;
  setState((){busy=true;error='';});
  var changed=false;
  final title=TextEditingController(),description=TextEditingController();
  try{
   final data=await widget.auth.technicianSupervision();
   if(!mounted||!allowed||!admin)return;
   final technicians=(data['technicians'] as List).whereType<Map>().where((t)=>t['active']==true).toList();
   if(technicians.isEmpty){setState(()=>error='Nenhum técnico ativo disponível.');return;}
   String? technician;
   DateTime? scheduled;
   final form=GlobalKey<FormState>();
   final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
    title:const Text('Agendar visita técnica'),
    content:SizedBox(width:480,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
     Text(widget.company.name),
     const Text('Selecione um técnico ativo vinculado a esta empresa. A Central valida o vínculo antes de gravar.'),
     DropdownButtonFormField<String>(value:technician,isExpanded:true,decoration:const InputDecoration(labelText:'Técnico responsável'),items:[for(final t in technicians)DropdownMenuItem(value:t['id'] as String,child:Text(t['name'].toString(),overflow:TextOverflow.ellipsis))],onChanged:(v)=>update(()=>technician=v),validator:(v)=>v==null?'Selecione o técnico.':null),
     TextFormField(controller:title,maxLength:140,decoration:const InputDecoration(labelText:'Atividade ou visita'),validator:(v)=>(v?.trim().length??0)<4?'Informe a atividade.':null),
     TextFormField(controller:description,maxLength:1800,maxLines:3,decoration:const InputDecoration(labelText:'Orientações para o técnico')),
     OutlinedButton.icon(onPressed:()async{
      final now=DateTime.now().toUtc().subtract(const Duration(hours:3));
      final d=await showDatePicker(context:ctx,initialDate:DateTime(now.year,now.month,now.day),firstDate:DateTime(now.year,now.month,now.day),lastDate:DateTime(now.year+2,12,31));
      if(d==null||!ctx.mounted)return;
      final t=await showTimePicker(context:ctx,initialTime:const TimeOfDay(hour:8,minute:0));
      if(t!=null&&ctx.mounted)update(()=>scheduled=DateTime.utc(d.year,d.month,d.day,t.hour+3,t.minute));
     },icon:const Icon(Icons.calendar_today),label:Text(scheduled==null?'Data e horário (Fortaleza)':stamp(scheduled!.toIso8601String()))),
     if(scheduled!=null)const Text('Horário de Fortaleza (UTC−3).'),
    ])))),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:(){if(form.currentState?.validate()==true&&scheduled!=null)Navigator.pop(ctx,true);},child:const Text('Confirmar agendamento'))])));
   if(!mounted||!allowed||!admin||confirmed!=true||technician==null||scheduled==null)return;
   await widget.auth.createVisit(widget.company.id,technicianId:technician!,title:title.text,description:description.text,scheduledAt:scheduled!,requestId:const Uuid().v4(),confirmed:true);
   changed=true;
  }catch(_){if(mounted)setState(()=>error='Agendamento não confirmado. Verifique o vínculo do técnico e consulte a agenda antes de tentar novamente.');}
  finally{title.dispose();description.dispose();if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);if(changed)await load();}}}
 }
 Future<void> changeStatus(Map task)async{
  if(busy||!allowed)return;
  final options=<String>[
   if(task['status']!='in_progress')'in_progress',
   if(task['status']!='blocked')'blocked',
   'done',if(admin)'cancelled',
  ];
  if(!const ['planned','in_progress','blocked'].contains(task['status']))return;
  final reason=TextEditingController();
  setState((){busy=true;error='';});
  var changed=false;
  try{
   String? selected;
   final form=GlobalKey<FormState>();
   final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
    title:const Text('Atualizar atividade'),
    content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
     Text(task['title'].toString()),
     DropdownButtonFormField<String>(value:selected,decoration:const InputDecoration(labelText:'Nova situação'),items:[for(final x in options)DropdownMenuItem(value:x,child:Text(labels[x]!))],onChanged:(v)=>update(()=>selected=v),validator:(v)=>v==null?'Selecione a situação.':null),
     TextFormField(controller:reason,maxLength:500,maxLines:3,decoration:const InputDecoration(labelText:'Registro ou justificativa'),validator:(v)=>const ['blocked','done'].contains(selected)&&(v?.trim().length??0)<5?'Informe o motivo ou serviço realizado.':null),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:(){if(form.currentState?.validate()==true)Navigator.pop(ctx,true);},child:const Text('Confirmar'))])));
   if(!mounted||!allowed||ok!=true||selected==null)return;
   await widget.auth.updateVisitStatus(widget.company.id,task['id'] as String,status:selected!,reason:reason.text,confirmed:true);
   changed=true;
  }catch(_){if(mounted)setState(()=>error='Alteração não confirmada. Consulte a agenda antes de tentar novamente.');}
  finally{reason.dispose();if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);if(changed)await load();}}}
 }
 @override Widget build(BuildContext context){
  final data=agenda;
  final tasks=(data?['tasks'] as List?)?.whereType<Map>().toList()??<Map>[];
  final visible=tasks.where((t)=>filter.isEmpty||t['status']==filter);
  return Scaffold(appBar:AppBar(title:const Text('Agenda de visitas e atividades')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
   Text(widget.company.name,style:Theme.of(context).textTheme.titleLarge),
   const Text('Agenda da Central — horários de Fortaleza.'),
   if(admin)FilledButton.icon(onPressed:busy?null:createVisit,icon:const Icon(Icons.add),label:const Text('Agendar visita')),
   OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Atualizar agenda')),
   DropdownButtonFormField<String>(value:filter,decoration:const InputDecoration(labelText:'Situação'),items:[const DropdownMenuItem(value:'',child:Text('Todas')),for(final e in labels.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v)=>setState(()=>filter=v??'')),
   if(busy)const LinearProgressIndicator(),
   if(error.isNotEmpty)Text(error),
   if(data!=null&&allowed)...[
    if(data['truncated']==true)const Text('Exibindo os primeiros 300 registros. Totais parciais.'),
    Wrap(spacing:8,children:[for(final e in labels.entries)Chip(label:Text(e.value+': '+tasks.where((t)=>t['status']==e.key).length.toString()))]),
    if(visible.isEmpty)const Text('Nenhuma atividade na situação selecionada.'),
    for(final t in visible)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(t['title'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
     Text(labels[t['status']]??'Não informado'),
     Text('Agendada: '+stamp(t['scheduledAt'])),
     if(t['dueAt']!='')Text('Prazo: '+stamp(t['dueAt'])),
     if((t['description']?.toString()??'').isNotEmpty)Text(t['description'].toString()),
     if((t['lastReason']?.toString()??'').isNotEmpty)Text('Última justificativa: '+t['lastReason'].toString()),
     if(const ['planned','in_progress','blocked'].contains(t['status']))TextButton(onPressed:busy?null:()=>changeStatus(t),child:const Text('Atualizar situação')),
    ]))),
   ],
  ])));
 }
}
