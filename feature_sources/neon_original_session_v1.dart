// Same original login and HomeScreen; this is a closed-by-default QA cutover.
// No JWT enters the old auth file, SQLite, or Apps Script transport.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'neon_device_auth_v1.dart';
import 'neon_browser_transport_v1.dart';
const neonOriginalQa=bool.fromEnvironment('SST_NEON_ORIGINAL_QA',defaultValue:false);
const neonOriginalOrigin=String.fromEnvironment('SST_NEON_ORIGIN');
const neonOriginalEpoch=String.fromEnvironment('SST_NEON_EPOCH');
class NeonOriginalSession {
  static NeonDeviceAuth? _auth;
  static NeonDeviceAuth? get auth=>_auth;
  static bool get signedIn=>_auth?.profile!=null;
  static Future<DeviceProfile> login(String identifier,String password)async{
    if(!neonOriginalQa)throw StateError('Migração não habilitada.');
    if(!identifier.contains('@'))throw StateError('Nesta homologação, utilize o e-mail completo.');
    close();
    final configured=Uri.parse(neonOriginalOrigin);
    // Keep the same original login screen; browser requests must use the
    // authenticated API on the exact HTTPS page origin, never a legacy URL.
    final next=kIsWeb
        ? NeonBrowserTransport.originalPage(configured).auth(neonOriginalEpoch)
        : NeonDeviceAuth(origin:configured,epoch:neonOriginalEpoch);
    _auth=next;
    try{
      final p=await next.login(identifier,password);
      if(!identical(_auth,next)||p.legacyUserId==null||p.companies.isEmpty||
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
