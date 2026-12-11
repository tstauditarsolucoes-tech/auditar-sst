import 'dart:typed_data';
import 'package:crypto/crypto.dart' as crypto;
import '../services/neon_cipa_correction_draft.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/neon_cipa_member_api.dart';

class NeonCipaCorrectionEditor extends StatefulWidget{
 const NeonCipaCorrectionEditor({super.key,required this.api,required this.observationId,required this.pickPhoto});
 final NeonCipaMemberApi api;
 final String observationId;
 final Future<Uint8List?> Function(ImageSource) pickPhoto;
 @override
 State<NeonCipaCorrectionEditor> createState()=>_NeonCipaCorrectionEditorState();
}
class _NeonCipaCorrectionEditorState extends State<NeonCipaCorrectionEditor>{
 final beforeNote=TextEditingController(),afterNote=TextEditingController();
 Map<String,dynamic>? recommendation,metadata;
 String? report;
 Uint8List? before,after;
 bool busy=false,privacy=false,localConflict=false,localUnreadable=false;
 final store=NeonCipaCorrectionDraftStore();
 bool get localSupported=>NeonCipaCorrectionDraftStore.supported;
 bool scope(String key,int generation){
  try{return mounted&&widget.api.hasSession&&widget.api.sessionGeneration==generation&&widget.api.correctionDraftKey(widget.observationId)==key;}catch(_){return false;}
 }
 Future<void> saveLocal()async{
  final key=widget.api.correctionDraftKey(widget.observationId),generation=widget.api.sessionGeneration;
  final review=observation?['review_id'];
  if(!current||localConflict||localUnreadable||review is! String)throw StateError('Confira a recomendação.');
  await store.write(key,NeonCipaCorrectionDraft(review:review,beforeNote:beforeNote.text,afterNote:afterNote.text,before:before,after:after));
  if(scope(key,generation))setState(()=>message='Rascunho protegido neste dispositivo. Não enviado.');
 }
 Future<void> discardLocal()async{
  final key=widget.api.correctionDraftKey(widget.observationId),generation=widget.api.sessionGeneration;
  if(localSupported)await store.remove(key);
  if(scope(key,generation)){setState((){before=null;after=null;beforeNote.clear();afterNote.clear();localConflict=false;localUnreadable=false;});await load();}
 }
 bool matchesPhotos(Map<String,dynamic> meta,Uint8List first,Uint8List last){
  final list=meta['photos'];
  if(list is! List||list.length!=2)return false;
  return list.whereType<Map>().any((r)=>r['phase']=='before'&&r['sha256']==crypto.sha256.convert(first).toString())&&list.whereType<Map>().any((r)=>r['phase']=='after'&&r['sha256']==crypto.sha256.convert(last).toString());
 }
 String message='';
 @override
 void dispose(){beforeNote.dispose();afterNote.dispose();before=null;after=null;super.dispose();}
 Map? get observation=>recommendation?['observation'] as Map?;
 bool get current=>observation?['status']=='Orientado'&&observation?['feedback_read']==true;
 Future<void> run(Future<void> Function() action)async{
  if(busy||!widget.api.hasSession)return;
  setState((){busy=true;message='';});
  try{await action();}catch(e){if(mounted){setState(()=>message=e is StateError?e.message.toString():'Operação não concluída. Atualize os registros.');}}
  finally{if(mounted){setState(()=>busy=false);}}
 }
 Future<void> load()async{
  final generation=widget.api.sessionGeneration,key=widget.api.correctionDraftKey(widget.observationId);
  final r=await widget.api.readRecommendation(widget.observationId);
  final o=r['observation'] as Map;
  final oldReview=observation?['review_id'];
  Map? selected;
  final reports=(r['reports'] as List).whereType<Map>().toList();
  for(final item in reports.reversed){if(item['review_id']==o['review_id']){selected=item;break;}}
  if(selected==null&&o['status']=='Validado'&&reports.isNotEmpty){selected=reports.last;}
  final id=selected?['id'] as String?;
  final meta=id==null?null:await widget.api.correctionPhotos(widget.observationId,id);
  Uint8List? first,last;
  if(meta!=null&&(meta['photos'] as List).length==2){
   first=await widget.api.downloadCorrectionPhoto(widget.observationId,id!,'before');
   last=await widget.api.downloadCorrectionPhoto(widget.observationId,id,'after');
  }
  NeonCipaCorrectionDraft? draft;
  bool unreadable=false;
  if(localSupported){try{draft=await store.read(key);}catch(_){unreadable=true;}}
  if(!scope(key,generation))return;
  final conflict=draft!=null&&(draft.review!=o['review_id']||o['status']!='Orientado'||o['feedback_read']!=true||(selected!=null&&(selected['before_note']!=draft.beforeNote.trim()||selected['after_note']!=draft.afterNote.trim()))||(meta!=null&&(meta['photos'] as List).isNotEmpty&&(draft.before==null||draft.after==null||!matchesPhotos(meta,draft.before!,draft.after!))));
  setState((){
   localConflict=conflict;localUnreadable=unreadable;
   if(oldReview!=null&&oldReview!=o['review_id']){beforeNote.clear();afterNote.clear();before=null;after=null;}
   recommendation=r;report=id;metadata=meta;privacy=false;
   if(selected!=null){beforeNote.text=selected['before_note']?.toString()??'';afterNote.text=selected['after_note']?.toString()??'';}
   if(first!=null&&last!=null){before=first;after=last;}
   else if(draft!=null&&!conflict&&!unreadable){beforeNote.text=draft.beforeNote;afterNote.text=draft.afterNote;before=draft.before;after=draft.after;}
   if(conflict||unreadable)message='Rascunho incompatível ou indisponível. Envio bloqueado.';
   else if(draft!=null)message='Rascunho protegido recuperado. Confira as imagens.';
  });
 }
 Future<void> pick(bool initial,ImageSource source)async{
  final result=await widget.pickPhoto(source);
  if(result==null||!mounted||!widget.api.hasSession)return;
  setState((){if(initial){before=result;}else{after=result;}privacy=false;});
 }
 Future<void> send()async{
  final o=observation,first=before,last=after;
  if(o==null||!current||!privacy||first==null||last==null||localConflict||localUnreadable)return;
  final key=widget.api.correctionDraftKey(widget.observationId),generation=widget.api.sessionGeneration;
  final review=o['review_id'] as String,bef=beforeNote.text.trim(),aft=afterNote.text.trim();
  if(localSupported)await saveLocal();
  if(!scope(key,generation))return;
  await widget.api.dashboard();
  if(!scope(key,generation))return;
  final live=await widget.api.readRecommendation(widget.observationId);
  if(!scope(key,generation))return;
  final obs=live['observation'] as Map;
  if(obs['review_id']!=review||obs['status']!='Orientado'||obs['feedback_read']!=true)throw StateError('Recomendação alterada. Rascunho preservado.');
  final matches=(live['reports'] as List).whereType<Map>().where((r)=>r['review_id']==review).toList();
  if(matches.length>1)throw StateError('Relatos duplicados. Confira o histórico.');
  final existing=matches.isEmpty?null:matches.single;
  if(existing!=null&&(existing['before_note']!=bef||existing['after_note']!=aft))throw StateError('Já existe relato diferente para esta recomendação.');
  final id=existing==null?await widget.api.submitCorrection(widget.observationId,review,bef,aft):existing['id'] as String;
  if(!scope(key,generation))return;
  setState(()=>report=id);
  final meta=await widget.api.correctionPhotos(widget.observationId,id);
  if(!scope(key,generation))return;
  if((meta['photos'] as List).isEmpty&&meta['canUpload']==true){
   await widget.api.uploadCorrectionPhotos(widget.observationId,id,first,last);
  }else if(!matchesPhotos(meta,first,last)){throw StateError('Fotos existentes diferentes ou envio não autorizado. Confira o histórico.');}
  if(!scope(key,generation))return;
  final verified=await widget.api.correctionPhotos(widget.observationId,id);
  if(!scope(key,generation))return;
  if(!matchesPhotos(verified,first,last))throw StateError('Integridade do par não confirmada. Rascunho preservado.');
  if(localSupported)await store.remove(key);
  if(!scope(key,generation))return;
  await load();
  if(mounted){setState(()=>message='Fotos conferidas. A adequação aguarda avaliação do técnico.');}
 }
 Widget photo(String title,Uint8List? bytes,bool initial,bool editable)=>Expanded(child:Column(children:[
  Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),
  AspectRatio(aspectRatio:4/3,child:bytes==null?const ColoredBox(color:Color(0xffeeeeee),child:Icon(Icons.image_outlined)):Image.memory(bytes,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Text('Imagem indisponível'))),
  if(editable)...[
   OutlinedButton(onPressed:busy?null:()=>run(()=>pick(initial,ImageSource.gallery)),child:const Text('Galeria')),
   if(Theme.of(context).platform==TargetPlatform.android)
    OutlinedButton(onPressed:busy?null:()=>run(()=>pick(initial,ImageSource.camera)),child:const Text('Câmera')),
  ],
 ]));
 @override
 Widget build(BuildContext context){
  final loaded=recommendation!=null;
  final saved=metadata!=null&&(metadata!['photos'] as List).length==2;
  final editable=current&&!saved&&!localConflict&&!localUnreadable&&(report==null||metadata?['canUpload']==true);
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   OutlinedButton.icon(onPressed:busy?null:()=>run(load),icon:const Icon(Icons.photo_library_outlined),label:Text(loaded?'Atualizar adequação':'Antes × Depois')),
   if(busy)const LinearProgressIndicator(),
   if(message.isNotEmpty)Text(message),
   if(loaded)...[
    Text(observation?['feedback']?.toString()??''),
    if(!current&&!saved)const Text('Confirme a ciência da orientação e aguarde a liberação do envio.'),
    if(localConflict||localUnreadable||saved)if(localSupported)TextButton(onPressed:busy?null:()=>run(discardLocal),child:const Text('Remover cópia local')),
    if(current||report!=null)...[
     TextField(controller:beforeNote,enabled:editable&&report==null&&!busy,maxLength:1600,maxLines:3,decoration:const InputDecoration(labelText:'Como estava antes')),
     TextField(controller:afterNote,enabled:editable&&report==null&&!busy,maxLength:1600,maxLines:3,decoration:const InputDecoration(labelText:'O que foi adequado')),
     Row(crossAxisAlignment:CrossAxisAlignment.start,children:[photo('Antes',before,true,editable),const SizedBox(width:8),photo('Depois',after,false,editable)]),
     if(editable)...[
      const Text('Fotografe apenas de local seguro. Confira se não aparecem rostos, documentos, dados pessoais ou outras informações desnecessárias.'),
      if(localSupported)OutlinedButton.icon(onPressed:busy?null:()=>run(saveLocal),icon:const Icon(Icons.save_outlined),label:const Text('Salvar fotos offline')),
      CheckboxListTile(value:privacy,onChanged:busy?null:(v)=>setState(()=>privacy=v==true),title:const Text('Conferi as duas imagens e autorizo o envio como evidência desta recomendação.')),
      FilledButton.icon(onPressed:busy||!privacy||before==null||after==null?null:()=>run(send),icon:const Icon(Icons.cloud_upload_outlined),label:const Text('Enviar antes e depois')),
     ],
     if(saved)const Text('Par registrado. A validação depende de avaliação técnica.'),
    ],
   ],
  ])));
 }
}
