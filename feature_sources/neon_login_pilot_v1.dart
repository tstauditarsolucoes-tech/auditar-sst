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
