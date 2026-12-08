import 'package:flutter/material.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_company_followup_v1.dart';

/// Isolated QA screen. Never opens the legacy home or accesses its database.
/// The supplied auth instance must be dedicated to this screen.
class NeonLoginPilot extends StatefulWidget {
  const NeonLoginPilot({super.key, required this.auth});
  final NeonDeviceAuth auth;
  @override
  State<NeonLoginPilot> createState() => _NeonLoginPilotState();
}

class _NeonLoginPilotState extends State<NeonLoginPilot> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  DeviceProfile? _profile;

  @override
  void dispose() {
    widget.auth.logout();
    _password.clear();
    _password.dispose();
    _email.dispose();
    super.dispose();
  }

  String _message(Object e) {
    final code = e is CentralSyncException ? e.code : '';
    return switch (code) {
      'authentication_required' => 'Credenciais inválidas ou sessão expirada.',
      'forbidden' => 'Conta sem autorização para o acesso técnico.',
      'connection_unavailable' => 'Sem conexão com a Central. Tente novamente.',
      'central_not_ready' || 'epoch_mismatch' => 'Central ainda não disponível para esta versão.',
      _ => 'Não foi possível validar o acesso.',
    };
  }

  Future<void> _run({required bool refresh}) async {
    if (_busy) return;
    if (!refresh && (!_email.text.trim().contains('@') || _password.text.isEmpty)) {
      setState(() => _error = 'Informe e-mail e senha.');
      return;
    }
    final email = _email.text.trim();
    final password = _password.text;
    _password.clear();
    setState(() { _busy = true; _error = null; });
    try {
      final profile = refresh
          ? await widget.auth.refreshProfile()
          : await widget.auth.login(email, password);
      if (mounted) setState(() => _profile = profile);
    } catch (e) {
      // Fail closed: do not display stale access after a failed refresh.
      widget.auth.logout();
      if (mounted) setState(() { _profile = null; _error = _message(e); });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _logout() {
    widget.auth.logout();
    _password.clear();
    setState(() { _profile = null; _error = null; });
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Auditar SST — Homologação')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Acesso técnico de homologação. Nenhum dado local é enviado automaticamente.'),
                  const SizedBox(height: 16),
                  if (profile == null) ...[
                    TextField(key: const Key('neon-email'), controller: _email,
                      enabled: !_busy, keyboardType: TextInputType.emailAddress,
                      autocorrect: false, decoration: const InputDecoration(labelText: 'E-mail')),
                    TextField(key: const Key('neon-password'), controller: _password,
                      enabled: !_busy, obscureText: true, autocorrect: false,
                      enableSuggestions: false, decoration: const InputDecoration(labelText: 'Senha')),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _busy ? null : () => _run(refresh: false),
                      child: const Text('Entrar')),
                  ] else ...[
                    Text(profile.name, style: Theme.of(context).textTheme.titleLarge),
                    if(profile.globalAdmin)OutlinedButton.icon(onPressed:_busy?null:()async{
                      await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>NeonAdminSupervision(auth:widget.auth)));
                      if(mounted)setState(()=>_profile=widget.auth.profile);
                    },icon:const Icon(Icons.admin_panel_settings),label:const Text('Central administrativa')),
                    const Text('Empresas autorizadas'),
                    if (profile.needsCompanyAssignment)
                      const Text('Nenhuma empresa vinculada. Procure a administração.'),
                    if (!_busy)
                      for (final company in profile.companies)
                        ListTile(title: Text(company.name), leading: const Icon(Icons.business),
                        subtitle:const Text('Acompanhamento e relatórios'), trailing:const Icon(Icons.chevron_right),
                        onTap:()async{
                          await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>NeonCompanyFollowup(auth:widget.auth,company:company)));
                          if(mounted)setState(()=>_profile=widget.auth.profile);
                        }),
                    OutlinedButton(onPressed: _busy ? null : () => _run(refresh: true),
                      child: const Text('Atualizar permissões')),
                    TextButton(onPressed: _busy ? null : _logout, child: const Text('Sair')),
                  ],
                  if (_busy) const LinearProgressIndicator(),
                  if (_error != null) Text(_error!, key: const Key('neon-error'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NeonAdminSupervision extends StatefulWidget{
 const NeonAdminSupervision({super.key,required this.auth});
 final NeonDeviceAuth auth;
 @override State<NeonAdminSupervision> createState()=>_NeonAdminSupervisionState();
}
class _NeonAdminSupervisionState extends State<NeonAdminSupervision>{
 int days=30;
 bool busy=false;
 String error='';
 Map<String,dynamic>? overview,supervision;
 bool get allowed=>widget.auth.profile?.globalAdmin==true;
 @override void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)load();});}
 Future<void> load()async{
  if(busy||!allowed)return;
  setState((){busy=true;error='';overview=null;supervision=null;});
  try{
   final o=await widget.auth.adminOverview();
   final s=await widget.auth.technicianSupervision(days:days);
   if(mounted&&allowed)setState((){overview=o;supervision=s;});
  }catch(_){if(mounted)setState(()=>error='Não foi possível consultar os indicadores. Nenhum dado anterior será exibido.');}
  finally{if(mounted){if(!allowed){Navigator.of(context).pop();}else{setState(()=>busy=false);}}}
 }
 static const labels={'users':'Usuários','activeUsers':'Usuários ativos','companies':'Empresas','pendingCorrections':'Adequações pendentes','inspections':'Inspeções não arquivadas','verifiedDocuments':'Documentos verificados','syncRecords':'Registros sincronizados'};
 static const productivity={'inspections':'Inspeções','nonConformities':'Não conformidades','actionPlans':'Planos de ação','photos':'Fotos','other':'Outros registros'};
 @override Widget build(BuildContext context){
  final o=overview,s=supervision;
  return Scaffold(appBar:AppBar(title:const Text('Central administrativa')),body:SafeArea(child:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('Visão de supervisão — acesso exclusivo ADM global.'),
   DropdownButtonFormField<int>(value:days,decoration:const InputDecoration(labelText:'Período de registros'),items:[for(final n in [7,15,30,60,90])DropdownMenuItem(value:n,child:Text('$n dias'))],onChanged:busy?null:(v){if(v!=null){setState(()=>days=v);load();}}),
   OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Atualizar indicadores')),
   if(busy)const LinearProgressIndicator(),
   if(error.isNotEmpty)Text(error),
   if(o!=null&&allowed)...[
    Text('Visão geral (total da base)',style:Theme.of(context).textTheme.titleLarge),
    Wrap(spacing:8,runSpacing:8,children:[for(final e in labels.entries)Chip(label:Text(e.value+': '+o[e.key].toString()))]),
   ],
   if(s!=null&&allowed)...[
    const Divider(),
    Text('Supervisão dos técnicos',style:Theme.of(context).textTheme.titleLarge),
    const Text('Atividade recente significa última gravação sincronizada; não indica presença online nem serviços concluídos.'),
    Text('Atualizado em: '+s['generatedAt'].toString()),
    Text('Técnicos: '+s['summary']['technicians'].toString()+' • atividade nos últimos 15 minutos: '+s['summary']['recent'].toString()),
    if((s['technicians'] as List).isEmpty)const Text('Nenhum técnico cadastrado neste recorte.'),
    for(final t in (s['technicians'] as List).whereType<Map>())Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(t['name'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
     Text(t['status']=='Ausente'?'Sem atividade recente':t['status'].toString()),
     Text('Última sincronização: '+((t['lastActivityAt'] as String).isEmpty?'Sem registro':t['lastActivityAt'].toString())),
     Text('Plataformas: '+(t['platforms'] as List).join(', ')),
     Wrap(spacing:6,runSpacing:6,children:[for(final e in productivity.entries)Chip(label:Text(e.value+': '+t['productivity'][e.key].toString()))]),
    ]))),
    const Divider(),Text('Registros recentes (até 50)',style:Theme.of(context).textTheme.titleLarge),
    if((s['events'] as List).isEmpty)const Text('Nenhum registro no período.'),
    for(final e in (s['events'] as List).whereType<Map>())ListTile(title:Text(e['userName'].toString()),subtitle:Text(e['at'].toString()+' • '+e['entityType'].toString()),trailing:Text(e['action']=='record_delete'?'Exclusão':'Sincronização')),
   ],
  ])));
 }
}
