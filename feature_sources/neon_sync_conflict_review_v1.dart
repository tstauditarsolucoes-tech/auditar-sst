import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';

typedef SyncConflictRow = Map<String,Object?>;
class NeonSyncConflictReview extends StatefulWidget {
 final String companyName;
 final Future<List<SyncConflictRow>> Function() load;
 final Future<void> Function(SyncConflictRow row,bool keepLocal) resolve;
 final bool Function() valid;
 const NeonSyncConflictReview({super.key,required this.companyName,required this.load,
  required this.resolve,required this.valid});
 @override State<NeonSyncConflictReview> createState()=>_NeonSyncConflictReviewState();
}
class _NeonSyncConflictReviewState extends State<NeonSyncConflictReview>{
 List<SyncConflictRow> _rows=[];
 bool _busy=true,_expired=false,_loadFailed=false;
 String? _message;
 Timer? _sessionTimer;
 @override void initState(){
  super.initState();_refresh();
  _sessionTimer=Timer.periodic(const Duration(seconds:1),(_){
   if(!widget.valid()&&!_expired&&mounted)setState((){
    _expired=true;_rows=[];_busy=false;_message=null;
   });
  });
 }
 @override void dispose(){_sessionTimer?.cancel();super.dispose();}
 Future<void> _refresh()async{
  if(!widget.valid()){if(mounted)setState((){_expired=true;_rows=[];_busy=false;});return;}
  if(mounted)setState((){_busy=true;_loadFailed=false;_message=null;});
  try{
   final rows=await widget.load();
   if(!mounted)return;
   if(!widget.valid()){setState((){_expired=true;_rows=[];_busy=false;});return;}
   setState((){_rows=rows;_busy=false;});
  }catch(_){
   if(mounted)setState((){_rows=[];_busy=false;_loadFailed=true;});
  }
 }
 Map<String,dynamic> _decode(Object? raw){
  try{return Map<String,dynamic>.from(jsonDecode(raw as String) as Map);}
  catch(_){return {};}
 }
 String _pretty(Map<String,dynamic> row){
  if(row['deleted']==true)return 'Registro excluído no servidor.';
  if(row['payload'] is! Map)return 'Versão indisponível para revisão.';
  return const JsonEncoder.withIndent('  ').convert(row['payload']);
 }
 bool _reviewable(SyncConflictRow row,Map<String,dynamic> local,Map<String,dynamic> remote){
  return const {'worksites','sectors','workers','inspections','answers',
   'non_conformities','action_plans'}.contains(row['table_name'])&&
   local['deleted']==false&&remote['deleted']==false&&
   local['payload'] is Map&&remote['payload'] is Map&&
   !(local['payload'] as Map).containsKey('signature_assets_v1')&&
   !(remote['payload'] as Map).containsKey('signature_assets_v1')&&
   remote['serverVersion'] is int&&(remote['serverVersion'] as int)>0;
 }
 Future<void> _decide(SyncConflictRow row,bool keep)async{
  if(_busy||_expired||!widget.valid())return;
  final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
   title:const Text('Confirmar resolução'),
   content:Text(keep?'Manter a versão local e reenviar ao servidor?':
    'Aplicar a versão do servidor neste dispositivo? As duas versões serão guardadas no histórico privado.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancelar')),
    FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Confirmar'))]));
  if(confirmed!=true||!mounted||!widget.valid()||_busy||_expired)return;
  setState((){_busy=true;_message=null;});
  try{
   await widget.resolve(row,keep);
   if(mounted)await _refresh();
  }catch(_){
   if(mounted)setState((){
    _busy=false;_message='Não foi possível resolver. Atualize a lista; os dados foram preservados.';
   });
  }
 }
 @override Widget build(BuildContext context){
  final expired=_expired||!widget.valid();
  return AlertDialog(
   title:Text('Conflitos de sincronização — ${widget.companyName}'),
   content:SizedBox(width:620,height:420,child:expired
    ?const Center(child:Text('Sessão encerrada.'))
    :_busy?const Center(child:CircularProgressIndicator())
    :_loadFailed?const Center(child:Text('Não foi possível consultar os conflitos. Atualize a lista.'))
    :_rows.isEmpty?const Center(child:Text('Nenhum conflito pendente.'))
    :ListView(children:[
     if(_message!=null)Text(_message!),
     const Text('Compare as duas versões antes de decidir. Nenhum registro é substituído automaticamente.'),
     for(final row in _rows) _item(row),
    ])),
   actions:[TextButton(onPressed:expired||_busy?null:_refresh,child:const Text('Atualizar')),
    TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]);
 }
 Widget _item(SyncConflictRow row){
  final local=_decode(row['change_json']),remote=_decode(row['conflict_json']);
  final canReview=_reviewable(row,local,remote);
  return ExpansionTile(
   key:ValueKey(row['record_id']),
   title:Text('${row['table_name']} — ${row['record_id']}'),
   subtitle:Text('Versão servidor: ${remote['serverVersion']??"?"}'),
   children:[const Text('Versão local',style:TextStyle(fontWeight:FontWeight.bold)),
    SelectableText(_pretty(local)),const Divider(),
    const Text('Versão servidor',style:TextStyle(fontWeight:FontWeight.bold)),
    SelectableText(_pretty(remote)),
    if(canReview)Wrap(spacing:8,children:[
     OutlinedButton(onPressed:_busy?null:()=>_decide(row,true),child:const Text('Manter local')),
     FilledButton(onPressed:_busy?null:()=>_decide(row,false),child:const Text('Aceitar servidor'))])
    else const Text('Revisão técnica necessária. Não é possível resolver este tipo de conflito aqui.'),
   ]);
 }
}
