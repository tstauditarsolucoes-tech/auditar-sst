import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/neon_cipa_member_api.dart';
import '../services/neon_cipa_minutes_draft.dart';
import '../services/cipa_member_portal_policy.dart';
import '../widgets/cipa_member_guided_inspection.dart';

/// Inline with the authenticated portal: no private dialog left above logout.
class NeonCipaWorkDraftEditor extends StatefulWidget {
 const NeonCipaWorkDraftEditor({super.key,required this.api,required this.item,required this.inspection,required this.onRefresh});
 final NeonCipaMemberApi api;
 final CipaMemberItem item;
 final bool inspection;
 final Future<void> Function() onRefresh;
 @override State<NeonCipaWorkDraftEditor> createState()=>_NeonCipaWorkDraftEditorState();
}
class _NeonCipaWorkDraftEditorState extends State<NeonCipaWorkDraftEditor>{
 final note=TextEditingController();
 final store=const NeonCipaMinutesDraftStore();
 bool opened=false,busy=false,conflict=false,finished=false;
 int? generation,revision;
 String? key;
 Map<String,dynamic>? initialDraft;
 String message='';
 bool get supported=>NeonCipaMinutesDraftStore.supported;
 bool get active=>mounted&&widget.api.hasSession&&widget.api.sessionGeneration==generation;
 @override void dispose(){note.dispose();super.dispose();}
 Future<void> run(Future<void> Function() action)async{
  if(busy||!widget.api.hasSession)return;
  setState((){busy=true;message='';});
  try{await action();}catch(e){if(mounted)setState(()=>message=e is StateError?e.message.toString():'Operação não confirmada. Confira a conexão e o histórico.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> open()async{
  generation=widget.api.sessionGeneration;
  final context=widget.api.workDraftContext(widget.item.id,inspection:widget.inspection);
  key=context.key;revision=context.revision;
  final saved=supported?await store.read(context.key):null;
  if(!active)return;
  Map<String,dynamic>? data;
  if(saved!=null){
   final raw=jsonDecode(saved.content);
   if(raw is! Map<String,dynamic>)throw StateError('Rascunho inválido.');
   data=raw;
  }
  setState((){
   initialDraft=data;note.text=data?['note'] is String?data!['note'] as String:'';
   conflict=saved!=null&&!saved.matches(context.revision);
   revision=saved?.revision??context.revision;opened=true;
   message=conflict?'Rascunho de outra versão. Envio bloqueado; descarte somente após conferir.':saved!=null?'Rascunho recuperado. Não enviado.':'';
  });
 }
 void check(){
  if(!active||conflict||key==null||revision==null||finished)throw StateError('Sessão ou versão inválida.');
  final current=widget.api.workDraftContext(widget.item.id,inspection:widget.inspection);
  if(current.key!=key||current.revision!=revision)throw StateError('Registro alterado.');
 }
 Future<void> save(Map<String,dynamic> data)async{
  check();
  if(!supported)throw StateError('Armazenamento protegido indisponível.');
  await store.write(key!,NeonCipaMinutesDraft(revision!,jsonEncode(data)));
  if(!active)throw StateError('Sessão encerrada.');
 }
 Future<void> send(String place,String detail)async{
  check();
  // Revalidate the live grant/revision; never automatically replay a draft.
  await widget.api.dashboard();
  check();
  if(widget.inspection){await widget.api.observeScheduled(widget.item.id,place,detail,expectedRevision:revision);}
  else{await widget.api.progress(widget.item.id,detail,expectedRevision:revision);}
  if(!active)return;
  setState((){finished=true;message='Registro aceito pela Central.';});
  if(supported){
   try{await store.remove(key!);}catch(_){if(active)setState(()=>message='Registro aceito, mas a cópia local ainda existe. Não reenvie.');}
  }
  if(active)await widget.onRefresh();
 }
 Future<void> discard()async{
  if(!active||key==null)throw StateError('Sessão encerrada.');
  if(supported)await store.remove(key!);
  if(active)setState((){opened=false;conflict=false;note.clear();initialDraft=null;message='Rascunho descartado.';});
 }
 @override Widget build(BuildContext context){
  if(!opened)return OutlinedButton.icon(onPressed:busy?null:()=>run(open),icon:const Icon(Icons.edit_note_outlined),label:Text(widget.inspection?'Iniciar esta vistoria':'Informar andamento'));
  if(!active)return const SizedBox.shrink();
  if(finished)return const Text('Registro aceito pela Central. Atualize a lista antes de continuar.');
  return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   if(message.isNotEmpty)Text(message),
   if(conflict)...[
    const Text('A versão da Central mudou. O rascunho não será reenviado.'),
    if(!widget.inspection)Text(note.text),
    if(widget.inspection&&initialDraft!=null)Text('Local: '+(initialDraft!['place']?.toString()??'')),
    TextButton(onPressed:busy?null:()=>run(discard),child:const Text('Descartar rascunho antigo')),
   ]else if(widget.inspection)
    CipaGuidedInspectionDialog(embedded:true,initialDraft:initialDraft,initialCategory:widget.item.title.replaceFirst('Vistoria: ',''),initialPlace:widget.item.title.replaceFirst('Vistoria: ',''),onSaveDraft:supported?save:null,onSend:send,onClose:(){if(active&&!finished)setState(()=>opened=false);})
   else...[
    TextField(controller:note,enabled:!busy,maxLength:1000,maxLines:4,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Descreva o andamento')),
    if(supported)OutlinedButton(onPressed:busy?null:()=>run(()async{await save({'note':note.text});if(active)setState(()=>message='Rascunho salvo neste dispositivo. Não enviado.');}),child:const Text('Salvar offline')),
    FilledButton(onPressed:busy||note.text.trim().length<8?null:()=>run(()async{if(supported)await save({'note':note.text});await send('',note.text.trim());}),child:const Text('Enviar para avaliação')),
    TextButton(onPressed:busy?null:()=>setState(()=>opened=false),child:const Text('Fechar')),
   ],
  ]);
 }
}
