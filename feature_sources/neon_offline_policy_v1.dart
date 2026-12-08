// Isolated offline authorization policy. No cloud JWT or password in storage.
// Production store must be OS-protected and local unlock must authenticate the user.
import 'dart:convert';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';

abstract interface class OfflineGrantStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}
class OfflineAccess {
  final String account,companyId,epoch,deviceId;
  final DateTime expiresAt;
  const OfflineAccess._(this.account,this.companyId,this.epoch,this.deviceId,this.expiresAt);
}
class NeonOfflinePolicy {
  final NeonDeviceAuth _auth;
  final OfflineGrantStore _store;
  final Future<bool> Function() _unlock;
  final DateTime Function() _clock;
  final String deviceId;
  bool _busy=false;
  int _generation=0,_lastCheck=0;
  OfflineAccess? _active;
  static const duration=Duration(hours:24);
  static final _uuid=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  NeonOfflinePolicy({required NeonDeviceAuth auth,required OfflineGrantStore store,
    required Future<bool> Function() unlock,required this.deviceId,DateTime Function()? clock})
    :_auth=auth,_store=store,_unlock=unlock,_clock=clock??DateTime.now {
    if(deviceId.isEmpty||deviceId.length>200)throw const FormatException('invalid device');
  }
  Never _deny(String code)=>throw CentralSyncException(code);
  int _now()=>_clock().toUtc().millisecondsSinceEpoch;
  // Explicit enrollment after successful online refresh; one company only.
  Future<void> enroll(String companyId)async{
    if(_busy)_deny('offline_busy');
    _busy=true;_active=null;final generation=_generation;
    try{
      await _store.clear();
      final profile=await _auth.refreshProfile();
      if(!_uuid.hasMatch(companyId)||!profile.companies.any((c)=>c.id==companyId)||
        profile.account.trim().isEmpty||profile.account.length>512)_deny('forbidden');
      if(!await _unlock())_deny('local_unlock_required');
      if(generation!=_generation||!identical(_auth.profile,profile))_deny('session_closed');
      final now=_now();
      await _store.write(jsonEncode({'v':1,'account':profile.account,'companyId':companyId,
        'epoch':_auth.epoch,'origin':_auth.origin.origin,'deviceId':deviceId,
        'issuedAt':now,'lastSeenAt':now,'expiresAt':now+duration.inMilliseconds}));
      if(generation!=_generation){await _store.clear();_deny('session_closed');}
    }catch(_){await _store.clear();rethrow;}finally{_busy=false;}
  }
  // Explicit offline mode, never fallback for rejected online credentials.
  Future<OfflineAccess> open({required String expectedAccount,required String companyId})async{
    if(_busy)_deny('offline_busy');
    _busy=true;_active=null;final generation=_generation;
    _auth.logout();
    try{
      if(!await _unlock())_deny('local_unlock_required');
      final raw=await _store.read();
      if(raw==null||raw.length>4096)_deny('offline_unavailable');
      final p=jsonDecode(raw);
      if(p is! Map<String,dynamic>||p['v']!=1||
         p['account']!=expectedAccount||expectedAccount.isEmpty||
         p['companyId']!=companyId||!_uuid.hasMatch(companyId)||
         p['epoch']!=_auth.epoch||p['origin']!=_auth.origin.origin||p['deviceId']!=deviceId||
         p['issuedAt'] is! int||p['lastSeenAt'] is! int||p['expiresAt'] is! int)_deny('offline_scope_mismatch');
      final issued=p['issuedAt'] as int,last=p['lastSeenAt'] as int,expiry=p['expiresAt'] as int,now=_now();
      if(expiry-issued!=duration.inMilliseconds||last<issued||last>=expiry||
         now<last||now>=expiry)_deny('offline_expired');
      if(generation!=_generation||_auth.profile!=null)_deny('session_closed');
      p['lastSeenAt']=now;
      await _store.write(jsonEncode(p));
      if(generation!=_generation||_auth.profile!=null){await _store.clear();_deny('session_closed');}
      _lastCheck=now;
      final access=OfflineAccess._(expectedAccount,companyId,_auth.epoch,deviceId,DateTime.fromMillisecondsSinceEpoch(expiry,isUtc:true));
      _active=access;return access;
    }on CentralSyncException catch(e){
      if(const ['offline_expired','offline_scope_mismatch','session_closed'].contains(e.code))await _store.clear();
      rethrow;
    }catch(_){await _store.clear();_deny('offline_unavailable');}
    finally{_busy=false;}
  }
  // Must be called before each local operation and on resume.
  bool isValid(OfflineAccess access){
    final now=_now();
    if(_busy||!identical(_active,access)||_auth.profile!=null||now<_lastCheck||
      now>=access.expiresAt.millisecondsSinceEpoch){_active=null;return false;}
    _lastCheck=now;return true;
  }
  // Invoke on explicit sign-out, account switch or online authorization denial.
  Future<void> revoke()async{
    _generation++;_active=null;_auth.logout();await _store.clear();
  }
}
