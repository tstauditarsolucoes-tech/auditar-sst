import 'package:flutter/material.dart';
import 'services/neon_cipa_member_api.dart';
import 'services/cipa_member_portal_policy.dart';
import 'screens/cipa_member_portal_screen.dart';
import 'screens/neon_cipa_meeting_editor.dart';
import 'screens/neon_cipa_minutes_publication.dart';

/// Opt-in preview. The original email-code entry remains the default.
class NeonCipaMemberEntry extends StatefulWidget {
 const NeonCipaMemberEntry({super.key});
 @override
 State<NeonCipaMemberEntry> createState()=>_NeonCipaMemberEntryState();
}
class _NeonCipaMemberEntryState extends State<NeonCipaMemberEntry> with WidgetsBindingObserver {
 late final api=NeonCipaMemberApi(endpoint:const String.fromEnvironment('AUDITAR_MEMBER_NEON_ORIGIN'),onSessionRevoked:(){if(mounted){setState(()=>view=null);}});
 final email=TextEditingController(),password=TextEditingController();
 CipaMemberView? view;
 bool busy=false,foreground=true;
 String error='';
 @override
 void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
 @override
 void didChangeAppLifecycleState(AppLifecycleState state){
  foreground=state==AppLifecycleState.resumed;
  if(!foreground){api.logout();password.clear();if(mounted)setState(()=>view=null);}
 }
 @override
 void dispose(){WidgetsBinding.instance.removeObserver(this);api.dispose();email.dispose();password.dispose();super.dispose();}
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
 Future<void> logout()async{api.logout();password.clear();if(mounted)setState(()=>view=null);}
 @override
 Widget build(BuildContext context){
  final v=view;
  if(v!=null&&api.hasSession&&foreground)return CipaMemberPortalScreen(
   companyName:v.companyLabel,mandateLabel:v.mandateLabel,view:v,sessionVerified:true,
   onRefresh:refresh,onLogout:logout,onReportProgress:api.progress,
   onObserveScheduled:api.observeScheduled,onAcknowledgeFeedback:api.acknowledgeFeedback,
   neonPilot:true,documentDetails:(item)=>NeonCipaMinutesPublication(key:ValueKey(item.id),api:api,meetingId:item.id),meetingDetails:(item)=>NeonCipaMeetingEditor(key:ValueKey(item.id),api:api,meetingId:item.id));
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
