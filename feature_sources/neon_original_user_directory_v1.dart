// Existing UsersScreen, with opt-in administrative writes for isolated QA only.
import 'package:flutter/material.dart';
import '../neon_pilot/neon_original_session_v1.dart';

const originalRegistrationWriteQa=bool.fromEnvironment('SST_NEON_REGISTRATION_WRITE_QA',defaultValue:false);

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
  Future<void> _manage([Map<String,dynamic>? row])async{
    final auth=NeonOriginalSession.auth;
    if(!originalRegistrationWriteQa||busy||auth==null||auth.profile?.globalAdmin!=true)return;
    final name=TextEditingController();
    final email=TextEditingController();
    try{
      setState((){busy=true;error='';});
      final profile=await auth.refreshProfile();
      if(!mounted||!identical(auth,NeonOriginalSession.auth)||!profile.globalAdmin)return;
      final companies=profile.companies.where((c)=>c.role=='auditar_admin').toList();
      final available=companies.map((c)=>c.id).toSet();
      final selected=<String>{};
      var active=false;
      if(row!=null){
        final detail=await auth.originalTechnicianDetail(row['id'] as String);
        if(!mounted||!identical(auth,NeonOriginalSession.auth))return;
        if(detail['editable']!=true){
          _message('Este cadastro não está liberado para edição nesta homologação.');
          return;
        }
        name.text=detail['name'] as String;
        selected.addAll((detail['companyIds'] as List).cast<String>());
        active=detail['active']==true;
        if(!available.containsAll(selected)){
          // The server verifies the administrator's full scope. Do not allow
          // editing or activation when a formerly assigned company is archived.
          if(!active||selected.isEmpty){_message('Há vínculos indisponíveis. Revise-os na Central.');return;}
          final revoke=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
            title:const Text('Desativar técnico?'),
            content:const Text('Há empresas vinculadas indisponíveis. Você pode bloquear o acesso sem remover os vínculos nem apagar registros.'),
            actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
              FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Desativar acesso'))]));
          if(revoke==true&&mounted&&identical(auth,NeonOriginalSession.auth)&&auth.profile?.globalAdmin==true){
            await auth.editOriginalTechnician(row['id'] as String,name.text,selected.toList()..sort(),false);
            _message('Acesso desativado. Vínculos preservados.');
            if(mounted&&identical(auth,NeonOriginalSession.auth))await _load(offset);
          }
          return;
        }
      }
      if(companies.isEmpty){_message('Cadastre uma empresa antes de vincular técnicos.');return;}
      final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
        final valid=name.text.trim().length>=3&&selected.isNotEmpty&&selected.length<=100&&
          (row!=null||RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.text.trim()));
        return AlertDialog(title:Text(row==null?'Novo técnico':'Editar técnico'),
          content:SizedBox(width:460,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            TextField(controller:name,maxLength:200,onChanged:(_)=>update((){}),decoration:const InputDecoration(labelText:'Nome completo')),
            if(row==null)...[
              TextField(controller:email,keyboardType:TextInputType.emailAddress,maxLength:254,onChanged:(_)=>update((){}),decoration:const InputDecoration(labelText:'E-mail verificado no Neon Auth')),
              const Text('A conta deve existir e estar verificada no provedor. O cadastro será criado inativo, sem envio de senha.'),
            ],
            const SizedBox(height:12),const Text('Empresas autorizadas',style:TextStyle(fontWeight:FontWeight.bold)),
            if(companies.length<=100)TextButton(onPressed:()=>update((){
              if(selected.length==companies.length){selected.clear();}
              else{selected..clear()..addAll(available);}
            }),child:Text(selected.length==companies.length?'Limpar seleção':'Selecionar todas as empresas atuais')),
            for(final company in companies) CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(company.name),value:selected.contains(company.id),onChanged:(v)=>update((){if(v==true){selected.add(company.id);}else{selected.remove(company.id);}})),
            if(row!=null)SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Conta ativa'),subtitle:const Text('Desativar bloqueia o acesso na Central.'),value:active,onChanged:(v)=>update(()=>active=v)),
            const Text('Perfil: técnico • somente as empresas selecionadas.'),
          ]))),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
            FilledButton(onPressed:valid?()=>Navigator.pop(ctx,true):null,child:Text(row==null?'Preparar cadastro':'Confirmar alterações'))]);
      }));
      if(confirmed!=true||!mounted||!identical(auth,NeonOriginalSession.auth)||auth.profile?.globalAdmin!=true)return;
      final ids=selected.toList()..sort();
      if(row==null){
        await auth.prepareOriginalTechnician(email.text,name.text,ids);
        _message('Cadastro preparado. Ative o técnico explicitamente após revisar os vínculos.');
      }else{
        await auth.editOriginalTechnician(row['id'] as String,name.text,ids,active);
        _message('Cadastro atualizado na Central.');
      }
      if(mounted&&identical(auth,NeonOriginalSession.auth))await _load(row==null?0:offset);
    }catch(_){
      _message('Operação não confirmada. Confira a conta verificada e os vínculos, atualize a lista antes de repetir.');
    }finally{
      name.dispose();email.dispose();
      if(mounted)setState(()=>busy=false);
    }
  }
  void _message(String message){
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
  }
  String role(Object? r)=>switch(r){'admin'=>'Administrador','tecnico'=>'Técnico','cliente'=>'Cliente',_=>'Perfil não informado'};
  @override
  Widget build(BuildContext context){
    final permitted=NeonOriginalSession.auth?.profile?.globalAdmin==true;
    return Scaffold(appBar:AppBar(title:const Text('Usuários e acessos'),actions:[
      if(originalRegistrationWriteQa)IconButton(onPressed:busy||!permitted?null:()=>_manage(),icon:const Icon(Icons.person_add_alt_1),tooltip:'Novo técnico'),
      IconButton(onPressed:busy||!permitted?null:()=>_load(offset),icon:const Icon(Icons.refresh),tooltip:'Atualizar')
    ]),body:!permitted?const Center(child:Text('Acesso restrito à administração.')):
      busy?const Center(child:CircularProgressIndicator()):
      error.isNotEmpty?Center(child:Padding(padding:const EdgeInsets.all(24),child:Text(error,textAlign:TextAlign.center))):
      Column(children:[
        const Padding(padding:EdgeInsets.all(16),child:Text(originalRegistrationWriteQa?'Central Neon • cadastro e vínculos de novos técnicos em homologação.':'Central Neon • somente consulta nesta homologação. O cadastro e a alteração de permissões ainda não estão liberados.')),
        Expanded(child:rows.isEmpty?const Center(child:Text('Nenhum usuário nesta página.')):
          ListView.builder(itemCount:rows.length,itemBuilder:(context,index){
            final r=rows[index];
            final active=r['active']==true&&r['legacyActive']==true;
            return Card(child:ListTile(
              leading:Icon(active?Icons.check_circle_outline:Icons.block),
              title:Text(r['name'] as String),
              subtitle:Text(role(r['role'])+(r['allCompanies']==true?' • Todas as empresas':' • Escopo restrito')),
              trailing:Text(active?'Ativo':'Inativo'),
              onTap:originalRegistrationWriteQa&&r['role']=='tecnico'?()=>_manage(r):null));
          })),
        SafeArea(top:false,child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          TextButton(onPressed:offset>0?()=>_load(offset-pageSize):null,child:const Text('Anterior')),
          Text('Página '+(offset~/pageSize+1).toString()),
          TextButton(onPressed:rows.length==pageSize&&offset<100000?()=>_load(offset+pageSize):null,child:const Text('Próxima')),
        ]))
      ]));
  }
}
