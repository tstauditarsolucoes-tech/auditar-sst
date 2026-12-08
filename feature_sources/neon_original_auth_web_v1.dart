import 'neon_device_auth_v1.dart';
import 'neon_browser_transport_v1.dart';
// Browser transport refuses cross-origin and non-HTTPS login.
NeonDeviceAuth createOriginalAuth(Uri origin,String epoch)=>NeonBrowserTransport.originalPage(origin).auth(epoch);
