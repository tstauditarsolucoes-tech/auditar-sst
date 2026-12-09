import 'package:flutter_test/flutter_test.dart';
import 'package:auditar_cipa_membro/services/neon_cipa_minutes_draft.dart';
void main(){
 test('round trip and optimistic revision',(){
  const draft=NeonCipaMinutesDraft(7,'Decisão da CIPA');
  final recovered=NeonCipaMinutesDraft.decode(draft.encode());
  expect(recovered.content,draft.content);
  expect(recovered.matches(7),true);
  expect(recovered.matches(8),false);
 });
 test('reject malformed schema and oversized content',(){
  expect(()=>NeonCipaMinutesDraft.decode('{"schema":2,"revision":1,"content":"x"}'),throwsStateError);
  expect(()=>const NeonCipaMinutesDraft(-1,'x').encode(),throwsStateError);
  expect(()=>NeonCipaMinutesDraft(1,'x'*20001).encode(),throwsStateError);
 });
}
