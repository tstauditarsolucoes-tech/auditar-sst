import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:auditar_cipa_membro/services/neon_cipa_correction_draft.dart';
void main(){
 test('encrypted draft binds ciphertext to exact scope and detects tampering',()async{
  final image=Uint8List.fromList([255,216,255,...List<int>.filled(11,0),255,217]);
  final draft=NeonCipaCorrectionDraft(review:'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',beforeNote:'Antes',afterNote:'Depois',before:image);
  final key=await NeonCipaCorrectionCipher.newKey();
  final sealed=await NeonCipaCorrectionCipher.seal('scope-a',key,draft);
  final recovered=await NeonCipaCorrectionCipher.open('scope-a',key,sealed);
  expect(recovered.before,image);expect(recovered.beforeNote,'Antes');
  await expectLater(NeonCipaCorrectionCipher.open('scope-b',key,sealed),throwsA(anything));
  final changed=List<int>.of(sealed);changed[15]^=1;
  await expectLater(NeonCipaCorrectionCipher.open('scope-a',key,changed),throwsA(anything));
 });
 test('reject oversized or invalid photo',(){
  final draft=NeonCipaCorrectionDraft(review:'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',beforeNote:'',afterNote:'',before:Uint8List(16));
  expect(draft.encode,throwsStateError);
 });
}
