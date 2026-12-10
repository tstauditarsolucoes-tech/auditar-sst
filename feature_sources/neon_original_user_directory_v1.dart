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
  Future<void> _manage([Map<String,dynamic>? row,bool invitation=false])async{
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
        return AlertDialog(title:Text(row==null?(invitation?'Solicitar convite':'Novo técnico'):'Editar técnico'),
          content:SizedBox(width:460,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            TextField(controller:name,maxLength:200,onChanged:(_)=>update((){}),decoration:const InputDecoration(labelText:'Nome completo')),
            if(row==null)...[
              TextField(controller:email,keyboardType:TextInputType.emailAddress,maxLength:254,onChanged:(_)=>update((){}),decoration:const InputDecoration(labelText:'E-mail verificado no Neon Auth')),
              Text(invitation?'Registre a solicitação para uma conta técnica. O e-mail e a senha devem ser configurados e verificados no Neon Auth antes da conclusão. Nenhuma mensagem é enviada automaticamente.':'A conta deve existir e estar verificada no provedor. O cadastro será criado inativo, sem envio de senha.'),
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
            FilledButton(onPressed:valid?()=>Navigator.pop(ctx,true):null,child:Text(row==null?(invitation?'Registrar solicitação':'Preparar cadastro'):'Confirmar alterações'))]);
      }));
      if(confirmed!=true||!mounted||!identical(auth,NeonOriginalSession.auth)||auth.profile?.globalAdmin!=true)return;
      final ids=selected.toList()..sort();
      if(row==null){
        if(invitation){
          await auth.createTechnicianInvitation(email.text,name.text,ids);
          _message('Solicitação registrada. Nenhum e-mail enviado. Verifique a conta no provedor.');
        }else{
          await auth.prepareOriginalTechnician(email.text,name.text,ids);
          _message('Cadastro preparado. Ative o técnico explicitamente após revisar os vínculos.');
        }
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
  Future<void> _invitations()async{
    final auth=NeonOriginalSession.auth;
    if(!originalRegistrationWriteQa||busy||auth==null||auth.profile?.globalAdmin!=true)return;
    setState(()=>busy=true);
    var page=0;
    try{
      while(mounted&&identical(auth,NeonOriginalSession.auth)&&auth.profile?.globalAdmin==true){
        final items=await auth.technicianInvitations(limit:pageSize,offset:page);
        if(!mounted||!identical(auth,NeonOriginalSession.auth))return;
        final choice=await showDialog<Map<String,String>>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('Solicitações de convite'),
          content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Registros pendentes não representam e-mails enviados. Configure a conta no Neon Auth e confirme a verificação antes de concluir.'),
            const SizedBox(height:12),
            if(items.isEmpty)const Text('Nenhuma solicitação nesta página.'),
            for(final item in items) Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(item['name'] as String,style:const TextStyle(fontWeight:FontWeight.bold)),
              Text(item['email'] as String),
              Text(switch(item['status']){'pending'=>'Aguardando verificação','completed'=>'Cadastro concluído','cancelled'=>'Cancelado','expired'=>'Expirado',_=>'Indisponível'}),
              if(item['status']=='pending'||item['status']=='expired')Wrap(children:[
                if(item['status']=='pending')TextButton(onPressed:()=>Navigator.pop(ctx,{'action':'complete','id':item['id'] as String}),child:const Text('Concluir cadastro')),
                TextButton(onPressed:()=>Navigator.pop(ctx,{'action':'cancel','id':item['id'] as String}),child:const Text('Cancelar solicitação')),
              ])
            ]))),
            Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              TextButton(onPressed:page>0?()=>Navigator.pop(ctx,{'action':'previous'}):null,child:const Text('Anterior')),
              Text('Página '+(page~/pageSize+1).toString()),
              TextButton(onPressed:items.length==pageSize&&page<100000?()=>Navigator.pop(ctx,{'action':'next'}):null,child:const Text('Próxima')),
            ])
          ]))),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,{'action':'new'}),child:const Text('Nova solicitação'))]));
        if(choice==null||!mounted||!identical(auth,NeonOriginalSession.auth)||auth.profile?.globalAdmin!=true)return;
        final action=choice['action'];
        if(action=='previous'){page-=pageSize;continue;}
        if(action=='next'){page+=pageSize;continue;}
        if(action=='new'){setState(()=>busy=false);await _manage(null,true);return;}
        if(action!='complete'&&action!='cancel')return;
        final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:Text(action=='complete'?'Concluir cadastro?':'Cancelar solicitação?'),
          content:Text(action=='complete'?'A conta deve estar verificada no Neon Auth. O técnico permanecerá inativo até autorização explícita.':'O cancelamento não exclui contas no provedor nem registros existentes.'),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Voltar')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar'))]));
        if(confirmed!=true)continue;
        if(!mounted||!identical(auth,NeonOriginalSession.auth)||auth.profile?.globalAdmin!=true)return;
        await auth.finishTechnicianInvitation(choice['id']!,action!);
        _message(action=='complete'?'Cadastro concluído. Revise e ative o técnico na lista.':'Solicitação cancelada.');
        if(action=='complete'){await _load(0);if(mounted)setState(()=>busy=true);}
      }
    }catch(_){_message('Operação não confirmada. Verifique o provedor e os vínculos antes de tentar novamente.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> _companies()async{
    final auth=NeonOriginalSession.auth;
    if(!originalRegistrationWriteQa||busy||auth==null||auth.profile?.globalAdmin!=true)return;
    setState(()=>busy=true);
    var page=0;
    try{
      while(mounted&&identical(auth,NeonOriginalSession.auth)&&auth.profile?.globalAdmin==true){
        final items=await auth.originalCompanyDirectory(limit:pageSize,offset:page);
        if(!mounted||!identical(auth,NeonOriginalSession.auth)||auth.profile?.globalAdmin!=true)return;
        final choice=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('Situação das empresas'),
          content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Consulta na Central Neon. O arquivamento e a restauração ainda não estão liberados nesta tela. Nenhum dado local será excluído.'),
            const SizedBox(height:12),
            if(items.isEmpty)const Text('Nenhuma empresa nesta página.'),
            for(final company in items) ListTile(
              contentPadding:EdgeInsets.zero,
              leading:Icon(company['active']==true?Icons.business:Icons.archive_outlined),
              title:Text(company['name'] as String),
              subtitle:Text([if(company['cnpj']!=null)company['cnpj'],if(company['city']!=null)company['city'],if(company['uf']!=null)company['uf']].join(' • ')),
              trailing:Text(company['active']==true?'Ativa':'Arquivada'),
            ),
            Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              TextButton(onPressed:page>0?()=>Navigator.pop(ctx,'previous'):null,child:const Text('Anterior')),
              Text('Página '+(page~/pageSize+1).toString()),
              TextButton(onPressed:items.length==pageSize&&page<100000?()=>Navigator.pop(ctx,'next'):null,child:const Text('Próxima')),
            ])
          ]))),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fechar'))]));
        if(choice=='previous'){page-=pageSize;continue;}
        if(choice=='next'){page+=pageSize;continue;}
        return;
      }
    }catch(_){_message('Consulta indisponível. Confira a sessão administrativa e a Central.');}
    finally{if(mounted)setState(()=>busy=false);}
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
      if(originalRegistrationWriteQa)IconButton(onPressed:busy||!permitted?null:()=>_invitations(),icon:const Icon(Icons.mail_outline),tooltip:'Solicitações de convite'),
      if(originalRegistrationWriteQa)IconButton(onPressed:busy||!permitted?null:()=>_companies(),icon:const Icon(Icons.business_outlined),tooltip:'Situação das empresas'),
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
