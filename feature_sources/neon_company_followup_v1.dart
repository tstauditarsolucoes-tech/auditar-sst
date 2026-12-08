import 'package:flutter/material.dart';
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
  TextButton.icon(onPressed:busy?null:()=>timeline(row),icon:const Icon(Icons.history),label:const Text('Ver tratativas')),
 ])));
 @override Widget build(BuildContext context){
  final r=result,offset=(r?['offset'] as int?)??0,total=(r?['total'] as int?)??0;
  final rows=(r?['items'] as List?)??[];
  return Scaffold(appBar:AppBar(title:const Text('Acompanhamento da empresa')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
   Text(widget.company.name,style:Theme.of(context).textTheme.titleLarge),
   const Text('Vistorias publicadas e relatórios externos. Visão técnica de homologação.'),
   OutlinedButton.icon(onPressed:busy?null:reports,icon:const Icon(Icons.file_open),label:const Text('Relatórios externos')),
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
