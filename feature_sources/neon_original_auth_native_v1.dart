import 'neon_device_auth_v1.dart';
// Preserve the original native HTTPS transport. No browser-only imports.
NeonDeviceAuth createOriginalAuth(Uri origin,String epoch)=>NeonDeviceAuth(origin:origin,epoch:epoch);
