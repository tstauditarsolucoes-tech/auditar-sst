import 'package:flutter_test/flutter_test.dart';
import 'neon_integrated_entry_v1.dart';

void main(){
 testWidgets('pilot defaults disabled and invalid configuration does not connect',(tester)async{
  expect(neonPilotEnabled,false);
  await tester.pumpWidget(neonPilotApp(origin:'',epoch:''));
  expect(find.text('Central de homologação não configurada. Nenhuma conexão iniciada.'),findsOneWidget);
 });
 testWidgets('valid pilot configuration opens isolated login',(tester)async{
  await tester.pumpWidget(neonPilotApp(origin:'https://qa.example',epoch:'sst-homologacao-20261207'));
  expect(find.text('Entrar'),findsOneWidget);
  expect(find.text('Acesso técnico de homologação. Nenhum dado local é enviado automaticamente.'),findsOneWidget);
 });
}
