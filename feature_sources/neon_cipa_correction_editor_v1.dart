import 'dart:typed_data';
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
 bool busy=false,privacy=false;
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
  if(!mounted||!widget.api.hasSession)return;
  setState((){
   if(oldReview!=null&&oldReview!=o['review_id']){beforeNote.clear();afterNote.clear();before=null;after=null;}
   recommendation=r;report=id;metadata=meta;privacy=false;
   if(selected!=null){beforeNote.text=selected['before_note']?.toString()??'';afterNote.text=selected['after_note']?.toString()??'';}
   if(first!=null&&last!=null){before=first;after=last;}
  });
 }
 Future<void> pick(bool initial,ImageSource source)async{
  final result=await widget.pickPhoto(source);
  if(result==null||!mounted||!widget.api.hasSession)return;
  setState((){if(initial){before=result;}else{after=result;}privacy=false;});
 }
 Future<void> send()async{
  final o=observation,first=before,last=after;
  if(o==null||!current||!privacy||first==null||last==null)return;
  final id=report??await widget.api.submitCorrection(widget.observationId,o['review_id'] as String,beforeNote.text,afterNote.text);
  if(!mounted||!widget.api.hasSession)return;
  setState(()=>report=id);
  await widget.api.uploadCorrectionPhotos(widget.observationId,id,first,last);
  await load();
  if(mounted){setState(()=>message='Fotos enviadas. A adequação aguarda avaliação do técnico.');}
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
  final editable=current&&!saved&&(report==null||metadata?['canUpload']==true);
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   OutlinedButton.icon(onPressed:busy?null:()=>run(load),icon:const Icon(Icons.photo_library_outlined),label:Text(loaded?'Atualizar adequação':'Antes × Depois')),
   if(busy)const LinearProgressIndicator(),
   if(message.isNotEmpty)Text(message),
   if(loaded)...[
    Text(observation?['feedback']?.toString()??''),
    if(!current&&!saved)const Text('Confirme a ciência da orientação e aguarde a liberação do envio.'),
    if(current||report!=null)...[
     TextField(controller:beforeNote,enabled:editable&&report==null&&!busy,maxLength:1600,maxLines:3,decoration:const InputDecoration(labelText:'Como estava antes')),
     TextField(controller:afterNote,enabled:editable&&report==null&&!busy,maxLength:1600,maxLines:3,decoration:const InputDecoration(labelText:'O que foi adequado')),
     Row(crossAxisAlignment:CrossAxisAlignment.start,children:[photo('Antes',before,true,editable),const SizedBox(width:8),photo('Depois',after,false,editable)]),
     if(editable)...[
      const Text('Fotografe apenas de local seguro. Confira se não aparecem rostos, documentos, dados pessoais ou outras informações desnecessárias.'),
      CheckboxListTile(value:privacy,onChanged:busy?null:(v)=>setState(()=>privacy=v==true),title:const Text('Conferi as duas imagens e autorizo o envio como evidência desta recomendação.')),
      FilledButton.icon(onPressed:busy||!privacy||before==null||after==null?null:()=>run(send),icon:const Icon(Icons.cloud_upload_outlined),label:const Text('Enviar antes e depois')),
     ],
     if(saved)const Text('Par registrado. A validação depende de avaliação técnica.'),
    ],
   ],
  ])));
 }
}
