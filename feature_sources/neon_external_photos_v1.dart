import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';
import 'neon_device_auth_v1.dart';
import 'neon_external_photo_prepare_v1.dart';

class NeonExternalPhotos extends StatefulWidget{
 const NeonExternalPhotos({super.key,required this.auth,required this.company,required this.reportId});
 final NeonDeviceAuth auth;
 final DeviceCompany company;
 final String reportId;
 @override State<NeonExternalPhotos> createState()=>_NeonExternalPhotosState();
}
class _NeonExternalPhotosState extends State<NeonExternalPhotos>{
 List<dynamic> findings=[],photos=[];
 String? findingId,assetId;
 Uint8List? pending;
 final page=TextEditingController();
 bool busy=false,source=false,privacy=false;
 String message='';
 bool get allowed=>const ['admin','tecnico'].contains(widget.auth.profile?.role)&&(widget.auth.profile?.companies.any((x)=>x.id==widget.company.id&&const ['technician','auditar_admin'].contains(x.role))??false);
 @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)run(loadFindings);});}
 @override void dispose(){page.dispose();pending=null;super.dispose();}
 Future<Map<String,dynamic>> call(String mode,String id,{String? asset,Map<String,dynamic>? data})=>widget.auth.externalPhotos(widget.company.id,mode,recordId:id,assetId:asset,data:data);
 Future<void> run(Future<void> Function() fn)async{
  if(busy||!allowed)return;
  setState((){busy=true;message='';});
  try{await fn();}
  catch(e){if(mounted)setState(()=>message=e is StateError?e.message.toString():'Operação não confirmada. Atualize a lista antes de repetir.');}
  finally{if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);}}}
 }
 void clearPending(){pending=null;assetId=null;page.clear();source=false;privacy=false;}
 Future<void> loadFindings()async{
  final r=await call('findings',widget.reportId);
  if(!mounted||!allowed)return;
  final list=r['items'] as List;
  setState((){findings=list;photos=[];findingId=null;clearPending();});
 }
 Future<void> select(String id)async{
  if(pending!=null)return;
  setState((){findingId=id;photos=[];clearPending();});
  await loadPhotos();
 }
 Future<void> loadPhotos()async{
  final id=findingId;if(id==null)return;
  final r=await call('list',id);
  if(mounted&&allowed&&findingId==id)setState(()=>photos=r['items'] as List);
 }
 Future<void> choose()async{
  if(findingId==null||pending!=null||photos.length>=5)return;
  final r=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['jpg','jpeg','png'],allowMultiple:false,withData:false);
  if(r==null||!mounted||!allowed)return;
  final f=r.files.single;
  if(f.path==null||f.size<16||f.size>12*1024*1024)throw StateError('Selecione imagem JPG ou PNG de até 12 MB.');
  final bytes=<int>[];
  await for(final chunk in File(f.path!).openRead()){
   if(bytes.length+chunk.length>12*1024*1024)throw StateError('Imagem acima do limite.');
   bytes.addAll(chunk);
  }
  final clean=await compute(prepareExternalPhoto,Uint8List.fromList(bytes));
  if(!mounted||!allowed)return;
  setState((){clearPending();pending=clean;assetId=const Uuid().v4();});
 }
 Future<void> upload()async{
  final id=findingId,asset=assetId,bytes=pending,n=int.tryParse(page.text.trim());
  if(id==null||asset==null||bytes==null||n==null||n<1||n>9999||!source||!privacy)throw StateError('Confirme a página, a origem e a privacidade da fotografia.');
  final r=await call('upload',id,asset:asset,data:{'base64':base64Encode(bytes),'sourcePage':n,'confirmedSource':true,'reviewedForPrivacy':true});
  if(!mounted||!allowed||findingId!=id)return;
  setState((){clearPending();message=r['shared']==true?'Fotografia já compartilhada anteriormente.':'Fotografia guardada como privada.';});
  await loadPhotos();
 }
 Future<void> share(Map row)async{
  final id=findingId,asset=row['assetId'] as String,shared=row['shared']==true;
  if(id==null)return;
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(shared?'Retirar compartilhamento?':'Compartilhar fotografia?'),content:Text(shared?'A fotografia permanece privada para a equipe técnica.':'Confirme que verificou a imagem, os dados pessoais visíveis e a ocorrência correta. O cliente autorizado poderá consultar esta fotografia.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(shared?'Retirar':'Confirmar compartilhamento'))]));
  if(ok!=true||!mounted||!allowed||findingId!=id)return;
  await call(shared?'unshare':'share',id,asset:asset,data:shared?null:{'confirmed':true,'reviewedForPrivacy':true});
  if(!mounted||!allowed)return;
  setState(()=>message=shared?'Compartilhamento retirado.':'Foto liberada para o cliente autorizado.');
  await loadPhotos();
 }
 String priority(dynamic v)=>const {'critical':'Imediata','high':'Alta','medium':'Média','low':'Baixa'}[v]??'Não informada';
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Fotografias das ocorrências')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
  Text(widget.company.name,style:Theme.of(context).textTheme.titleLarge),
  const Text('Selecione a não conformidade do relatório publicado. Anexe a fotografia original conferida. Não há extração automática de imagens.'),
  if(busy)const LinearProgressIndicator(),if(message.isNotEmpty)Text(message),
  OutlinedButton(onPressed:busy||pending!=null?null:()=>run(loadFindings),child:const Text('Atualizar ocorrências')),
  for(final f in findings.whereType<Map>())ListTile(selected:findingId==f['id'],title:Text(f['title'].toString()),subtitle:Text(priority(f['priority'])),onTap:busy||pending!=null?null:()=>run(()=>select(f['id'] as String))),
  if(findingId!=null)...[
   const Divider(),Text('Fotografias vinculadas: '+photos.length.toString()+' / 5'),
   OutlinedButton(onPressed:busy?null:()=>run(loadPhotos),child:const Text('Atualizar fotografias')),
   for(final p in photos.whereType<Map>())ListTile(leading:Icon(p['shared']==true?Icons.visibility:Icons.lock_outline),title:Text('Página '+p['sourcePage'].toString()),subtitle:Text(p['shared']==true?'Compartilhada com cliente':'Privada — equipe técnica'),trailing:TextButton(onPressed:busy||pending!=null?null:()=>run(()=>share(p)),child:Text(p['shared']==true?'Retirar':'Compartilhar'))),
   const Text('Confira o original antes de compartilhar. Esta versão mostra a prévia apenas da foto selecionada, não das fotos já armazenadas.'),
   OutlinedButton.icon(onPressed:busy||pending!=null||photos.length>=5?null:()=>run(choose),icon:const Icon(Icons.add_a_photo),label:const Text('Selecionar fotografia')),
   if(pending!=null)...[
    Image.memory(pending!,height:220,fit:BoxFit.contain,gaplessPlayback:false),
    const Text('Prévia da imagem reencodificada. Metadados de origem removidos; rostos e textos visíveis não são ocultados automaticamente.'),
    TextField(controller:page,enabled:!busy,keyboardType:TextInputType.number,maxLength:4,decoration:const InputDecoration(labelText:'Página do relatório original'),onChanged:(_)=>setState(()=>source=false)),
    CheckboxListTile(value:source,onChanged:busy?null:(v)=>setState(()=>source=v==true),title:const Text('Conferi a origem e a ocorrência correta.')),
    CheckboxListTile(value:privacy,onChanged:busy?null:(v)=>setState(()=>privacy=v==true),title:const Text('Conferi a privacidade da imagem.')),
    FilledButton(onPressed:busy||!source||!privacy?null:()=>run(upload),child:const Text('Guardar foto privada')),
    TextButton(onPressed:busy?null:()=>setState(clearPending),child:const Text('Descartar seleção')),
   ],
  ],
 ])));
}
