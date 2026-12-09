import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/neon_cipa_member_api.dart';
import '../services/neon_cipa_minutes_draft.dart';

/// Inline editor: private data is disposed with the authenticated portal.
class NeonCipaMeetingEditor extends StatefulWidget{
 const NeonCipaMeetingEditor({super.key,required this.api,required this.meetingId});
 final NeonCipaMemberApi api;
 final String meetingId;
 @override
 State<NeonCipaMeetingEditor> createState()=>_NeonCipaMeetingEditorState();
}
class _NeonCipaMeetingEditorState extends State<NeonCipaMeetingEditor>{
 Map<String,dynamic>? attendance,minutes;
 final content=TextEditingController(),note=TextEditingController();
 String? selected;
 String status='present',participation='in_person',message='';
 bool busy=false,dirty=false,confirmed=false,heldConfirmed=false,localConflict=false;
 final localStore=const NeonCipaMinutesDraftStore();
 int? draftBase,attendanceBase;
 bool attendanceDirty=false,attendanceConflict=false,attendanceUnreadable=false;
 bool attendanceScope(String key,int generation){
  try{return mounted&&widget.api.hasSession&&widget.api.sessionGeneration==generation&&widget.api.attendanceDraftKey(widget.meetingId)==key;}
  catch(_){return false;}
 }
 int memberRevision(String id)=>record(id)?['revision'] as int? ??0;
 Future<void> saveAttendanceLocal(String part)async{
  final key=widget.api.attendanceDraftKey(widget.meetingId),generation=widget.api.sessionGeneration;
  final member=selected,base=attendanceBase;
  if(member==null||base==null||attendanceConflict||attendanceUnreadable||locked||!held||memberRevision(member)!=base)throw StateError('Confira a versão da presença.');
  await localStore.write(key,NeonCipaMinutesDraft(base,jsonEncode({'member':member,'status':status,'participation':part,'note':note.text})));
  if(attendanceScope(key,generation))setState(()=>message='Presença salva neste dispositivo. Ainda não registrada.');
 }
 Future<void> discardAttendance()async{
  final key=widget.api.attendanceDraftKey(widget.meetingId),generation=widget.api.sessionGeneration;
  if(localSupported)await localStore.remove(key);
  if(attendanceScope(key,generation))setState((){selected=null;attendanceBase=null;attendanceDirty=false;attendanceConflict=false;attendanceUnreadable=false;note.clear();});
 }
 Future<void> submitAttendance(String part)async{
  final key=widget.api.attendanceDraftKey(widget.meetingId),generation=widget.api.sessionGeneration;
  final member=selected,base=attendanceBase,chosenStatus=status,chosenNote=note.text;
  if(member==null||base==null||attendanceConflict||attendanceUnreadable||!held||locked)throw StateError('Confira a presença.');
  if(localSupported)await saveAttendanceLocal(part);
  if(!attendanceScope(key,generation))return;
  final latest=await widget.api.meetingAttendance(widget.meetingId);
  if(!attendanceScope(key,generation))return;
  final latestMinutes=await widget.api.meetingMinutes(widget.meetingId);
  if(!attendanceScope(key,generation))return;
  final latestItem=latestMinutes['item'];
  final matching=rows(latest['recorded']).where((r)=>r['member_id']==member).toList();
  final rev=matching.isEmpty?0:matching.single['revision'];
  if(latest['meetingStatus']!='held'||(latestItem is Map&&latestItem['status']=='validated')||!rows(latest['roster']).any((r)=>r['id']==member)||rev!=base){
   setState((){attendanceConflict=true;message='Presença ou reunião alterada. Rascunho preservado sem envio.';});return;
  }
  await widget.api.saveAttendance(widget.meetingId,member,base,chosenStatus,part,chosenNote);
  if(!attendanceScope(key,generation))return;
  if(localSupported){
   try{await localStore.remove(key);}catch(_){if(attendanceScope(key,generation))setState((){attendanceConflict=true;message='Presença registrada, mas a cópia local não foi removida. Não reenvie.';});return;}
  }
  if(attendanceScope(key,generation)){
   setState((){attendanceDirty=false;attendanceConflict=false;selected=null;attendanceBase=null;});
   await load(preserveDraft:dirty);
  }
 }
 bool get localSupported=>NeonCipaMinutesDraftStore.supported;
 bool sameScope(String key){
  try{return mounted&&widget.api.hasSession&&widget.api.minutesDraftKey(widget.meetingId)==key;}
  catch(_){return false;}
 }
 Future<void> saveLocal()async{
  final key=widget.api.minutesDraftKey(widget.meetingId);
  final base=draftBase;
  if(base==null||localConflict||!dirty||locked)throw StateError('Confira a versão da ata.');
  await localStore.write(key,NeonCipaMinutesDraft(base,content.text));
  if(sameScope(key))setState(()=>message='Rascunho protegido neste dispositivo. Ainda não enviado.');
 }
 Future<void> discardLocal()async{
  final key=widget.api.minutesDraftKey(widget.meetingId);
  if(localSupported)await localStore.remove(key);
  if(sameScope(key))await load();
 }
 Future<void> submitMinutes()async{
  final key=widget.api.minutesDraftKey(widget.meetingId);
  final base=draftBase;
  final text=content.text;
  if(base==null||localConflict||base!=minutes?['revision'])throw StateError('Versão alterada. Não foi sobrescrita.');
  if(localSupported)await localStore.write(key,NeonCipaMinutesDraft(base,text));
  if(!sameScope(key))return;
  await widget.api.saveMinutes(widget.meetingId,base,text);
  if(!sameScope(key))return;
  if(localSupported){
   try{await localStore.remove(key);}catch(_){
    if(sameScope(key))setState((){localConflict=true;message='Ata enviada, mas a cópia local não pôde ser removida. Confira a versão antes de continuar.';});
    return;
   }
  }
  await load();
 }
 @override
 void dispose(){content.dispose();note.dispose();super.dispose();}
 List<Map<String,dynamic>> rows(Object? raw)=>raw is List?raw.whereType<Map>().map((r)=>Map<String,dynamic>.from(r)).toList():[];
 Map<String,dynamic>? get item{
  final raw=minutes?['item'];return raw is Map?Map<String,dynamic>.from(raw):null;
 }
 bool get locked=>item?['status']=='validated';
 bool get held=>attendance?['meetingStatus']=='held';
 Map<String,dynamic>? record(String id){
  for(final r in rows(attendance?['recorded'])){if(r['member_id']==id)return r;}return null;
 }
 Future<void> run(Future<void> Function() action)async{
  if(busy||!widget.api.hasSession)return;
  setState((){busy=true;message='';confirmed=false;heldConfirmed=false;});
  try{await action();}
  catch(e){if(mounted){setState(()=>message=e is StateError?e.message.toString():'Não foi possível concluir. Atualize e confira o registro.');}}
  finally{if(mounted){setState(()=>busy=false);}}
 }
 Future<void> load({bool preserveDraft=false})async{
  final generation=widget.api.sessionGeneration;
  final a=await widget.api.meetingAttendance(widget.meetingId);
  final m=await widget.api.meetingMinutes(widget.meetingId);
  if(!mounted||!widget.api.hasSession)return;
  final key=widget.api.minutesDraftKey(widget.meetingId);
  final revision=m['revision'] as int;
  final raw=m['item'];
  final isLocked=raw is Map&&raw['status']=='validated';
  NeonCipaMinutesDraft? saved;
  String warning='';
  if(!preserveDraft&&localSupported){
   try{saved=await localStore.read(key);}catch(_){warning='Não foi possível recuperar o rascunho protegido.';}
  }
  final attendanceKey=widget.api.attendanceDraftKey(widget.meetingId);
  NeonCipaMinutesDraft? savedAttendance;
  Map<String,dynamic>? draftAttendance;
  bool unreadable=false;
  if(localSupported){
   try{
    savedAttendance=await localStore.read(attendanceKey);
    if(savedAttendance!=null){
     final data=jsonDecode(savedAttendance.content);
     if(data is! Map<String,dynamic>||data['member'] is! String||!['present','absent','justified'].contains(data['status'])||!['in_person','online','none'].contains(data['participation'])||data['note'] is! String||(data['note'] as String).length>1000)throw StateError('Rascunho de presença inválido.');
     draftAttendance=data;
    }
   }catch(_){unreadable=true;}
  }
  if(!sameScope(key)||!attendanceScope(attendanceKey,generation))return;
  setState((){
   attendance=a;minutes=m;selected=null;note.clear();confirmed=false;heldConfirmed=false;
   attendanceBase=null;attendanceDirty=false;attendanceConflict=false;attendanceUnreadable=unreadable;
   if(savedAttendance!=null&&draftAttendance!=null){
    final member=draftAttendance['member'] as String;
    final allowed=rows(a['roster']).any((r)=>r['id']==member);
    attendanceConflict=!allowed||isLocked||a['meetingStatus']!='held'||memberRevision(member)!=savedAttendance.revision;
    attendanceDirty=true;
    if(allowed&&!isLocked){selected=member;attendanceBase=savedAttendance.revision;status=draftAttendance['status'] as String;participation=draftAttendance['participation'] as String;note.text=draftAttendance['note'] as String;}
   }
   if(!preserveDraft){
    draftBase=saved?.revision??revision;
    localConflict=saved!=null&&(!saved.matches(revision)||isLocked);
    content.text=saved!=null&&!isLocked?saved.content:item?['content']?.toString()??'';
    dirty=saved!=null&&!isLocked;
    message=localConflict?'Existe um rascunho de outra versão. Não será enviado automaticamente. Confira a ata atual antes de descartar.':warning.isNotEmpty?warning:saved!=null?'Rascunho local recuperado. Ainda não enviado.':'';
   }else if(draftBase!=revision){localConflict=true;message='A versão mudou. O rascunho foi preservado e o envio bloqueado.';}
  });
 }
 void selectMember(String? id){
  if(id==null||attendanceDirty||attendanceConflict||attendanceUnreadable)return;
  final r=record(id);
  setState((){
   selected=id;attendanceBase=memberRevision(id);status=r?['status']?.toString()??'present';
   participation=r?['participation']?.toString()??'in_person';
   note.text=r?['note']?.toString()??'';confirmed=false;
  });
 }
 String statusLabel(String s)=>const {'present':'Presente','absent':'Ausente','justified':'Falta justificada'}[s]??'Não registrado';
 @override
 Widget build(BuildContext context){
  final a=attendance,m=minutes,roster=rows(a?['roster']);
  final snapshot=m?['attendance'];final meeting=snapshot is Map?snapshot['meeting']:null;
  final format=meeting is Map?meeting['format']:'';
  final parts=<String>[if(format!='online')'in_person',if(format!='in_person')'online'];
  final actualPart=parts.contains(participation)?participation:parts.first;
  final canSave=held&&!locked&&!busy&&widget.api.hasSession;
  final canValidate=canSave&&!dirty&&!localConflict&&!attendanceDirty&&!attendanceConflict&&!attendanceUnreadable&&m?['canValidate']==true&&item?['status']=='draft';
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
   crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('Responsável pela reunião',style:TextStyle(fontWeight:FontWeight.bold)),
    const Text('Confira os participantes e elabore a ata. Ciência do aviso não comprova presença.'),
    OutlinedButton.icon(onPressed:busy||dirty||attendanceDirty?null:()=>run(()=>load()),icon:const Icon(Icons.refresh),label:Text(a==null?'Abrir presença e ata':'Atualizar registros')),
    if(busy)const LinearProgressIndicator(),
    if(message.isNotEmpty)Text(message),
    if(a!=null&&m!=null)...[
     Text('Situação: '+(held?'Realizada':a['meetingStatus']=='cancelled'?'Cancelada':'Agendada')),
     if(a['meetingStatus']=='scheduled')...[
      CheckboxListTile(value:heldConfirmed,onChanged:busy?null:(v)=>setState(()=>heldConfirmed=v==true),
       title:const Text('Confirmo que a reunião aconteceu e terminou.')),
      FilledButton(onPressed:busy||!heldConfirmed?null:()=>run(()async{await widget.api.confirmMeetingHeld(widget.meetingId);await load();}),child:const Text('Confirmar realização')),
     ],
     if(held)...[
      const Divider(),Text(locked?'Presenças congeladas na ata':'Lista de presença',style:const TextStyle(fontWeight:FontWeight.bold)),
      if(locked&&snapshot is Map)
       for(final entry in rows(snapshot['recorded']))ListTile(title:Text(entry['member_name']?.toString()??''),subtitle:Text(statusLabel(entry['status']?.toString()??''))),
      if(!locked)
       for(final member in roster)ListTile(
        title:Text(member['name']?.toString()??''),subtitle:Text(statusLabel(record(member['id']?.toString()??'')?['status']?.toString()??'')),
        trailing:const Icon(Icons.edit_outlined),onTap:canSave&&!attendanceDirty&&!attendanceConflict&&!attendanceUnreadable?()=>selectMember(member['id']?.toString()):null),
      if(attendanceConflict||attendanceUnreadable)const Text('Há um rascunho de presença incompatível ou indisponível. Confira antes de descartar. Envio e validação bloqueados.'),
      if(attendanceDirty||attendanceConflict||attendanceUnreadable)TextButton(onPressed:busy?null:()=>run(discardAttendance),child:const Text('Descartar rascunho de presença')),
      if(!locked&&selected!=null)...[
       DropdownButtonFormField<String>(value:status,decoration:const InputDecoration(labelText:'Presença'),
        items:[for(final s in ['present','absent','justified'])DropdownMenuItem(value:s,child:Text(statusLabel(s)))],
        onChanged:canSave&&!attendanceConflict&&!attendanceUnreadable?(s)=>setState((){status=s??'present';attendanceDirty=true;confirmed=false;}):null),
       if(status=='present')DropdownButtonFormField<String>(value:actualPart,decoration:const InputDecoration(labelText:'Participação'),
        items:[for(final p in parts)DropdownMenuItem(value:p,child:Text(p=='online'?'Online':'Presencial'))],
        onChanged:canSave&&!attendanceConflict&&!attendanceUnreadable?(v)=>setState((){participation=v??parts.first;attendanceDirty=true;confirmed=false;}):null),
       TextField(controller:note,enabled:canSave&&!attendanceConflict&&!attendanceUnreadable,onChanged:(_)=>setState((){attendanceDirty=true;confirmed=false;}),maxLength:1000,maxLines:2,decoration:const InputDecoration(labelText:'Observação ou justificativa')),
       if(localSupported)OutlinedButton(onPressed:canSave&&!attendanceConflict&&!attendanceUnreadable?()=>run(()async{setState(()=>attendanceDirty=true);await saveAttendanceLocal(status=='present'?actualPart:'none');}):null,child:const Text('Salvar presença offline')),
       FilledButton(onPressed:canSave&&!attendanceConflict&&!attendanceUnreadable?()=>run(()=>submitAttendance(status=='present'?actualPart:'none')):null,child:const Text('Registrar presença')),
      ],
      const Divider(),Text(locked?'Ata validada':'Ata da reunião',style:const TextStyle(fontWeight:FontWeight.bold)),
      TextField(controller:content,readOnly:locked||busy,maxLength:20000,minLines:4,maxLines:8,
       decoration:const InputDecoration(labelText:'Assuntos discutidos e decisões',border:OutlineInputBorder()),
       onChanged:(_)=>setState((){dirty=true;confirmed=false;})),
      if(!locked)...[
       if(localSupported)OutlinedButton.icon(onPressed:canSave&&dirty&&!localConflict?()=>run(saveLocal):null,icon:const Icon(Icons.save_outlined),label:const Text('Salvar neste dispositivo (offline)')),
       FilledButton(onPressed:canSave&&dirty&&!localConflict&&!attendanceDirty&&!attendanceConflict&&!attendanceUnreadable?()=>run(submitMinutes):null,child:const Text('Enviar rascunho à Central')),
       if(dirty||localConflict)TextButton(onPressed:busy?null:()=>run(discardLocal),child:const Text('Descartar edição local e atualizar')),
       Text(m['attendanceComplete']==true?'Lista de presença preenchida.':'Ainda há participantes sem registro.'),
       const Text('A validação exige sua presença registrada, lista completa e ata salva. Não equivale à assinatura dos outros membros.'),
       CheckboxListTile(value:confirmed,onChanged:canValidate?(v)=>setState(()=>confirmed=v==true):null,title:const Text('Conferi a ata e a lista. Confirmo a validação e o bloqueio de alterações.')),
       FilledButton(onPressed:canValidate&&confirmed?()=>run(()async{await widget.api.validateMinutes(widget.meetingId,m['revision'] as int,m['attendanceFingerprint'] as String);await load();}):null,child:const Text('Validar ata')),
      ]else ...[const Text('Ata e lista de presença protegidas contra alterações.'),if(localConflict&&localSupported)TextButton(onPressed:busy?null:()=>run(discardLocal),child:const Text('Remover rascunho local antigo'))],
     ],
    ],
   ])));
 }
}
