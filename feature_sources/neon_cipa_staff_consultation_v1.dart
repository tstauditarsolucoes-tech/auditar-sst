import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../neon_pilot/neon_original_session_v1.dart';
import '../neon_pilot/neon_device_auth_v1.dart';

/// Consultation opened from the existing company CIPA screen. No local records
/// are imported, no legacy ID is treated as a Neon mandate or member ID.
class NeonCipaStaffConsultation extends StatefulWidget{
 const NeonCipaStaffConsultation({super.key,required this.companyId});
 final String companyId;
 @override State<NeonCipaStaffConsultation> createState()=>_NeonCipaStaffConsultationState();
}
class _NeonCipaStaffConsultationState extends State<NeonCipaStaffConsultation> with WidgetsBindingObserver{
 NeonDeviceAuth? auth;
 String? account,mandate;
 int generation=0;
 bool busy=false,foreground=true;
 String error='',notice='';
 Map<String,dynamic>? editing;
 final worker=TextEditingController(),job=TextEditingController();
 String representation='Empregados';
 bool confirmed=false;
 String? calendarType,calendarId,calendarMember;
 Map<String,dynamic>? calendarRow;
 final calendarTitle=TextEditingController(),calendarStart=TextEditingController(),calendarEnd=TextEditingController(),calendarLocation=TextEditingController(),calendarLink=TextEditingController(),calendarNote=TextEditingController();
 String calendarKind='ordinary',calendarFormat='in_person',calendarSector='Organização e circulação';
 bool calendarConfirmed=false,calendarUncertain=false;
 String newId(){
  final random=Random.secure(),bytes=List<int>.generate(16,(_)=>random.nextInt(256));
  bytes[6]=(bytes[6]&15)|64;bytes[8]=(bytes[8]&63)|128;
  final h=bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
  return [h.substring(0,8),h.substring(8,12),h.substring(12,16),h.substring(16,20),h.substring(20)].join('-');
 }
 void clearCalendar(){
  calendarType=null;calendarId=null;calendarMember=null;calendarRow=null;calendarConfirmed=false;calendarUncertain=false;
  for(final c in [calendarTitle,calendarStart,calendarEnd,calendarLocation,calendarLink,calendarNote]){c.clear();}
 }
 String? reviewType,reviewDecision;
 Map<String,dynamic>? reviewRow,recommendation;
 final reviewNote=TextEditingController();
 bool reviewConfirmed=false;
 Map<String,Uint8List> reviewPhotos={};
 String? photosReport;
 bool photosConfirmed=false;
 bool get currentPhotoPair{
  final o=recommendation?['observation'];
  return o is Map&&o['status']=='Orientado'&&photosReport!=null&&reviewPhotos.length==2&&((recommendation?['reports'] as List?)??[]).whereType<Map>().where((r)=>r['id']==photosReport&&r['review_id']==o['review_id']).length==1;
 }
 void clearPhotos(){
  for(final bytes in reviewPhotos.values){MemoryImage(bytes).evict();}
  reviewPhotos={};photosReport=null;photosConfirmed=false;reviewConfirmed=false;
  if(reviewDecision=='Validado')reviewDecision='Orientado';
 }
 void clearReview(){clearPhotos();reviewType=null;reviewRow=null;recommendation=null;reviewDecision=null;reviewNote.clear();reviewConfirmed=false;}
 String? actionId,actionMeeting;
 Map<String,dynamic>? validatedMinutes;
 final actionTitle=TextEditingController(),actionDescription=TextEditingController(),actionResponsible=TextEditingController(),actionDue=TextEditingController();
 String actionPriority='medium';
 bool actionConfirmed=false,actionUncertain=false;
 void clearAction(){
  actionId=null;actionMeeting=null;validatedMinutes=null;actionConfirmed=false;actionUncertain=false;
  for(final c in [actionTitle,actionDescription,actionResponsible,actionDue]){c.clear();}
 }
 String? accessId;
 bool accessRevoking=false,accessConfirmed=false,accessUncertain=false;
 final accessSubject=TextEditingController(),accessWorker=TextEditingController(),accessJob=TextEditingController(),accessReason=TextEditingController(),accessMember=TextEditingController();
 String accessRole='Titular',accessRepresentation='Empregados';
 static const accountQa=bool.fromEnvironment('SST_CIPA_ACCOUNT_UI_QA',defaultValue:false);
 bool get canManageAccess=>accountQa&&allowed&&auth?.profile?.globalAdmin==true;
 void clearAccess(){
  accessId=null;accessRevoking=false;accessConfirmed=false;accessUncertain=false;
  for(final c in [accessSubject,accessWorker,accessJob,accessReason,accessMember]){c.clear();}
 }
 String? delegationMeeting,delegationMember;
 int? delegationRevision;
 bool delegationConfirmed=false,delegationUncertain=false;
 void clearDelegation(){delegationMeeting=null;delegationMember=null;delegationRevision=null;delegationConfirmed=false;delegationUncertain=false;}
 void clearEditor(){editing=null;worker.clear();job.clear();confirmed=false;clearCalendar();clearReview();clearAction();clearAccess();clearDelegation();}
 List<Map<String,dynamic>> mandates=[];
 Map<String,List<Map<String,dynamic>>> records={};
 static const sections={'member-profiles':'Integrantes','meetings':'Reuniões','work-actions':'Plano de ação','inspection-schedules':'Vistorias programadas'};
 bool get allowed=>mounted&&foreground&&neonOriginalQa&&auth!=null&&identical(auth,NeonOriginalSession.auth)&&account!=null&&auth?.profile?.account==account&&NeonOriginalSession.canAccess(widget.companyId);
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);auth=NeonOriginalSession.auth;account=auth?.profile?.account;}
 @override void dispose(){generation++;WidgetsBinding.instance.removeObserver(this);worker.dispose();job.dispose();reviewNote.dispose();for(final c in [accessSubject,accessWorker,accessJob,accessReason,accessMember]){c.dispose();}clearPhotos();for(final c in [actionTitle,actionDescription,actionResponsible,actionDue]){c.dispose();}for(final c in [calendarTitle,calendarStart,calendarEnd,calendarLocation,calendarLink,calendarNote]){c.dispose();}super.dispose();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(!mounted)return;
  generation++;
  setState((){foreground=state==AppLifecycleState.resumed;busy=false;mandates=[];records={};mandate=null;error='';notice='';clearEditor();});
 }
 Future<void> load({String? selected})async{
  if(busy||!allowed)return;
  final current=++generation;
  setState((){busy=true;error='';notice='';clearEditor();records={};if(selected==null){mandates=[];mandate=null;}else{mandate=selected;}});
  try{
   final session=auth!;
   if(selected==null){
    final result=await session.cipaStaffList(widget.companyId,'mandates');
    if(allowed&&generation==current)setState(()=>mandates=result);
   }else{
    final result=<String,List<Map<String,dynamic>>>{};
    for(final section in sections.keys){
     if(!allowed||generation!=current)return;
     result[section]=await session.cipaStaffList(widget.companyId,section,mandateId:selected);
    }
    if(allowed&&generation==current)setState(()=>records=result);
   }
  }catch(_){if(mounted&&generation==current)setState((){records={};error='Consulta não disponível ou vínculo não autorizado. Nenhum registro foi alterado.';});}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 void editMember(Map<String,dynamic> row){
  if(!allowed||busy||mandate==null||row['active']!=true||row['revision'] is! int)return;
  final role=row['cipa_role'];
  if(!const ['Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado'].contains(role))return;
  setState((){
   clearCalendar();clearReview();clearAction();clearAccess();clearDelegation();editing=row;worker.text=text(row,'worker_id');job.text=text(row,'job_title');
   representation=role=='Membro designado'?'Designado':row['representation']=='Empregador'?'Empregador':'Empregados';
   confirmed=false;error='';notice='';
  });
 }
 Future<void> saveMember()async{
  final row=editing,selected=mandate;
  if(!allowed||busy||!confirmed||row==null||selected==null)return;
  final current=++generation,session=auth!;
  final id=row['member_id'] as String,revision=row['revision'] as int;
  final wid=worker.text.trim(),role=representation,title=job.text.trim();
  setState((){busy=true;error='';notice='';});
  try{
   await session.cipaSaveMemberProfile(widget.companyId,mandateId:selected,memberId:id,baseVersion:revision,workerId:wid,representation:role,jobTitle:title,confirmed:true);
   if(!allowed||generation!=current)return;
   clearEditor();
   setState(()=>notice='Vínculo confirmado pelo servidor.');
   final updated=await session.cipaStaffList(widget.companyId,'member-profiles',mandateId:selected);
   if(allowed&&generation==current)setState(()=>records={...records,'member-profiles':updated});
  }catch(_){
   if(mounted&&generation==current)setState((){confirmed=false;error='Não foi possível confirmar a atualização. Consulte os registros antes de tentar novamente.';});
  }finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Widget memberEditor(){
  final row=editing!;
  final fixed=row['worker_id']!=null;
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   Text('Vínculo de '+text(row,'name'),style:const TextStyle(fontWeight:FontWeight.bold)),
   const Text('Use o identificador exato do trabalhador já cadastrado nesta empresa. A Central verificará o vínculo. Não cria conta nem altera senha.'),
   TextField(controller:worker,readOnly:fixed||busy,maxLength:200,onChanged:(_)=>setState(()=>confirmed=false),decoration:const InputDecoration(labelText:'Identificador do trabalhador')),
   DropdownButtonFormField<String>(value:representation,items:[for(final r in (row['cipa_role']=='Membro designado'?['Designado']:['Empregador','Empregados']))DropdownMenuItem(value:r,child:Text(r))],onChanged:busy?null:(v)=>setState((){if(v!=null)representation=v;confirmed=false;}),decoration:const InputDecoration(labelText:'Representação')),
   TextField(controller:job,enabled:!busy,maxLength:160,onChanged:(_)=>setState(()=>confirmed=false),decoration:const InputDecoration(labelText:'Cargo ou função')),
   CheckboxListTile(value:confirmed,onChanged:busy?null:(v)=>setState(()=>confirmed=v==true),title:const Text('Conferi o integrante, o trabalhador, a empresa e o mandato.')),
   FilledButton(onPressed:busy||!confirmed||worker.text.trim().isEmpty?null:saveMember,child:const Text('Confirmar vínculo')),
   TextButton(onPressed:busy?null:()=>setState(clearEditor),child:const Text('Cancelar')),
  ])));
 }
 List<Map<String,dynamic>> get eligibleMembers=>(records['member-profiles']??[]).where((r)=>r['active']==true&&r['profile_ready']==true).toList();
 String formatTime(Object? raw){
  final dt=DateTime.tryParse(raw?.toString()??'');
  if(dt==null)return '';
  final br=dt.toUtc().subtract(const Duration(hours:3));
  return br.toIso8601String().substring(0,16).replaceFirst('T',' ');
 }
 String timestamp(String input){
  final value=input.trim();
  if(!RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$').hasMatch(value))throw StateError('Data e hora inválidas.');
  final dt=DateTime.tryParse(value.replaceFirst(' ','T')+':00-03:00');
  if(dt==null||formatTime(dt.toIso8601String())!=value)throw StateError('Data e hora inválidas.');
  return value.replaceFirst(' ','T')+':00-03:00';
 }
 void openCalendar(String type,[Map<String,dynamic>? row]){
  if(!allowed||busy||mandate==null||calendarUncertain||row!=null&&(row['status']!='scheduled'||row['revision'] is! int))return;
  setState((){
   clearEditor();calendarType=type;calendarRow=row;calendarId=row==null?newId():row['id'] as String;
   calendarTitle.text=row==null?'Reunião ordinária da CIPA':text(row,'title');
   calendarStart.text=row==null?'':formatTime(row['starts_at']);
   calendarEnd.text=row==null?'':formatTime(row['ends_at']);
   calendarKind=row?['kind']=='extraordinary'?'extraordinary':'ordinary';
   calendarFormat=const ['in_person','online','hybrid'].contains(row?['format'])?row!['format'] as String:'in_person';
   calendarLocation.text=row==null?'':text(row,'location');calendarLink.text=row==null?'':text(row,'meet_url');
   calendarNote.text=row==null?'':text(row,'agenda');
   calendarSector='Organização e circulação';error='';notice='';
  });
 }
 Future<void> saveCalendar({bool cancel=false})async{
  final selected=mandate,type=calendarType,id=calendarId,row=calendarRow;
  if(!allowed||busy||!calendarConfirmed||selected==null||type==null||id==null||calendarUncertain)return;
  final current=++generation,session=auth!;
  setState((){busy=true;error='';notice='';});
  var attempted=false;
  try{
   if(type=='meetings'){
    final start=timestamp(calendarStart.text),end=timestamp(calendarEnd.text);
    attempted=true;
    await session.cipaSaveMeeting(widget.companyId,mandateId:selected,meetingId:id,baseVersion:row?['revision'] as int? ??0,title:calendarTitle.text,startsAt:start,endsAt:end,kind:calendarKind,format:calendarFormat,location:calendarLocation.text,meetUrl:calendarFormat=='in_person'?'':calendarLink.text.trim(),agenda:calendarNote.text,confirmed:true,cancel:cancel);
   }else if(cancel){
    attempted=true;
    await session.cipaCancelInspection(widget.companyId,mandateId:selected,scheduleId:id,baseVersion:row!['revision'] as int,confirmed:true);
   }else{
    final member=calendarMember;
    if(member==null)throw StateError('Selecione o integrante.');
    attempted=true;
    await session.cipaScheduleInspection(widget.companyId,mandateId:selected,scheduleId:id,memberId:member,sector:calendarSector,dueOn:calendarStart.text.trim(),note:calendarNote.text,confirmed:true);
   }
   if(!allowed||generation!=current)return;
   setState((){clearCalendar();notice='Operação confirmada pelo servidor.';});
   final updated=await session.cipaStaffList(widget.companyId,type,mandateId:selected);
   if(allowed&&generation==current)setState(()=>records={...records,type:updated});
  }catch(e){
   if(mounted&&generation==current)setState((){
    calendarConfirmed=false;
    if(attempted&&calendarType!=null)calendarUncertain=true;
    error=attempted?'Operação não confirmada. Atualize o mandato e confira o registro antes de criar novamente.':'Confira os campos de data e integrante.';
   });
  }finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Widget calendarField(TextEditingController c,String label,{int? maxLength,int lines=1})=>TextField(controller:c,enabled:!busy&&!calendarUncertain,maxLength:maxLength,maxLines:lines,onChanged:(_)=>setState(()=>calendarConfirmed=false),decoration:InputDecoration(labelText:label));
 Widget calendarSelect(String label,String value,Map<String,String> options,void Function(String) change)=>DropdownButtonFormField<String>(value:value,items:[for(final e in options.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy||calendarUncertain?null:(v){if(v!=null)setState((){change(v);calendarConfirmed=false;});},decoration:InputDecoration(labelText:label));
 Widget calendarEditor(){
  final meeting=calendarType=='meetings',existing=calendarRow!=null;
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   Text(meeting?'Reunião da CIPA':existing?'Cancelar vistoria':'Programar vistoria',style:const TextStyle(fontWeight:FontWeight.bold)),
   if(meeting)...[
    calendarField(calendarTitle,'Título',maxLength:300),
    const Text('Informe horário de Brasília: AAAA-MM-DD HH:MM.'),
    calendarField(calendarStart,'Início'),calendarField(calendarEnd,'Término'),
    calendarSelect('Tipo',calendarKind,{'ordinary':'Ordinária','extraordinary':'Extraordinária'},(v)=>calendarKind=v),
    calendarSelect('Formato',calendarFormat,{'in_person':'Presencial','online':'Online','hybrid':'Híbrida'},(v)=>calendarFormat=v),
    if(calendarFormat!='online')calendarField(calendarLocation,'Local',maxLength:500),
    if(calendarFormat!='in_person')calendarField(calendarLink,'Link Google Meet'),
    calendarField(calendarNote,'Pauta',maxLength:12000,lines:3),
   ]else if(existing)...[
    Text(text(calendarRow!,'sector')+' — '+text(calendarRow!,'due_on')),
   ]else...[
    DropdownButtonFormField<String>(value:calendarMember,items:[for(final r in eligibleMembers)DropdownMenuItem(value:r['member_id'] as String,child:Text(text(r,'name')))],onChanged:busy||calendarUncertain?null:(v)=>setState((){calendarMember=v;calendarConfirmed=false;}),decoration:const InputDecoration(labelText:'Integrante confirmado')),
    calendarSelect('Setor',calendarSector,{for(final v in NeonDeviceAuth.cipaSectors)v:v},(v)=>calendarSector=v),
    calendarField(calendarStart,'Prazo (AAAA-MM-DD)'),
    calendarField(calendarNote,'Orientação',maxLength:180,lines:2),
   ],
   CheckboxListTile(value:calendarConfirmed,onChanged:busy||calendarUncertain?null:(v)=>setState(()=>calendarConfirmed=v==true),title:const Text('Conferi os dados e autorizo esta operação.')),
   if(meeting||!existing)FilledButton(onPressed:busy||!calendarConfirmed||calendarUncertain?null:()=>saveCalendar(),child:const Text('Salvar agendamento')),
   if(existing)OutlinedButton(onPressed:busy||!calendarConfirmed||calendarUncertain?null:()=>saveCalendar(cancel:true),child:const Text('Cancelar agendamento')),
   TextButton(onPressed:busy?null:calendarUncertain?()=>load(selected:mandate):()=>setState(clearCalendar),child:Text(calendarUncertain?'Consultar registros':'Fechar')),
  ])));
 }
 Future<void> openReview(String type,Map<String,dynamic> row)async{
  if(!allowed||busy||mandate==null||calendarUncertain)return;
  final selected=mandate!,current=++generation;
  setState((){
   clearEditor();reviewType=type;reviewRow=row;error='';notice='';
   reviewDecision=type=='work-actions'?(row['status']=='review_requested'?'return':'cancel'):null;
   busy=type!='work-actions';
  });
  if(type=='work-actions')return;
  try{
   final result=await auth!.cipaReadRecommendation(widget.companyId,mandateId:selected,observationId:row['observation_id'] as String);
   if(!allowed||generation!=current)return;
   setState((){
    recommendation=result;
    final o=result['observation'] as Map;
    reviewDecision=o['status']=='Recebido'?'Em análise':o['status']=='Validado'?null:'Orientado';
   });
  }catch(_){if(mounted&&generation==current)setState((){clearReview();error='Não foi possível consultar a recomendação.';});}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Future<void> saveReview()async{
  final selected=mandate,type=reviewType,row=reviewRow,decision=reviewDecision;
  if(!allowed||busy||selected==null||type==null||row==null||decision==null||!reviewConfirmed)return;
  final current=++generation,session=auth!,note=reviewNote.text.trim();
  setState((){busy=true;error='';notice='';});
  try{
   if(type=='work-actions'){
    await session.cipaReviewAction(widget.companyId,mandateId:selected,actionId:row['id'] as String,baseVersion:row['revision'] as int,decision:decision,reviewNote:note,confirmed:true);
   }else{
    final o=recommendation!['observation'] as Map;
    if(decision=='Validado'){
     if(!currentPhotoPair||!photosConfirmed)throw StateError('Conferência fotográfica obrigatória.');
     await session.cipaValidateCorrection(widget.companyId,mandateId:selected,observationId:o['id'] as String,reviewId:o['review_id'] as String,reportId:photosReport!,viewedPhotos:reviewPhotos,feedback:note,confirmed:true);
    }else{
     await session.cipaOrientObservation(widget.companyId,mandateId:selected,observationId:o['id'] as String,expectedReviewId:o['review_id'] as String?,status:decision,feedback:note,confirmed:true);
    }
   }
   if(!allowed||generation!=current)return;
   setState((){clearReview();notice='Parecer registrado pelo servidor.';});
   final updated=await session.cipaStaffList(widget.companyId,type,mandateId:selected);
   if(allowed&&generation==current)setState(()=>records={...records,type:updated});
  }catch(_){if(mounted&&generation==current)setState((){clearReview();error='Resultado não confirmado. Atualize o mandato antes de emitir novo parecer.';});}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Widget reviewEditor(){
  final action=reviewType=='work-actions',row=reviewRow!;
  final o=recommendation?['observation'] as Map?;
  final options=action?(row['status']=='review_requested'?{'return':'Solicitar ajuste','verify':'Validar ação','cancel':'Cancelar ação'}:{'cancel':'Cancelar ação'}):(o?['status']=='Recebido'?{'Em análise':'Em análise','Orientado':'Emitir orientação'}:o?['status']=='Validado'?<String,String>{}:{'Orientado':'Emitir orientação',if(currentPhotoPair&&photosConfirmed)'Validado':'Validar adequação'});
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   Text(action?'Revisão do plano de ação':'Recomendação técnica',style:const TextStyle(fontWeight:FontWeight.bold)),
   if(action)...[
    Text(text(row,'title')),Text(text(row,'description')),Text('Evidência do integrante: '+text(row,'evidence_note')),
   ]else if(o!=null)...[
    Text('Local: '+(o['location']??'').toString()),Text((o['detail']??'').toString()),Text('Situação: '+(o['status']??'').toString()),
    if(o['feedback']!=null)Text('Orientação anterior: '+o['feedback'].toString()),
    for(final report in (recommendation!['reports'] as List).whereType<Map>())...[
     const Divider(),Text('Antes: '+(report['before_note']??'').toString()),Text('Depois: '+(report['after_note']??'').toString()),
     OutlinedButton.icon(onPressed:busy?null:()=>viewPhotos(report),icon:const Icon(Icons.photo_library_outlined),label:const Text('Consultar fotos antes e depois')),
     if(photosReport==report['id'])for(final phase in ['before','after'])...[
      Text(phase=='before'?'Antes':'Depois'),
      if(reviewPhotos[phase]!=null)Image.memory(reviewPhotos[phase]!,fit:BoxFit.contain,height:260,errorBuilder:(_,__,___)=>const Text('Não foi possível exibir esta imagem.')),
     ],
    ],
    if(currentPhotoPair)CheckboxListTile(value:photosConfirmed,onChanged:busy?null:(v)=>setState((){photosConfirmed=v==true;reviewConfirmed=false;if(!photosConfirmed&&reviewDecision=='Validado')reviewDecision='Orientado';}),title:const Text('Conferi visualmente as duas fotos do relato atual e a adequação realizada.')),
    const Text('A validação exige o par de fotos da orientação atual e confirmação técnica. Se a evidência for insuficiente, emita nova orientação.'),
   ],
   if(reviewDecision!=null&&options.containsKey(reviewDecision))...[
    DropdownButtonFormField<String>(value:reviewDecision,items:[for(final e in options.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v)=>setState((){reviewDecision=v;reviewConfirmed=false;}),decoration:const InputDecoration(labelText:'Decisão técnica')),
    TextField(controller:reviewNote,enabled:!busy,maxLength:action?4000:1600,maxLines:3,onChanged:(_)=>setState(()=>reviewConfirmed=false),decoration:const InputDecoration(labelText:'Parecer e justificativa')),
    CheckboxListTile(value:reviewConfirmed,onChanged:busy?null:(v)=>setState(()=>reviewConfirmed=v==true),title:const Text('Conferi a situação e confirmo meu parecer.')),
    FilledButton(onPressed:busy||!reviewConfirmed||reviewNote.text.trim().length<(action?1:8)?null:saveReview,child:const Text('Registrar parecer')),
   ],
   TextButton(onPressed:busy?null:()=>setState(clearReview),child:const Text('Fechar')),
  ])));
 }
 Future<void> viewPhotos(Map report)async{
  final selected=mandate,row=reviewRow;
  if(!allowed||busy||selected==null||row==null||report['id'] is! String)return;
  final current=++generation,reportId=report['id'] as String;
  setState((){busy=true;clearPhotos();error='';});
  try{
   final pair=await auth!.cipaCorrectionPhotoPair(widget.companyId,mandateId:selected,observationId:row['observation_id'] as String,reportId:reportId);
   for(final bytes in pair.values){
    final codec=await ui.instantiateImageCodec(bytes);
    try{final frame=await codec.getNextFrame();frame.image.dispose();}finally{codec.dispose();}
    if(!allowed||generation!=current)return;
   }
   if(allowed&&generation==current)setState((){reviewPhotos=pair;photosReport=reportId;});
  }catch(_){if(mounted&&generation==current)setState(()=>error='Par de fotografias indisponível ou integridade não confirmada.');}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Future<void> openAction(Map<String,dynamic> row)async{
  if(!allowed||busy||mandate==null||calendarUncertain||actionUncertain||row['status']!='held')return;
  final selected=mandate!,current=++generation,meetingId=row['id'] as String;
  setState((){clearEditor();busy=true;error='';notice='';});
  try{
   final minutes=await auth!.cipaReadValidatedMinutes(widget.companyId,mandateId:selected,meetingId:meetingId);
   if(allowed&&generation==current)setState((){actionId=newId();actionMeeting=meetingId;validatedMinutes=minutes;actionPriority='medium';});
  }catch(_){if(mounted&&generation==current)setState(()=>error='A reunião ainda não tem ata validada acessível nesta homologação.');}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Future<void> saveAction()async{
  final selected=mandate,id=actionId,meetingId=actionMeeting,minutes=validatedMinutes;
  if(!allowed||busy||!actionConfirmed||actionUncertain||selected==null||id==null||meetingId==null||minutes==null)return;
  final current=++generation,session=auth!;
  setState((){busy=true;error='';notice='';});
  try{
   await session.cipaCreateAction(widget.companyId,mandateId:selected,actionId:id,meetingId:meetingId,minutesRevision:minutes['revision'] as int,title:actionTitle.text,description:actionDescription.text,responsible:actionResponsible.text,dueOn:actionDue.text.trim(),priority:actionPriority,confirmed:true);
   if(!allowed||generation!=current)return;
   setState((){clearAction();notice='Ação vinculada à ata e confirmada pelo servidor.';});
   final updated=await session.cipaStaffList(widget.companyId,'work-actions',mandateId:selected);
   if(allowed&&generation==current)setState(()=>records={...records,'work-actions':updated});
  }catch(_){if(mounted&&generation==current)setState((){actionConfirmed=false;actionUncertain=actionId!=null;error='Ação não confirmada. Atualize o mandato e confira o plano antes de repetir.';});}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Widget actionField(TextEditingController c,String label,int length,{int lines=1})=>TextField(controller:c,enabled:!busy&&!actionUncertain,maxLength:length,maxLines:lines,onChanged:(_)=>setState(()=>actionConfirmed=false),decoration:InputDecoration(labelText:label));
 Widget actionEditor()=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  const Text('Nova ação vinculada à ata validada',style:TextStyle(fontWeight:FontWeight.bold)),
  Text('Revisão da ata: '+validatedMinutes!['revision'].toString()),
  ExpansionTile(title:const Text('Consultar ata validada'),children:[SelectableText(validatedMinutes!['content'] as String)]),
  actionField(actionTitle,'Título',300),actionField(actionDescription,'Descrição da ação',6000,lines:3),actionField(actionResponsible,'Responsável',200),actionField(actionDue,'Prazo (AAAA-MM-DD)',10),
  DropdownButtonFormField<String>(value:actionPriority,items:[for(final e in {'low':'Baixa','medium':'Média','high':'Alta','urgent':'Imediata'}.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy||actionUncertain?null:(v)=>setState((){if(v!=null)actionPriority=v;actionConfirmed=false;}),decoration:const InputDecoration(labelText:'Prioridade')),
  CheckboxListTile(value:actionConfirmed,onChanged:busy||actionUncertain?null:(v)=>setState(()=>actionConfirmed=v==true),title:const Text('Conferi a ata, responsável e prazo.')),
  FilledButton(onPressed:busy||actionUncertain||!actionConfirmed?null:saveAction,child:const Text('Criar ação')),
  TextButton(onPressed:busy?null:actionUncertain?()=>load(selected:mandate):()=>setState(clearAction),child:Text(actionUncertain?'Consultar plano':'Fechar')),
 ])));
 void openAccess([Map<String,dynamic>? row]){
  if(!canManageAccess||busy||mandate==null||accessUncertain)return;
  setState((){
   clearEditor();accessId=row==null?'new':row['member_id'] as String;accessRevoking=row!=null;
   if(row!=null)accessMember.text=accessId!;
   accessRole='Titular';accessRepresentation='Empregados';error='';notice='';
  });
 }
 Future<void> saveAccess()async{
  final selected=mandate,member=accessMember.text.trim(),revoke=accessRevoking;
  if(!canManageAccess||busy||!accessConfirmed||accessUncertain||selected==null||accessId==null)return;
  final current=++generation,session=auth!;
  setState((){busy=true;error='';notice='';});
  try{
   if(revoke){
    await session.cipaRevokeMemberAccess(widget.companyId,mandateId:selected,memberId:member,reason:accessReason.text,confirmed:true);
   }else{
    await session.cipaActivateMemberAccess(widget.companyId,mandateId:selected,memberId:member,subject:accessSubject.text.trim(),workerId:accessWorker.text.trim(),role:accessRole,representation:accessRepresentation,jobTitle:accessJob.text,confirmed:true);
   }
   if(!allowed||generation!=current)return;
   setState((){clearAccess();notice=revoke?'Vínculo revogado. Histórico preservado.':'Vínculo exclusivo Minha CIPA confirmado pelo servidor.';});
   final updated=await session.cipaStaffList(widget.companyId,'member-profiles',mandateId:selected);
   if(allowed&&generation==current)setState(()=>records={...records,'member-profiles':updated});
  }catch(_){if(mounted&&generation==current)setState((){accessConfirmed=false;accessUncertain=accessId!=null;error='Operação não confirmada. Consulte os integrantes antes de repetir; a API pode estar bloqueada para homologação.';});}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Widget accessField(TextEditingController c,String label,int length,{bool locked=false})=>TextField(controller:c,readOnly:locked,enabled:!busy&&!accessUncertain,maxLength:length,onChanged:(_)=>setState(()=>accessConfirmed=false),decoration:InputDecoration(labelText:label));
 Widget accessEditor()=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Text(accessRevoking?'Revogar acesso Minha CIPA':'Ativar integrante — homologação',style:const TextStyle(fontWeight:FontWeight.bold)),
  const Text('Somente ADM autorizado. Não cria conta no provedor, não define senha e não concede acesso ao SST.'),
  accessField(accessMember,'Identificador do vínculo autorizado para QA',36,locked:accessRevoking),
  if(accessRevoking)accessField(accessReason,'Motivo da revogação (histórico preservado)',500)else...[
   accessField(accessSubject,'UUID da conta Neon Auth já verificada',36),
   accessField(accessWorker,'Identificador do trabalhador cadastrado',200),
   DropdownButtonFormField<String>(value:accessRole,items:[for(final role in ['Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado'])DropdownMenuItem(value:role,child:Text(role))],onChanged:busy||accessUncertain?null:(v)=>setState((){if(v!=null){accessRole=v;accessRepresentation=v=='Membro designado'?'Designado':'Empregados';}accessConfirmed=false;}),decoration:const InputDecoration(labelText:'Função na CIPA')),
   DropdownButtonFormField<String>(key:ValueKey(accessRole),value:accessRepresentation,items:[for(final v in (accessRole=='Membro designado'?['Designado']:['Empregador','Empregados']))DropdownMenuItem(value:v,child:Text(v))],onChanged:busy||accessUncertain?null:(v)=>setState((){if(v!=null)accessRepresentation=v;accessConfirmed=false;}),decoration:const InputDecoration(labelText:'Representação')),
   accessField(accessJob,'Cargo',160),
  ],
  CheckboxListTile(value:accessConfirmed,onChanged:busy||accessUncertain?null:(v)=>setState(()=>accessConfirmed=v==true),title:const Text('Conferi a identidade, o trabalhador, a empresa e o mandato; autorizo a operação.')),
  FilledButton(onPressed:busy||accessUncertain||!accessConfirmed?null:saveAccess,child:Text(accessRevoking?'Revogar acesso':'Ativar vínculo')),
  TextButton(onPressed:busy?null:accessUncertain?()=>load(selected:mandate):()=>setState(clearAccess),child:Text(accessUncertain?'Consultar integrantes':'Fechar')),
 ])));
 Future<void> openDelegation(Map<String,dynamic> row)async{
  if(!allowed||busy||mandate==null||delegationUncertain||calendarUncertain||row['status']!='scheduled')return;
  final current=++generation,selected=mandate!,meeting=row['id'] as String;
  setState((){clearEditor();busy=true;error='';notice='';});
  try{
   final r=await auth!.cipaReadAttendanceValidator(widget.companyId,mandateId:selected,meetingId:meeting);
   if(!allowed||generation!=current)return;
   setState((){
    delegationMeeting=meeting;delegationRevision=r['revision'] as int;
    final member=r['memberId'];
    if(eligibleMembers.any((x)=>x['member_id']==member))delegationMember=member as String;
   });
  }catch(_){if(mounted&&generation==current)setState(()=>error='Designação não disponível nesta reunião.');}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Future<void> saveDelegation()async{
  final selected=mandate,meeting=delegationMeeting,member=delegationMember,revision=delegationRevision;
  if(!allowed||busy||!delegationConfirmed||delegationUncertain||selected==null||meeting==null||member==null||revision==null)return;
  final current=++generation;
  setState((){busy=true;error='';notice='';});
  try{
   await auth!.cipaAssignAttendanceValidator(widget.companyId,mandateId:selected,meetingId:meeting,memberId:member,baseVersion:revision,confirmed:true);
   if(allowed&&generation==current)setState((){clearDelegation();notice='Integrante responsável confirmado. Ele poderá confirmar a realização, presença e ata conforme as regras do servidor.';});
  }catch(_){if(mounted&&generation==current)setState((){delegationConfirmed=false;delegationUncertain=true;error='Designação não confirmada. Consulte novamente antes de repetir.';});}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Widget delegationEditor()=>Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  const Text('Designar integrante responsável pela reunião',style:TextStyle(fontWeight:FontWeight.bold)),
  const Text('Somente o integrante designado poderá confirmar a realização, registrar presenças e validar a ata. O técnico não confirma pelo membro.'),
  DropdownButtonFormField<String>(value:delegationMember,items:[for(final r in eligibleMembers)DropdownMenuItem(value:r['member_id'] as String,child:Text(text(r,'name')))],onChanged:busy||delegationUncertain?null:(v)=>setState((){delegationMember=v;delegationConfirmed=false;}),decoration:const InputDecoration(labelText:'Integrante confirmado')),
  CheckboxListTile(value:delegationConfirmed,onChanged:busy||delegationUncertain?null:(v)=>setState(()=>delegationConfirmed=v==true),title:const Text('Confirmo a designação deste integrante.')),
  FilledButton(onPressed:busy||delegationUncertain||!delegationConfirmed||delegationMember==null?null:saveDelegation,child:const Text('Salvar designação')),
  TextButton(onPressed:busy?null:delegationUncertain?()=>load(selected:mandate):()=>setState(clearDelegation),child:Text(delegationUncertain?'Consultar reunião':'Fechar')),
 ])));
 String text(Map<String,dynamic> row,String field)=>row[field]?.toString()??'';
 Widget section(String key,List<Map<String,dynamic>> items)=>Card(child:ExpansionTile(
  title:Text(sections[key]!),subtitle:Text('${items.length} registro(s)'),
  children:[
   if(key=='member-profiles'&&canManageAccess)TextButton.icon(onPressed:busy||accessUncertain?null:()=>openAccess(),icon:const Icon(Icons.person_add_alt_1),label:const Text('Ativar integrante (QA)')),
   if(key=='meetings'||key=='inspection-schedules')TextButton.icon(onPressed:busy||calendarUncertain||(key=='inspection-schedules'&&eligibleMembers.isEmpty)?null:()=>openCalendar(key),icon:const Icon(Icons.add),label:Text(key=='meetings'?'Nova reunião':'Programar vistoria')),
   if(items.isEmpty)const ListTile(title:Text('Nenhum registro liberado.')),
   for(final row in items)ListTile(
    title:Text(key=='member-profiles'?text(row,'name'):key=='inspection-schedules'?text(row,'sector'):text(row,'title')),
    trailing:key=='member-profiles'&&row['active']==true?Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Editar vínculo',onPressed:busy||calendarUncertain||accessUncertain?null:()=>editMember(row),icon:const Icon(Icons.edit_outlined)),if(canManageAccess)IconButton(tooltip:'Revogar acesso',onPressed:busy||accessUncertain?null:()=>openAccess(row),icon:const Icon(Icons.person_off_outlined))]):const ['meetings','inspection-schedules'].contains(key)&&row['status']=='scheduled'?Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Gerenciar agendamento',onPressed:busy||calendarUncertain?null:()=>openCalendar(key,row),icon:const Icon(Icons.edit_calendar_outlined)),if(key=='meetings')IconButton(tooltip:'Designar integrante responsável',onPressed:busy||delegationUncertain||eligibleMembers.isEmpty?null:()=>openDelegation(row),icon:const Icon(Icons.person_pin_circle_outlined))]):key=='meetings'&&row['status']=='held'?IconButton(tooltip:'Consultar ata e criar ação',onPressed:busy||actionUncertain?null:()=>openAction(row),icon:const Icon(Icons.playlist_add)):key=='work-actions'&&const ['open','in_progress','review_requested'].contains(row['status'])||key=='inspection-schedules'&&row['status']=='submitted'&&row['observation_id'] is String?IconButton(tooltip:'Revisão técnica',onPressed:busy||calendarUncertain?null:()=>openReview(key,row),icon:const Icon(Icons.fact_check_outlined)):null,
    subtitle:Text(key=='member-profiles'?[text(row,'cipa_role'),row['profile_ready']==true?'Perfil confirmado':'Perfil pendente'].join(' • '):[text(row,'status'),text(row,'due_on'),text(row,'starts_at')].where((s)=>s.isNotEmpty).join(' • ')),
   )]));
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('Minha CIPA — consulta Neon')),
  body:!allowed?const Center(child:Text('Sessão técnica indisponível.')):
   ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Consulta, vínculos e agendamentos em homologação. A presença e a validação da ata continuam com o integrante responsável.'),
    OutlinedButton.icon(onPressed:busy?null:()=>load(),icon:const Icon(Icons.refresh),label:const Text('Consultar mandatos')),
    if(busy)const LinearProgressIndicator(),
    if(error.isNotEmpty)Text(error),
    if(notice.isNotEmpty)Text(notice),
    if(editing!=null)memberEditor(),
    if(calendarType!=null)calendarEditor(),
    if(reviewType!=null)reviewEditor(),
    if(actionId!=null)actionEditor(),
    if(accessId!=null&&canManageAccess)accessEditor(),
    if(delegationMeeting!=null)delegationEditor(),
    for(final row in mandates)RadioListTile<String>(value:row['id'] as String,groupValue:mandate,onChanged:busy?null:(id){if(id!=null)load(selected:id);},title:Text(text(row,'title')),subtitle:Text([text(row,'starts_on'),text(row,'ends_on'),text(row,'status')].join(' • '))),
    for(final e in records.entries)section(e.key,e.value),
   ]));
}
