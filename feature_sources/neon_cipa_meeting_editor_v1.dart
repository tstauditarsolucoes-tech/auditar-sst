import 'package:flutter/material.dart';
import '../services/neon_cipa_member_api.dart';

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
 bool busy=false,dirty=false,confirmed=false,heldConfirmed=false;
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
  final a=await widget.api.meetingAttendance(widget.meetingId);
  final m=await widget.api.meetingMinutes(widget.meetingId);
  if(!mounted||!widget.api.hasSession)return;
  setState((){
   attendance=a;minutes=m;selected=null;note.clear();confirmed=false;heldConfirmed=false;
   if(!preserveDraft){content.text=item?['content']?.toString()??'';dirty=false;}
  });
 }
 void selectMember(String? id){
  if(id==null)return;
  final r=record(id);
  setState((){
   selected=id;status=r?['status']?.toString()??'present';
   participation=r?['participation']?.toString()??'in_person';
   note.text=r?['note']?.toString()??'';confirmed=false;
  });
 }
 String statusLabel(String s)=>const {'present':'Presente','absent':'Ausente','justified':'Falta justificada'}[s]??'Não registrado';
 @override
 Widget build(BuildContext context){
  final a=attendance,m=minutes,roster=rows(a?['roster']),r=selected==null?null:record(selected!);
  final snapshot=m?['attendance'];final meeting=snapshot is Map?snapshot['meeting']:null;
  final format=meeting is Map?meeting['format']:'';
  final parts=<String>[if(format!='online')'in_person',if(format!='in_person')'online'];
  final actualPart=parts.contains(participation)?participation:parts.first;
  final canSave=held&&!locked&&!busy&&widget.api.hasSession;
  final canValidate=canSave&&!dirty&&m?['canValidate']==true&&item?['status']=='draft';
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
   crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('Responsável pela reunião',style:TextStyle(fontWeight:FontWeight.bold)),
    const Text('Confira os participantes e elabore a ata. Ciência do aviso não comprova presença.'),
    OutlinedButton.icon(onPressed:busy||dirty?null:()=>run(()=>load()),icon:const Icon(Icons.refresh),label:Text(a==null?'Abrir presença e ata':'Atualizar registros')),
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
        trailing:const Icon(Icons.edit_outlined),onTap:canSave?()=>selectMember(member['id']?.toString()):null),
      if(!locked&&selected!=null)...[
       DropdownButtonFormField<String>(value:status,decoration:const InputDecoration(labelText:'Presença'),
        items:[for(final s in ['present','absent','justified'])DropdownMenuItem(value:s,child:Text(statusLabel(s)))],
        onChanged:canSave?(s)=>setState((){status=s??'present';}):null),
       if(status=='present')DropdownButtonFormField<String>(value:actualPart,decoration:const InputDecoration(labelText:'Participação'),
        items:[for(final p in parts)DropdownMenuItem(value:p,child:Text(p=='online'?'Online':'Presencial'))],
        onChanged:canSave?(v)=>setState(()=>participation=v??parts.first):null),
       TextField(controller:note,enabled:canSave,maxLength:1000,maxLines:2,decoration:const InputDecoration(labelText:'Observação ou justificativa')),
       FilledButton(onPressed:canSave?()=>run(()async{
        await widget.api.saveAttendance(widget.meetingId,selected!,r?['revision'] as int? ??0,status,status=='present'?actualPart:'none',note.text);
        await load(preserveDraft:dirty);
       }):null,child:const Text('Registrar presença')),
      ],
      const Divider(),Text(locked?'Ata validada':'Ata da reunião',style:const TextStyle(fontWeight:FontWeight.bold)),
      TextField(controller:content,readOnly:locked||busy,maxLength:20000,minLines:4,maxLines:8,
       decoration:const InputDecoration(labelText:'Assuntos discutidos e decisões',border:OutlineInputBorder()),
       onChanged:(_)=>setState((){dirty=true;confirmed=false;})),
      if(!locked)...[
       FilledButton(onPressed:canSave&&dirty?()=>run(()async{await widget.api.saveMinutes(widget.meetingId,m['revision'] as int,content.text);await load();}):null,child:const Text('Salvar rascunho')),
       if(dirty)TextButton(onPressed:busy?null:()=>run(()=>load()),child:const Text('Descartar edição local e atualizar')),
       Text(m['attendanceComplete']==true?'Lista de presença preenchida.':'Ainda há participantes sem registro.'),
       const Text('A validação exige sua presença registrada, lista completa e ata salva. Não equivale à assinatura dos outros membros.'),
       CheckboxListTile(value:confirmed,onChanged:canValidate?(v)=>setState(()=>confirmed=v==true):null,title:const Text('Conferi a ata e a lista. Confirmo a validação e o bloqueio de alterações.')),
       FilledButton(onPressed:canValidate&&confirmed?()=>run(()async{await widget.api.validateMinutes(widget.meetingId,m['revision'] as int,m['attendanceFingerprint'] as String);await load();}):null,child:const Text('Validar ata')),
      ]else const Text('Ata e lista de presença protegidas contra alterações.'),
     ],
    ],
   ])));
 }
}
