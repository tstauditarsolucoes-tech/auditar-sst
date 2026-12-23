import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../neon_pilot/neon_original_publication_v1.dart';

String _date(Object? v){
 if(v is! String||v.isEmpty)return 'Sem prazo definido';
 final d=DateTime.tryParse(v);
 // Match the existing client panel's Fortaleza date convention, not the
 // machine's arbitrary browser timezone.
 return d==null?'Data indisponível':DateFormat('dd/MM/yyyy HH:mm').format(d.toUtc().subtract(const Duration(hours:3)));
}
const _priorities={'low':'Baixa','medium':'Média','high':'Alta','critical':'Crítica'};
const _states={'open':'Pendente / em andamento','awaiting_validation':'Aguardando verificação','resolved':'Concluída'};

Future<bool> showOriginalPublicationReview(BuildContext context,OriginalPublicationReview review)async{
 final data=review.data,req=review.request,inspection=req['inspection'] as Map<String,dynamic>;
 final findings=req['findings'] as List,states=data['findingStatuses'] as Map<String,dynamic>;
 var confirmed=false;
 return await showDialog<bool>(context:context,barrierDismissible:false,builder:(context)=>StatefulBuilder(builder:(context,setState){
  return AlertDialog(
   title:Text(review.pending?'Conferir reenvio ao Painel do Cliente':'Conferir publicação ao Painel do Cliente'),
   content:SizedBox(width:600,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
    Text(inspection['title'] as String,style:Theme.of(context).textTheme.titleLarge),
    Text('Local: ${(inspection['site'] as String).isEmpty?'-':inspection['site']}'),
    Text('Vistoria: ${_date(inspection['inspectedAt'])}'),
    const SizedBox(height:12),
    Text('${findings.length} não conformidade(s)'),
    const SizedBox(height:6),
    for(final f in findings) Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(f['title'] as String,style:const TextStyle(fontWeight:FontWeight.bold)),
     Text(f['description'] as String),
     if((f['recommendation'] as String).isNotEmpty) Text('Recomendação: ${f['recommendation']}'),
     Text('Prioridade: ${_priorities[f['priority']]}'),
     Text('Situação: ${_states[states[f['recordId']]]}'),
     Text('Prazo: ${_date(f['dueAt'])}'),
    ]))),
    const SizedBox(height:10),
    const Text('Somente os dados acima serão publicados. O PDF, as fotografias e as assinaturas não serão compartilhados nesta etapa.'),
    if(review.pending) const Text('O envio anterior não teve confirmação. O reenvio usa exatamente a mesma operação.'),
    CheckboxListTile(contentPadding:EdgeInsets.zero,value:confirmed,onChanged:(v)=>setState(()=>confirmed=v==true),
     title:const Text('Revisei os dados e autorizo a publicação para o cliente.')),
   ]))),
   actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancelar')),
    FilledButton(onPressed:confirmed?()=>Navigator.pop(context,true):null,child:Text(review.pending?'Reenviar':'Publicar vistoria'))],
  );
 }))??false;
}
