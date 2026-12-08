import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'neon_device_auth_v1.dart';
import 'neon_external_photos_v1.dart';

class NeonExternalReports extends StatefulWidget{
 const NeonExternalReports({super.key,required this.auth,required this.company});
 final NeonDeviceAuth auth;
 final DeviceCompany company;
 @override State<NeonExternalReports> createState()=>_NeonExternalReportsState();
}
class _Finding{
 final title=TextEditingController(),description=TextEditingController(),recommendation=TextEditingController(),page=TextEditingController();
 String? priority;
 void dispose(){title.dispose();description.dispose();recommendation.dispose();page.dispose();}
 Map<String,dynamic>? data(){
  final n=int.tryParse(page.text.trim());
  if(priority==null||n==null||n<1||n>9999||title.text.trim().isEmpty||description.text.trim().isEmpty||recommendation.text.trim().isEmpty)return null;
  return {'title':title.text.trim(),'description':description.text.trim(),'recommendation':recommendation.text.trim(),'classification':priority,'sourcePage':n};
 }
}
class _NeonExternalReportsState extends State<NeonExternalReports>{
 final title=TextEditingController(),site=TextEditingController();
 final findings=<_Finding>[];
 List<dynamic> items=[];
 Map<String,dynamic>? report,pendingFile;
 String? pendingId;
 DateTime? date;
 bool busy=false,privacy=false,confirmed=false,truncated=false;
 String message='';
 @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)run(load);});}
 @override void dispose(){title.dispose();site.dispose();for(final f in findings){f.dispose();}pendingFile=null;super.dispose();}
 bool get authorized=>const ['admin','tecnico'].contains(widget.auth.profile?.role)&&(widget.auth.profile?.companies.any((x)=>x.id==widget.company.id&&const ['technician','auditar_admin'].contains(x.role))??false);
 Future<void> run(Future<void> Function() action)async{
  if(busy||!authorized)return;
  setState((){busy=true;message='';});
  try{await action();}catch(e){
   if(mounted){setState(()=>message=e is StateError?e.message.toString():'Operação não confirmada. Atualize a lista antes de repetir.');}
  }finally{if(mounted){if(!authorized){Navigator.of(context).pop();}else{setState(()=>busy=false);}}}
 }
 Future<Map<String,dynamic>> call(String mode,{String? id,Map<String,dynamic>? data})=>widget.auth.externalReport(widget.company.id,mode,reportId:id,data:data);
 Future<void> load()async{
  final r=await call('list');if(!mounted||!authorized)return;
  setState((){items=r['items'] as List;truncated=r['truncated']==true;});
 }
 void setReport(Map<String,dynamic> r){
  title.clear();site.clear();date=null;privacy=false;confirmed=false;
  for(final f in findings){f.dispose();}findings.clear();report=r;
  if(r['status']=='draft')findings.add(_Finding());
 }
 Future<void> open(String id)async{
  final r=await call('read',id:id);if(!mounted||!authorized)return;
  setState(()=>setReport(r));
 }
 Future<void> choose()async{
  final result=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['pdf'],allowMultiple:false,withData:false);
  if(result==null||!mounted||!authorized)return;
  final f=result.files.single;
  if(f.path==null||f.size<16||f.size>2097152||!f.name.toLowerCase().endsWith('.pdf'))throw StateError('Selecione um PDF de até 2 MB.');
  final bytes=<int>[];
  await for(final chunk in File(f.path!).openRead()){
   if(bytes.length+chunk.length>2097152)throw StateError('PDF acima do limite de 2 MB.');
   bytes.addAll(chunk);
  }
  if(bytes.length<16||ascii.decode(bytes.take(5).toList(),allowInvalid:true)!='%PDF-')throw StateError('Arquivo sem cabeçalho PDF.');
  if(!mounted||!authorized)return;
  setState((){pendingId=const Uuid().v4();pendingFile={'filename':f.name,'base64':base64Encode(bytes)};});
 }
 Future<void> upload()async{
  final id=pendingId,p=pendingFile;if(id==null||p==null)return;
  final r=await call('upload',id:id,data:p);
  if(!mounted||!authorized)return;
  setState((){pendingId=null;pendingFile=null;setReport(r);message='Arquivo guardado como rascunho privado.';});
  await load();
 }
 Future<void> chooseDate()async{
  final now=DateTime.now();
  final d=await showDatePicker(context:context,initialDate:date??now,firstDate:DateTime(1990),lastDate:now);
  if(mounted&&d!=null)setState((){date=d;confirmed=false;});
 }
 Future<void> suggest()async{
  final r=report;if(r==null||r['status']!='draft')return;
  final allow=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Ler PDF automaticamente?'),content:const Text('A leitura procura campos de texto do relatório. As sugestões substituem as ocorrências ainda não salvas. Nenhuma publicação será feita. Confira cada item com o documento original.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Ler PDF'))]));
  if(allow!=true||!mounted||!authorized)return;
  final result=await call('suggest',id:r['id'] as String,data:{'confirmed':true});
  if(!mounted||!authorized||report?['id']!=r['id']||result['sha256']!=r['sha256'])return;
  final rows=result['suggestions'] as List;
  if(rows.isEmpty){setState(()=>message='Nenhum campo reconhecido. Confira se o PDF contém texto selecionável ou preencha manualmente.');return;}
  final next=<_Finding>[];
  for(final item in rows){
   if(item is! Map||item['title'] is! String||item['description'] is! String||item['recommendation'] is! String||item['sourcePage'] is! int||!const [null,'Imediata','Alta','Média','Baixa'].contains(item['classification']))continue;
   final f=_Finding();f.title.text=item['title'] as String;f.description.text=item['description'] as String;f.recommendation.text=item['recommendation'] as String;f.page.text=item['sourcePage'].toString();f.priority=item['classification'] as String?;next.add(f);
  }
  if(next.isEmpty){setState(()=>message='Nenhuma sugestão válida. Continue manualmente.');return;}
  setState((){
   for(final f in findings){f.dispose();}findings..clear()..addAll(next);privacy=false;confirmed=false;
   message='Sugestões encontradas: '+next.length.toString()+'. Confira todas com o PDF. Campos ausentes devem ser preenchidos manualmente.';
  });
 }
 String dateText(DateTime d)=>d.toIso8601String().split('T').first;
 Future<void> publish()async{
  final r=report,d=date;
  if(r==null||r['status']!='draft'||!privacy||!confirmed||d==null||title.text.trim().isEmpty||site.text.trim().isEmpty)throw StateError('Confira título, local, data e autorizações.');
  final rows=findings.map((f)=>f.data()).toList();
  if(rows.isEmpty||rows.any((f)=>f==null))throw StateError('Preencha todas as ocorrências, recomendações, páginas e classificações.');
  final body={'sha256':r['sha256'],'title':title.text.trim(),'site':site.text.trim(),'inspectedAt':dateText(d)+'T00:00:00-03:00','findings':rows,'reviewedForPrivacy':true,'confirmed':true};
  final saved=await call('publish',id:r['id'] as String,data:body);
  if(!mounted||!authorized)return;
  setState((){setReport(saved);message='Ocorrências publicadas no acompanhamento central. PDF original privado.';});
  await load();
 }
 Widget field(TextEditingController c,String label,int max,{int lines=1,bool numeric=false})=>TextField(controller:c,enabled:!busy,maxLength:max,maxLines:lines,keyboardType:numeric?TextInputType.number:TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_){if(confirmed)setState(()=>confirmed=false);});
 Widget finding(_Finding f,int i)=>Card(key:ObjectKey(f),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Text('Ocorrência '+(i+1).toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
  field(f.title,'Título',500),field(f.description,'Não conformidade',12000,lines:3),field(f.recommendation,'Recomendação',12000,lines:3),field(f.page,'Página do relatório',4,numeric:true),
  DropdownButtonFormField<String>(value:f.priority,decoration:const InputDecoration(labelText:'Classificação revisada'),items:const ['Imediata','Alta','Média','Baixa'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:busy?null:(x)=>setState((){f.priority=x;confirmed=false;})),
 ])));
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Relatórios externos')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
  Text(widget.company.name,style:Theme.of(context).textTheme.titleLarge),
  const Text('Exclusivo à administração da Auditar e técnicos autorizados. PDF até 2 MB. Revisão manual; original privado.'),
  if(busy)const LinearProgressIndicator(),if(message.isNotEmpty)Text(message),
  OutlinedButton.icon(onPressed:busy||pendingFile!=null?null:()=>run(choose),icon:const Icon(Icons.file_open),label:const Text('Selecionar PDF externo')),
  if(pendingFile!=null)...[
   Text(pendingFile!['filename'].toString()),
   FilledButton(onPressed:busy?null:()=>run(upload),child:const Text('Enviar como rascunho privado')),
   TextButton(onPressed:busy?null:()=>setState((){pendingId=null;pendingFile=null;message='Seleção descartada. Confira a lista se já tentou enviar.';}),child:const Text('Descartar seleção')),
  ],
  OutlinedButton(onPressed:busy?null:()=>run(load),child:const Text('Atualizar relatórios')),
  if(truncated)const Text('Exibindo até 200 relatórios recentes.'),
  for(final item in items.whereType<Map>())ListTile(title:Text(item['filename'].toString()),subtitle:Text(item['status']=='published'?'Publicado':'Rascunho privado'),onTap:busy||pendingFile!=null?null:()=>run(()=>open(item['id'] as String))),
  if(report!=null)...[
   const Divider(),Text(report!['filename'].toString(),style:Theme.of(context).textTheme.titleMedium),
   if(report!['status']=='published')...[
    const Text('Publicado. Revisão protegida contra alteração.'),
    OutlinedButton.icon(onPressed:busy||pendingFile!=null?null:()async{
     final id=report!['id'] as String;
     await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>NeonExternalPhotos(auth:widget.auth,company:widget.company,reportId:id)));
     if(mounted&&!authorized)Navigator.of(context).pop();
    },icon:const Icon(Icons.photo_library),label:const Text('Fotografias das ocorrências')),
   ]
   else...[
    const Text('Confira o PDF em um leitor de confiança. A revisão não enviada será descartada ao sair ou selecionar outro relatório.'),
    OutlinedButton.icon(onPressed:busy||pendingFile!=null?null:()=>run(suggest),icon:const Icon(Icons.auto_awesome),label:const Text('Sugerir ocorrências do PDF')),
    const Text('Leitura de texto em homologação, sem IA ou OCR. Revise todos os achados.'),
    field(title,'Título do relatório',500),field(site,'Obra / setor',500),
    OutlinedButton(onPressed:busy?null:chooseDate,child:Text(date==null?'Selecionar data da vistoria':dateText(date!))),
    for(var i=0;i<findings.length;i++)finding(findings[i],i),
    OutlinedButton.icon(onPressed:busy||findings.length>=100?null:()=>setState((){findings.add(_Finding());confirmed=false;}),icon:const Icon(Icons.add),label:const Text('Adicionar não conformidade')),
    TextButton(onPressed:busy||findings.length<=1?null:()=>setState((){findings.removeLast().dispose();confirmed=false;}),child:const Text('Remover última ocorrência')),
    CheckboxListTile(value:privacy,onChanged:busy?null:(v)=>setState(()=>privacy=v==true),title:const Text('Revisei a privacidade do texto que será publicado.')),
    CheckboxListTile(value:confirmed,onChanged:busy?null:(v)=>setState(()=>confirmed=v==true),title:const Text('Conferi empresa, data, ocorrências e classificações com o original. Autorizo publicar.')),
    FilledButton(onPressed:busy||!privacy||!confirmed||pendingFile!=null?null:()=>run(publish),child:const Text('Publicar ocorrências no acompanhamento')),
   ],
  ],
 ])));
}
