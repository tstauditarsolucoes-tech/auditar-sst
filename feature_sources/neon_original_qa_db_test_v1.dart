import 'package:flutter_test/flutter_test.dart';
import '../lib/neon_pilot/neon_device_auth_v1.dart';
import '../lib/neon_pilot/neon_original_session_v1.dart';

DeviceProfile profile(String account,String? user)=>DeviceProfile(
  account,'QA','tecnico',const [],legacyUserId:user);

void main(){
  const epoch='sst-homologacao-20261208-v1';
  final a=profile('test-account-a','user-A');
  final b=profile('test-account-b','user-A');
  final c=profile('test-account-a','user-a');
  test('QA database names stable and separate for account, user and epoch',(){
    final n=originalQaDatabaseName(a,epoch);
    expect(n, matches(RegExp(r'^sst-neon-qa-v1-user-[0-9a-f]{64}\.db$')));
    expect(originalQaDatabaseName(a,epoch),n);
    expect(originalQaDatabaseName(b,epoch),isNot(n));
    expect(originalQaDatabaseName(c,epoch),isNot(n));
    expect(originalQaDatabaseName(a,'another-epoch'),isNot(n));
    expect(()=>originalQaDatabaseName(profile('a',null),epoch),throwsStateError);
  });
  test('save gate permits only exact database for verified profile',(){
    final n=originalQaDatabaseName(a,epoch);
    for(final platform in ['android','windows','web']){
      expect(originalQaDatabaseAllowed('/lab/$n',a,epoch,'per-user-v1',platform),isTrue);
      expect(originalQaDatabaseAllowed('C:\\lab\\$n',a,epoch,'per-user-v1',platform),isTrue);
      expect(originalQaDatabaseAllowed(n,a,epoch,n,platform),isTrue);
      for(final bad in ['auditar_sst.db','auditar_sst_user-A.db','sst-neon-qa-v1-bootstrap.db',originalQaDatabaseName(b,epoch),n.toUpperCase()]){
        expect(originalQaDatabaseAllowed(bad,a,epoch,'per-user-v1',platform),isFalse);
      }
      expect(originalQaDatabaseAllowed(n,a,epoch,'',platform),isFalse);
      expect(originalQaDatabaseAllowed(n,a,epoch,'wrong',platform),isFalse);
    }
    expect(originalQaDatabaseAllowed(n,a,epoch,'per-user-v1','unknown'),isFalse);
  });
}
