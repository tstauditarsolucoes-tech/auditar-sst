// Read-only view inside the original UsersScreen; no legacy API or invented email.
import 'package:flutter/material.dart';
import '../neon_pilot/neon_original_session_v1.dart';

class NeonOriginalUserDirectory extends StatefulWidget {
  const NeonOriginalUserDirectory({super.key});
  @override
  State<NeonOriginalUserDirectory> createState()=>_NeonOriginalUserDirectoryState();
}
class _NeonOriginalUserDirectoryState extends State<NeonOriginalUserDirectory> {
  List<Map<String,dynamic>> rows=const [];
  bool busy=true;
  String error='';
  int offset=0;
  static const pageSize=50;
  @override
  void initState(){super.initState();_load(0);}
  Future<void> _load(int next)async{
    if(!mounted)return;
    setState((){busy=true;error='';rows=const [];});
    final auth=NeonOriginalSession.auth;
    try{
      if(auth==null||auth.profile?.globalAdmin!=true)throw StateError('Acesso restrito.');
      final result=await auth.originalAdminUsers(limit:pageSize,offset:next);
      if(!mounted)return;
      if(!identical(auth,NeonOriginalSession.auth)||auth.profile?.globalAdmin!=true)throw StateError('Sessão encerrada.');
      setState((){rows=result;offset=next;busy=false;});
    }catch(_){
      if(mounted)setState((){busy=false;rows=const [];error='Consulta indisponível. Confira sua sessão e a configuração da Central.';});
    }
  }
  String role(Object? r)=>switch(r){'admin'=>'Administrador','tecnico'=>'Técnico','cliente'=>'Cliente',_=>'Perfil não informado'};
  @override
  Widget build(BuildContext context){
    final permitted=NeonOriginalSession.auth?.profile?.globalAdmin==true;
    return Scaffold(appBar:AppBar(title:const Text('Usuários e acessos'),actions:[
      IconButton(onPressed:busy||!permitted?null:()=>_load(offset),icon:const Icon(Icons.refresh),tooltip:'Atualizar')
    ]),body:!permitted?const Center(child:Text('Acesso restrito à administração.')):
      busy?const Center(child:CircularProgressIndicator()):
      error.isNotEmpty?Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(error,textAlign:TextAlign.center))):
      Column(children:[
        const Padding(padding:EdgeInsets.all(16),child:Text('Central Neon • somente consulta nesta homologação. O cadastro e a alteração de permissões ainda não estão liberados.')),
        Expanded(child:rows.isEmpty?const Center(child:Text('Nenhum usuário nesta página.')):
          ListView.builder(itemCount:rows.length,itemBuilder:(context,index){
            final r=rows[index];
            final active=r['active']==true&&r['legacyActive']==true;
            return Card(child:ListTile(
              leading:Icon(active?Icons.check_circle_outline:Icons.block),
              title:Text(r['name'] as String),
              subtitle:Text(role(r['role'])+(r['allCompanies']==true?' • Todas as empresas':' • Escopo restrito')),
              trailing:Text(active?'Ativo':'Inativo')));
          })),
        SafeArea(top:false,child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          TextButton(onPressed:offset>0?()=>_load(offset-pageSize):null,child:const Text('Anterior')),
          Text('Página '+(offset~/pageSize+1).toString()),
          TextButton(onPressed:rows.length==pageSize&&offset<100000?()=>_load(offset+pageSize):null,child:const Text('Próxima')),
        ]))
      ]));
  }
}
