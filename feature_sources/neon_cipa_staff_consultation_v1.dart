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
 String error='';
 List<Map<String,dynamic>> mandates=[];
 Map<String,List<Map<String,dynamic>>> records={};
 static const sections={'member-profiles':'Integrantes','meetings':'Reuniões','work-actions':'Plano de ação','inspection-schedules':'Vistorias programadas'};
 bool get allowed=>mounted&&foreground&&neonOriginalQa&&auth!=null&&identical(auth,NeonOriginalSession.auth)&&account!=null&&auth?.profile?.account==account&&NeonOriginalSession.canAccess(widget.companyId);
 @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);auth=NeonOriginalSession.auth;account=auth?.profile?.account;}
 @override void dispose(){generation++;WidgetsBinding.instance.removeObserver(this);super.dispose();}
 @override void didChangeAppLifecycleState(AppLifecycleState state){
  if(!mounted)return;
  generation++;
  setState((){foreground=state==AppLifecycleState.resumed;busy=false;mandates=[];records={};mandate=null;error='';});
 }
 Future<void> load({String? selected})async{
  if(busy||!allowed)return;
  final current=++generation;
  setState((){busy=true;error='';records={};if(selected==null){mandates=[];mandate=null;}else{mandate=selected;}});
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
 String text(Map<String,dynamic> row,String field)=>row[field]?.toString()??'';
 Widget section(String key,List<Map<String,dynamic>> items)=>Card(child:ExpansionTile(
  title:Text(sections[key]!),subtitle:Text('${items.length} registro(s)'),
  children:[if(items.isEmpty)const ListTile(title:Text('Nenhum registro liberado.')),
   for(final row in items)ListTile(
    title:Text(key=='member-profiles'?text(row,'name'):key=='inspection-schedules'?text(row,'sector'):text(row,'title')),
    subtitle:Text(key=='member-profiles'?[text(row,'cipa_role'),row['profile_ready']==true?'Perfil confirmado':'Perfil pendente'].join(' • '):[text(row,'status'),text(row,'due_on'),text(row,'starts_at')].where((s)=>s.isNotEmpty).join(' • ')),
   )]));
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('Minha CIPA — consulta Neon')),
  body:!allowed?const Center(child:Text('Sessão técnica indisponível.')):
   ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Consulta de homologação dos registros do servidor. As telas originais continuam preservadas. Nenhum cadastro é alterado aqui.'),
    OutlinedButton.icon(onPressed:busy?null:()=>load(),icon:const Icon(Icons.refresh),label:const Text('Consultar mandatos')),
    if(busy)const LinearProgressIndicator(),
    if(error.isNotEmpty)Text(error),
    for(final row in mandates)RadioListTile<String>(value:row['id'] as String,groupValue:mandate,onChanged:busy?null:(id){if(id!=null)load(selected:id);},title:Text(text(row,'title')),subtitle:Text([text(row,'starts_on'),text(row,'ends_on'),text(row,'status')].join(' • '))),
    for(final e in records.entries)section(e.key,e.value),
   ]));
}
