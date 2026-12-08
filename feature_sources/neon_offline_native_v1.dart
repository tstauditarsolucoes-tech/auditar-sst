// Native OS adapters for the isolated SST offline policy.
// Only Android/Windows. No plaintext fallback or shared preferences fallback.
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'neon_device_auth_v1.dart';
import 'neon_offline_policy_v1.dart';
import 'neon_sync_transport_v1.dart';

class NeonNativeOfflineStore implements OfflineGrantStore {
  static const key='auditar_sst_neon_offline_grant_v1';
  final FlutterSecureStorage _storage;
  NeonNativeOfflineStore({FlutterSecureStorage? storage})
    :_storage=storage??const FlutterSecureStorage() {
    if(!Platform.isAndroid&&!Platform.isWindows){
      throw CentralSyncException('offline_platform_unsupported');
    }
  }
  @override
  Future<String?> read()async{
    final value=await _storage.read(key:key);
    if(value!=null&&(value.isEmpty||value.length>4096)){
      throw CentralSyncException('offline_store_invalid');
    }
    return value;
  }
  @override
  Future<void> write(String value)async{
    if(value.isEmpty||value.length>4096){
      throw CentralSyncException('offline_store_invalid');
    }
    await _storage.write(key:key,value:value);
    if(await _storage.read(key:key)!=value){
      throw CentralSyncException('offline_store_failed');
    }
  }
  @override
  Future<void> clear()async{
    // Delete only this grant, never other credentials or business data.
    await _storage.delete(key:key);
    if(await _storage.read(key:key)!=null){
      throw CentralSyncException('offline_store_failed');
    }
  }
}

class NeonNativeLocalUnlock {
  final LocalAuthentication _local;
  bool _busy=false;
  NeonNativeLocalUnlock({LocalAuthentication? local}):_local=local??LocalAuthentication();
  Future<bool> call()async{
    if(!Platform.isAndroid&&!Platform.isWindows||_busy)return false;
    _busy=true;
    try{
      if(!await _local.isDeviceSupported())return false;
      return await _local.authenticate(
        localizedReason:'Confirme sua identidade para acessar o Auditar SST offline.',
        options:const AuthenticationOptions(
          biometricOnly:false,stickyAuth:false,useErrorDialogs:false,sensitiveTransaction:true));
    }catch(_){return false;}finally{_busy=false;}
  }
}
NeonOfflinePolicy createNativeOfflinePolicy({required NeonDeviceAuth auth,required String deviceId}){
  final store=NeonNativeOfflineStore(),unlock=NeonNativeLocalUnlock();
  return NeonOfflinePolicy(auth:auth,store:store,unlock:unlock.call,deviceId:deviceId);
}
