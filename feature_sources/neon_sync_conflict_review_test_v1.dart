import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/neon_sync_conflict_review.dart';

Map<String,Object?> fixture({bool deleted=false})=>{'table_name':'sectors','record_id':'qa-record',
 'change_json':jsonEncode({'deleted':false,'payload':{'name':'local QA'}}),
 'conflict_json':jsonEncode({'deleted':deleted,'serverVersion':2,
  'payload':deleted?null:{'name':'servidor QA'}})};
void main(){
 testWidgets('requires explicit confirmation and refreshes after decision',(tester)async{
  var choices=<bool>[];
  var rows=[fixture()];
  await tester.pumpWidget(MaterialApp(home:NeonSyncConflictReview(companyName:'QA',
   valid:()=>true,load:()async=>rows,resolve:(r,keep)async{
    choices.add(keep);rows=[];
   })));
  await tester.pumpAndSettle();
  await tester.tap(find.text('sectors — qa-record'));await tester.pumpAndSettle();
  expect(find.text('Versão local'),findsOneWidget);
  await tester.ensureVisible(find.text('Manter local'));
  await tester.tap(find.text('Manter local'));await tester.pumpAndSettle();
  expect(choices,isEmpty);
  await tester.tap(find.text('Cancelar'));await tester.pumpAndSettle();
  expect(choices,isEmpty);
  await tester.tap(find.text('Manter local'));await tester.pumpAndSettle();
  await tester.tap(find.text('Confirmar'));await tester.pumpAndSettle();
  expect(choices,[true]);
  expect(find.text('Nenhum conflito pendente.'),findsOneWidget);
  await tester.pumpWidget(const SizedBox.shrink());
 });
 testWidgets('blocks tombstone and clears expired session',(tester)async{
  var valid=true;
  await tester.pumpWidget(MaterialApp(home:NeonSyncConflictReview(companyName:'QA',
   valid:()=>valid,load:()async=>[fixture(deleted:true)],resolve:(_,__)async{
    fail('must not resolve');
   })));
  await tester.pumpAndSettle();
  await tester.tap(find.text('sectors — qa-record'));await tester.pumpAndSettle();
  expect(find.text('Manter local'),findsNothing);
  valid=false;await tester.pump(const Duration(seconds:1));await tester.pumpAndSettle();
  expect(find.text('Sessão encerrada.'),findsOneWidget);
  expect(find.text('sectors — qa-record'),findsNothing);
  await tester.pumpWidget(const SizedBox.shrink());
 });
}
