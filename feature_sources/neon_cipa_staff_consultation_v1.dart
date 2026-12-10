import 'package:flutter/material.dart';
import '../neon_pilot/neon_original_session_v1.dart';
import '../neon_pilot/neon_device_auth_v1.dart';

/// Consultation opened from the existing company CIPA screen. No local records
/// are imported, no legacy ID is treated as a Neon mandate or member ID.
class NeonCipaStaffConsultation extends StatefulWidget{
 const NeonCipaStaffConsultation({super.key,required this.companyId});
 final String companyId;
 @override State<NeonCipaStaffConsultation> createState()=>_NeonCipaStaffConsultationState();
}
class _NeonCipaStaffConsultationState extends State<NeonCipaStaffConsultation> with WidgetsBindingObserver{
 NeonDeviceAuth? auth;
 String? account,mandate;
 int generation=0;
 bool busy=false,foreground=true;
 String error='',notice='';
 Map<String,dynamic>? editing;
 final worker=TextEditingController(),job=TextEditingController();
 String representation='Empregados';
 bool confirmed=false;
 void clearEditor(){editing=null;worker.clear();job.clear();confirmed=false;}
 List<Map<String,dynamic>> mandates=[];
 Map<String,List<Map<String,dynamic>>> records={};
 static const sections={'member-profiles':'Integrantes','meetings':'Reuniões','work-actions':'Plano de ação','inspection-schedules':'Vistorias programadas'};
 bool get allowed=>mounted&&foreground&&neonOriginalQa&&auth!=null&&identical(auth,NeonOriginalSession.auth)&&account!=null&&auth?.profile?.account==account&&NeonOriginalSession.canAccess(widget.companyId);
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);auth=NeonOriginalSession.auth;account=auth?.profile?.account;}
 @override void dispose(){generation++;WidgetsBinding.instance.removeObserver(this);worker.dispose();job.dispose();super.dispose();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(!mounted)return;
  generation++;
  setState((){foreground=state==AppLifecycleState.resumed;busy=false;mandates=[];records={};mandate=null;error='';notice='';clearEditor();});
 }
 Future<void> load({String? selected})async{
  if(busy||!allowed)return;
  final current=++generation;
  setState((){busy=true;error='';notice='';clearEditor();records={};if(selected==null){mandates=[];mandate=null;}else{mandate=selected;}});
  try{
   final session=auth!;
   if(selected==null){
    final result=await session.cipaStaffList(widget.companyId,'mandates');
    if(allowed&&generation==current)setState(()=>mandates=result);
   }else{
    final result=<String,List<Map<String,dynamic>>>{};
    for(final section in sections.keys){
     if(!allowed||generation!=current)return;
     result[section]=await session.cipaStaffList(widget.companyId,section,mandateId:selected);
    }
    if(allowed&&generation==current)setState(()=>records=result);
   }
  }catch(_){if(mounted&&generation==current)setState((){records={};error='Consulta não disponível ou vínculo não autorizado. Nenhum registro foi alterado.';});}
  finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 void editMember(Map<String,dynamic> row){
  if(!allowed||busy||mandate==null||row['active']!=true||row['revision'] is! int)return;
  final role=row['cipa_role'];
  if(!const ['Presidente','Vice-presidente','Titular','Suplente','Secretário','Membro designado'].contains(role))return;
  setState((){
   editing=row;worker.text=text(row,'worker_id');job.text=text(row,'job_title');
   representation=role=='Membro designado'?'Designado':row['representation']=='Empregador'?'Empregador':'Empregados';
   confirmed=false;error='';notice='';
  });
 }
 Future<void> saveMember()async{
  final row=editing,selected=mandate;
  if(!allowed||busy||!confirmed||row==null||selected==null)return;
  final current=++generation,session=auth!;
  final id=row['member_id'] as String,revision=row['revision'] as int;
  final wid=worker.text.trim(),role=representation,title=job.text.trim();
  setState((){busy=true;error='';notice='';});
  try{
   await session.cipaSaveMemberProfile(widget.companyId,mandateId:selected,memberId:id,baseVersion:revision,workerId:wid,representation:role,jobTitle:title,confirmed:true);
   if(!allowed||generation!=current)return;
   clearEditor();
   setState(()=>notice='Vínculo confirmado pelo servidor.');
   final updated=await session.cipaStaffList(widget.companyId,'member-profiles',mandateId:selected);
   if(allowed&&generation==current)setState(()=>records={...records,'member-profiles':updated});
  }catch(_){
   if(mounted&&generation==current)setState((){confirmed=false;error='Não foi possível confirmar a atualização. Consulte os registros antes de tentar novamente.';});
  }finally{if(mounted&&generation==current)setState(()=>busy=false);}
 }
 Widget memberEditor(){
  final row=editing!;
  final fixed=row['worker_id']!=null;
  return Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
   Text('Vínculo de '+text(row,'name'),style:const TextStyle(fontWeight:FontWeight.bold)),
   const Text('Use o identificador exato do trabalhador já cadastrado nesta empresa. A Central verificará o vínculo. Não cria conta nem altera senha.'),
   TextField(controller:worker,readOnly:fixed||busy,maxLength:200,onChanged:(_)=>setState(()=>confirmed=false),decoration:const InputDecoration(labelText:'Identificador do trabalhador')),
   DropdownButtonFormField<String>(value:representation,items:[for(final r in (row['cipa_role']=='Membro designado'?['Designado']:['Empregador','Empregados']))DropdownMenuItem(value:r,child:Text(r))],onChanged:busy?null:(v)=>setState((){if(v!=null)representation=v;confirmed=false;}),decoration:const InputDecoration(labelText:'Representação')),
   TextField(controller:job,enabled:!busy,maxLength:160,onChanged:(_)=>setState(()=>confirmed=false),decoration:const InputDecoration(labelText:'Cargo ou função')),
   CheckboxListTile(value:confirmed,onChanged:busy?null:(v)=>setState(()=>confirmed=v==true),title:const Text('Conferi o integrante, o trabalhador, a empresa e o mandato.')),
   FilledButton(onPressed:busy||!confirmed||worker.text.trim().isEmpty?null:saveMember,child:const Text('Confirmar vínculo')),
   TextButton(onPressed:busy?null:()=>setState(clearEditor),child:const Text('Cancelar')),
  ])));
 }
 String text(Map<String,dynamic> row,String field)=>row[field]?.toString()??'';
 Widget section(String key,List<Map<String,dynamic>> items)=>Card(child:ExpansionTile(
  title:Text(sections[key]!),subtitle:Text('${items.length} registro(s)'),
  children:[if(items.isEmpty)const ListTile(title:Text('Nenhum registro liberado.')),
   for(final row in items)ListTile(
    title:Text(key=='member-profiles'?text(row,'name'):key=='inspection-schedules'?text(row,'sector'):text(row,'title')),
    trailing:key=='member-profiles'&&row['active']==true?IconButton(tooltip:'Editar vínculo',onPressed:busy?null:()=>editMember(row),icon:const Icon(Icons.edit_outlined)):null,
    subtitle:Text(key=='member-profiles'?[text(row,'cipa_role'),row['profile_ready']==true?'Perfil confirmado':'Perfil pendente'].join(' • '):[text(row,'status'),text(row,'due_on'),text(row,'starts_at')].where((s)=>s.isNotEmpty).join(' • ')),
   )]));
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('Minha CIPA — consulta Neon')),
  body:!allowed?const Center(child:Text('Sessão técnica indisponível.')):
   ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Consulta e confirmação de vínculos em homologação. As telas originais continuam preservadas; outras edições ainda não estão liberadas.'),
    OutlinedButton.icon(onPressed:busy?null:()=>load(),icon:const Icon(Icons.refresh),label:const Text('Consultar mandatos')),
    if(busy)const LinearProgressIndicator(),
    if(error.isNotEmpty)Text(error),
    if(notice.isNotEmpty)Text(notice),
    if(editing!=null)memberEditor(),
    for(final row in mandates)RadioListTile<String>(value:row['id'] as String,groupValue:mandate,onChanged:busy?null:(id){if(id!=null)load(selected:id);},title:Text(text(row,'title')),subtitle:Text([text(row,'starts_on'),text(row,'ends_on'),text(row,'status')].join(' • '))),
    for(final e in records.entries)section(e.key,e.value),
   ]));
}
