import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'neon_offline_native_v1.dart';
import 'neon_sync_transport_v1.dart';

void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 test('unsupported operating systems deny access',()async{
  if(Platform.isWindows||Platform.isAndroid)return;
  expect(()=>NeonNativeOfflineStore(),throwsA(isA<CentralSyncException>()));
  expect(await NeonNativeLocalUnlock().call(),false);
 });
 test('native store only removes its own key (mock backend)',()async{
  if(!Platform.isWindows&&!Platform.isAndroid)return;
  FlutterSecureStorage.setMockInitialValues({'unrelated':'preserved'});
  const storage=FlutterSecureStorage();
  final store=NeonNativeOfflineStore(storage:storage);
  expect(await store.read(),isNull);
  await store.write('{"v":1}');
  expect(await store.read(),'{"v":1}');
  await expectLater(store.write(''),throwsA(isA<CentralSyncException>()));
  await store.clear();
  expect(await store.read(),isNull);
  expect(await storage.read(key:'unrelated'),'preserved');
 });
}
