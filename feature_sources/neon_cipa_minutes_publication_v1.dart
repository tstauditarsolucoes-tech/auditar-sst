import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../services/neon_cipa_member_api.dart';

class NeonCipaMinutesPublication extends StatefulWidget {
 const NeonCipaMinutesPublication({super.key,required this.api,required this.meetingId});
 final NeonCipaMemberApi api;
 final String meetingId;
 @override
 State<NeonCipaMinutesPublication> createState()=>_NeonCipaMinutesPublicationState();
}
class _NeonCipaMinutesPublicationState extends State<NeonCipaMinutesPublication>{
 Map<String,dynamic>? publication,receipt;
 bool busy=false,privacy=false,readConfirmed=false;
 String message='';
 Future<void> run(Future<void> Function() action)async{
  if(busy||!widget.api.hasSession)return;
  setState((){busy=true;message='';});
  try{await action();}catch(e){if(mounted){setState(()=>message=e is StateError?e.message.toString():'Não foi possível concluir. Atualize a ata.');}}
  finally{if(mounted){setState(()=>busy=false);}}
 }
 Future<void> load()async{
  final p=await widget.api.readPublication(widget.meetingId);
  final r=p['shared']==true?await widget.api.publicationReceipt(widget.meetingId):null;
  if(!mounted||!widget.api.hasSession)return;
  setState((){publication=p;receipt=r;privacy=false;readConfirmed=false;});
 }
 Future<void> download()async{
  final bytes=await widget.api.downloadPublication(widget.meetingId);
  if(!mounted||!widget.api.hasSession)return;
  final result=await FilePicker.platform.saveFile(dialogTitle:'Salvar ata da CIPA',
   fileName:'ata-cipa-'+widget.meetingId+'.pdf',type:FileType.custom,allowedExtensions:['pdf'],bytes:bytes);
  if(mounted){setState(()=>message=result==null?'Salvamento cancelado.':'Arquivo salvo no local escolhido.');}
 }
 @override
 Widget build(BuildContext context){
  final p=publication,r=receipt;
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   OutlinedButton.icon(onPressed:busy?null:()=>run(load),icon:const Icon(Icons.article_outlined),label:Text(p==null?'Abrir ata validada':'Atualizar ata')),
   if(busy)const LinearProgressIndicator(),
   if(message.isNotEmpty)Text(message),
   if(p!=null)...[
    Text(p['title']?.toString()??'',style:const TextStyle(fontWeight:FontWeight.bold)),
    Text('Validada por: '+p['validatedBy'].toString()+' | revisão '+p['revision'].toString()),
    const Divider(),SelectableText(p['content']?.toString()??''),
    const Divider(),const Text('Lista de presença'),
    for(final row in (p['participants'] as List).whereType<Map>())
     Text(row['name'].toString()+' — '+(const {'present':'Presente','absent':'Ausente','justified':'Falta justificada'}[row['status']]??'Não informado')),
    const Text('Justificativas individuais omitidas. A ciência não é presença ou assinatura digital certificada.'),
    OutlinedButton.icon(onPressed:busy?null:()=>run(download),icon:const Icon(Icons.download_outlined),label:const Text('Salvar PDF')),
    if(p['canManageShare']==true)...[
     if(p['shared']!=true)CheckboxListTile(value:privacy,onChanged:busy?null:(v)=>setState(()=>privacy=v==true),
      title:const Text('Conferi o conteúdo e confirmei que não há dados pessoais desnecessários no texto.')),
     FilledButton(onPressed:busy||p['shared']!=true&&!privacy?null:()=>run(()async{
      await widget.api.sharePublication(widget.meetingId,p['shareRevision'] as int,p['shared']!=true);await load();
     }),child:Text(p['shared']==true?'Revogar compartilhamento':'Liberar para membros autorizados')),
     const Text('Revogar bloqueia novas consultas, mas não remove cópias já salvas.'),
    ],
    if(r!=null)...[
     if(r['acknowledged']==true)const Text('Sua ciência foi registrada.')
     else ...[
      CheckboxListTile(value:readConfirmed,onChanged:busy?null:(v)=>setState(()=>readConfirmed=v==true),title:const Text('Li esta versão da ata e confirmo ciência.')),
      FilledButton(onPressed:busy||!readConfirmed?null:()=>run(()async{
       await widget.api.acknowledgePublication(widget.meetingId,r['revision'] as int,r['documentFingerprint'] as String);await load();
      }),child:const Text('Registrar minha ciência')),
     ],
    ],
   ],
  ])));
 }
}
