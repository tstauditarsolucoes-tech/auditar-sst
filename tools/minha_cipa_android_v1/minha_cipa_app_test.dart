import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minha_cipa/main.dart';

void main(){
 testWidgets('Minha CIPA abre direto na entrada do integrante, sem telas do técnico',(tester)async{
  await tester.pumpWidget(const MinhaCipaApp());
  await tester.pump();
  expect(find.text('Minha CIPA • Auditar'),findsOneWidget);
  expect(find.text('Acesso individual do integrante da CIPA'),findsOneWidget);
  expect(find.widgetWithText(FilledButton,'Entrar'),findsOneWidget);
  expect(find.textContaining('Auditar SST'),findsNothing);
 });
}
