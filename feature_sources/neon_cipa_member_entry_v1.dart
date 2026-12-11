import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'services/neon_cipa_photo.dart';
import 'screens/neon_cipa_correction_editor.dart';
import 'screens/neon_cipa_profile_photo.dart';
import 'package:flutter/material.dart';
import 'services/neon_cipa_member_api.dart';
import 'services/cipa_member_portal_policy.dart';
import 'screens/cipa_member_portal_screen.dart';
import 'screens/neon_cipa_meeting_editor.dart';
import 'screens/neon_cipa_work_draft.dart';
import 'screens/neon_cipa_minutes_publication.dart';

/// Opt-in preview. The original email-code entry remains the default.
class NeonCipaMemberEntry extends StatefulWidget {
 const NeonCipaMemberEntry({super.key,this.endpoint=const String.fromEnvironment('AUDITAR_MEMBER_NEON_ORIGIN')});
 final String endpoint;
 @override
 State<NeonCipaMemberEntry> createState()=>_NeonCipaMemberEntryState();
}
class _NeonCipaMemberEntryState extends State<NeonCipaMemberEntry> with WidgetsBindingObserver {
 late final api=NeonCipaMemberApi(endpoint:widget.endpoint,onSessionRevoked:(){if(mounted){setState(()=>view=null);}});
 final email=TextEditingController(),password=TextEditingController();
 CipaMemberView? view;
 bool busy=false,foreground=true,picking=false;
 Timer? pickerTimer;
 int pickerGeneration=0;
 String error='';
 @override
 void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
 @override
 void didChangeAppLifecycleState(AppLifecycleState state){
  foreground=state==AppLifecycleState.resumed;
  if(!foreground&&!picking){api.logout();password.clear();if(mounted){setState(()=>view=null);}}
  else if(mounted){setState((){});}
 }
 @override
 void dispose(){pickerTimer?.cancel();pickerGeneration++;WidgetsBinding.instance.removeObserver(this);api.dispose();email.dispose();password.dispose();super.dispose();}
 Future<void> refresh()async{
  try{
   final v=await api.dashboard();
   if(mounted&&foreground&&api.hasSession)setState(()=>view=v);
  }catch(_){if(mounted)setState(()=>view=null);api.logout();rethrow;}
 }
 Future<void> login()async{
  if(busy||!foreground)return;
  setState((){busy=true;error='';});
  final secret=password.text;password.clear();
  try{
   final v=await api.login(email.text,secret);
   if(mounted&&foreground&&api.hasSession)setState(()=>view=v);
  }catch(e){if(mounted)setState(()=>error=e is StateError?e.message.toString():'Não foi possível acessar a Central.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<Uint8List?> pickEvidence(ImageSource source)async{
  if(picking||!foreground||!api.hasSession)return null;
  final generation=++pickerGeneration;
  setState(()=>picking=true);
  pickerTimer=Timer(const Duration(minutes:2),(){
   pickerGeneration++;api.logout();
   if(mounted){setState((){view=null;picking=false;});}
  });
  try{
   final file=await ImagePicker().pickImage(source:source,maxWidth:2000,maxHeight:2000,requestFullMetadata:false);
   if(!mounted||generation!=pickerGeneration||!foreground||!api.hasSession)return null;
   if(file==null)return null;
   if(await file.length()>12*1024*1024)throw StateError('Imagem muito grande.');
   final bytes=await compute(prepareCipaPhoto,await file.readAsBytes());
   if(!mounted||generation!=pickerGeneration||!foreground||!api.hasSession)return null;
   // Selection itself is local; server authorization is rechecked before upload.
   if(!mounted||generation!=pickerGeneration||!foreground||!api.hasSession)return null;
   return bytes;
  }finally{
   if(generation==pickerGeneration){
    pickerTimer?.cancel();
    if(!foreground){api.logout();view=null;}
    if(mounted){setState(()=>picking=false);}
   }
  }
 }
 Future<void> logout()async{api.logout();password.clear();if(mounted)setState(()=>view=null);}
 @override
 Widget build(BuildContext context){
  final v=view;
  if(v!=null&&api.hasSession&&(foreground||picking))return Offstage(offstage:!foreground,child:AbsorbPointer(absorbing:picking,child:CipaMemberPortalScreen(
   companyName:v.companyLabel,mandateLabel:v.mandateLabel,view:v,sessionVerified:true,
   onRefresh:refresh,onLogout:logout,onReportProgress:api.progress,
   onObserveScheduled:api.observeScheduled,onAcknowledgeFeedback:api.acknowledgeFeedback,
   neonPilot:true,progressDetails:(item)=>NeonCipaWorkDraftEditor(key:ValueKey('progress-'+item.id),api:api,item:item,inspection:false,onRefresh:refresh),inspectionDetails:(item)=>NeonCipaWorkDraftEditor(key:ValueKey('inspection-'+item.id),api:api,item:item,inspection:true,onRefresh:refresh),profilePhoto:NeonCipaProfilePhoto(key:ValueKey(v.profile.memberId),api:api,pickPhoto:pickEvidence),correctionDetails:(item)=>NeonCipaCorrectionEditor(key:ValueKey(item.id),api:api,observationId:item.id,pickPhoto:pickEvidence),documentDetails:(item)=>NeonCipaMinutesPublication(key:ValueKey(item.id),api:api,meetingId:item.id),meetingDetails:(item)=>NeonCipaMeetingEditor(key:ValueKey(item.id),api:api,meetingId:item.id))));
  return Scaffold(appBar:AppBar(title:const Text('Minha CIPA • Auditar')),
   body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480),
     child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Icon(Icons.groups_outlined,size:48),const SizedBox(height:12),
      const Text('Acesso individual — homologação Neon',textAlign:TextAlign.center),
      const SizedBox(height:12),
      if(!api.configured)const Text('Central de homologação não configurada.'),
      TextField(controller:email,enabled:!busy&&api.configured,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'E-mail cadastrado')),
      const SizedBox(height:12),
      TextField(controller:password,enabled:!busy&&api.configured,obscureText:true,enableSuggestions:false,autocorrect:false,decoration:const InputDecoration(labelText:'Senha pessoal')),
      const SizedBox(height:12),
      if(busy)const LinearProgressIndicator(),
      if(error.isNotEmpty)Text(error,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      FilledButton(onPressed:busy||!api.configured?null:login,child:const Text('Entrar')),
      const Text('Não use credenciais técnicas. O vínculo deve estar confirmado. A sessão é encerrada ao sair do aplicativo.',textAlign:TextAlign.center),
     ]))))));
 }
}
