"""Disposable integration harness: actual member module and login patch.
No live API, credentials or operational records. Not the full Auditar build.
"""
from pathlib import Path
import sys
from patch_neon_original_cipa_member_v1 import apply
root=Path(sys.argv[1])
assert 'name: auditar_cipa_entry_qa' in (root/'pubspec.yaml').read_text()
def write(rel,value):
    p=root/rel;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(value,encoding='utf-8')
write('lib/screens/login_screen.dart',"""import 'package:flutter/material.dart';
class LoginScreen extends StatefulWidget {
 const LoginScreen({super.key});
 @override State<LoginScreen> createState()=>_LoginScreenState();
}
class _LoginScreenState extends State<LoginScreen> {
 bool busy=false;
 Widget build(BuildContext context) {
  return Scaffold(body: Column(children:[
   const Text('Login técnico original — fixture'),
   TextButton(onPressed:()=>setState(()=>busy=!busy),child:const Text('Simular operação técnica')),
  ]));
 }
}
""")
write('lib/neon_pilot/neon_original_session_v1.dart',"""const neonOriginalQa=true;
const neonOriginalOrigin='';
class NeonOriginalSession {static bool signedIn=false;}
""")
apply(root,Path(__file__).resolve().parents[1]/'feature_sources')
write('lib/main.dart',"""import 'package:flutter/material.dart';
import 'screens/login_screen.dart';
void main()=>runApp(const MaterialApp(home:LoginScreen()));
""")
default=root/'test/widget_test.dart'
if default.exists():default.unlink()
write('test/member_entry_test.dart',"""import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auditar_cipa_entry_qa/screens/login_screen.dart';
import 'package:auditar_cipa_entry_qa/neon_pilot/neon_original_session_v1.dart';
void main(){
 testWidgets('original login stays intact; member entry separated and closed when busy', (tester)async{
  NeonOriginalSession.signedIn=false;
  await tester.pumpWidget(const MaterialApp(home:LoginScreen()));
  final member=find.text('Minha CIPA — acesso do integrante');
  expect(find.text('Login técnico original — fixture'),findsOneWidget);
  expect(member,findsOneWidget);
  await tester.tap(find.text('Simular operação técnica'));await tester.pump();
  expect(tester.widget<OutlinedButton>(find.ancestor(of:member,matching:find.byWidgetPredicate((w)=>w is OutlinedButton))).onPressed,isNull);
  await tester.tap(find.text('Simular operação técnica'));await tester.pump();
  await tester.tap(member);await tester.pumpAndSettle();
  expect(find.text('Minha CIPA • Auditar'),findsOneWidget);
  expect(find.text('Central de homologação não configurada.'),findsOneWidget);
  await tester.pageBack();await tester.pumpAndSettle();
  expect(find.text('Login técnico original — fixture'),findsOneWidget);
  NeonOriginalSession.signedIn=true;
  await tester.pumpWidget(const MaterialApp(home:LoginScreen(key:ValueKey('signed'))));
  expect(member,findsNothing);
 });
}
""")
