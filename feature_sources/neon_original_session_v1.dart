// Same original login and HomeScreen; this is a closed-by-default QA cutover.
// No JWT enters the old auth file, SQLite, or Apps Script transport.
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'neon_device_auth_v1.dart';
import 'neon_original_auth_native_v1.dart'
  if (dart.library.js_interop) 'neon_original_auth_web_v1.dart';
// Keep the existing central-mode gates in the original screens. A bad
// production configuration must still block the legacy path, never fall back.
const neonOriginalQaMode=bool.fromEnvironment('SST_NEON_ORIGINAL_QA',defaultValue:false);
const neonOriginalWebProduction=bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_PRODUCTION',defaultValue:false);
const neonOriginalQa=neonOriginalQaMode||neonOriginalWebProduction;
const neonWebProductionOrigin='https://auditar-sst-prod.fly.dev';
const neonWebProductionEpoch='sst-producao-limpa-20261222';
bool originalCentralConfigAllowed({required bool qa,required bool production,required bool web,required String origin,required String epoch}){
  if(qa==production)return false;
  if(production)return web&&origin==neonWebProductionOrigin&&epoch==neonWebProductionEpoch;
  // QA must not connect to the production tenant, even with a valid HTTPS URL.
  final configured=Uri.tryParse(origin);
  return configured!=null&&configured.scheme=='https'&&configured.host.isNotEmpty&&
    configured.origin!=neonWebProductionOrigin&&epoch!=neonWebProductionEpoch;
}
const neonOriginalOrigin=String.fromEnvironment('SST_NEON_ORIGIN');
const neonOriginalEpoch=String.fromEnvironment('SST_NEON_EPOCH');
// Exact, case-independent-safe QA database identity. The digest binds the
// verified account, legacy user and environment epoch, not a display name.
String originalQaDatabaseName(DeviceProfile profile,String epoch){
  final user=profile.legacyUserId;
  if(user==null||user.isEmpty||profile.account.isEmpty||epoch.isEmpty){
    throw StateError('Identidade de homologação inválida.');
  }
  final digest=sha256.convert(utf8.encode(jsonEncode([profile.account,user,epoch])));
  return 'sst-neon-qa-v1-user-$digest.db';
}
bool originalQaDatabaseAllowed(String path,DeviceProfile profile,String epoch,
    String configuredName,String platform){
  if(!const ['android','windows','web'].contains(platform))return false;
  try{
    final expected=originalQaDatabaseName(profile,epoch);
    final actual=path.replaceAll('\\','/').split('/').last;
    return actual==expected&&(configuredName=='per-user-v1'||configuredName==expected);
  }catch(_){return false;}
}
class NeonOriginalSession {
  static NeonDeviceAuth? _auth;
  static NeonDeviceAuth? get auth=>_auth;
  static bool get signedIn=>_auth?.profile!=null;
  static Future<DeviceProfile> login(String identifier,String password)async{
    if(!originalCentralConfigAllowed(qa:neonOriginalQaMode,production:neonOriginalWebProduction,web:kIsWeb,origin:neonOriginalOrigin,epoch:neonOriginalEpoch)){
      close();
      throw StateError('Configuração do servidor SST não autorizada.');
    }
    if(!identifier.contains('@'))throw StateError('Nesta homologação, utilize o e-mail completo.');
    close();
    final configured=Uri.parse(neonOriginalOrigin);
    // Keep the same original login screen; browser requests must use the
    // authenticated API on the exact HTTPS page origin, never a legacy URL.
    final next=createOriginalAuth(configured,neonOriginalEpoch);
    _auth=next;
    try{
      final p=await next.login(identifier,password);
      if(!identical(_auth,next)||p.legacyUserId==null||(p.companies.isEmpty&&!p.globalAdmin)||
          p.companies.any((c)=>c.legacyId==null||c.legacyId!.isEmpty)||
          p.companies.map((c)=>c.legacyId).toSet().length!=p.companies.length) {
        throw StateError('Vínculos originais ainda não homologados.');
      }
      return p;
    }catch(_){if(identical(_auth,next))close();rethrow;}
  }
  static bool canAccess(String id)=>_auth?.profile?.companies.any((c)=>c.legacyId==id||c.id==id)==true;
  static void close(){_auth?.logout();_auth=null;}
  static Future<Map<String,dynamic>> ai(Map<String,Object?> payload)async{
    final session=_auth,id=payload['companyId'];
    if(session==null||id is! String||!canAccess(id))throw StateError('Selecione uma empresa autorizada.');
    return session.originalAi(id,Map<String,dynamic>.from(payload));
  }
}
