import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'neon_login_pilot_v1.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';

void main() {
  testWidgets('login, authorized companies, revocation, and logout', (tester) async {
    const epoch='sst-homologacao-20261207';
    final token='qa.${base64Url.encode(utf8.encode(jsonEncode({
      'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600
    }))).replaceAll('=','')}.qa';
    var denied=false;
    var calls=0;
    final auth=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
      sender:(method,uri,bearer,body) async {
        calls++;
        if(denied) return const CentralResponse(403,'');
        return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1',
          'epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'Técnico QA',
          'role':'tecnico','requiresCompanyAssignment':false,'companies':[
            {'id':'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa','name':'Empresa QA','role':'technician'}
          ]}}));
      });
    await tester.pumpWidget(MaterialApp(home:NeonLoginPilot(auth:auth)));
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(calls,0);
    expect(find.text('Informe e-mail e senha.'),findsOneWidget);
    Future<void> login() async {
      await tester.enterText(find.byKey(const Key('neon-email')),'qa@example.com');
      await tester.enterText(find.byKey(const Key('neon-password')),'qa-password');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
    }
    await login();
    expect(find.text('Empresa QA'),findsOneWidget);
    expect(find.text('qa-password'),findsNothing);
    denied=true;
    await tester.tap(find.text('Atualizar permissões'));
    await tester.pumpAndSettle();
    expect(find.text('Empresa QA'),findsNothing);
    expect(auth.profile,isNull);
    expect(find.text('Conta sem autorização para o acesso técnico.'),findsOneWidget);
    denied=false;
    await login();
    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();
    expect(auth.profile,isNull);
    expect(find.text('Empresa QA'),findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
