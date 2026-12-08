import 'dart:typed_data';
import 'neon_device_auth_v1.dart';
import 'neon_browser_transport_v1.dart';
import 'neon_ronda_report_evidence_v1.dart';
import 'neon_sync_transport_v1.dart';

// Original Web renderer reads confirmed assets using the active session.
RondaReportEvidence originalReportEvidence(String company,NeonDeviceAuth? auth,NeonDeviceAuth? Function() current,{NeonBrowserTransport? browser}){
 if(auth==null||!identical(auth,current()))throw const CentralSyncException('authentication_required');
 final profile=auth.profile;
 if(profile==null||!const ['admin','tecnico'].contains(profile.role))throw const CentralSyncException('forbidden');
 final matches=profile.companies.where((c)=>c.legacyId==company||c.id==company).toList();
 if(matches.length!=1)throw const CentralSyncException('forbidden');
 final canonical=matches.single.id;
 final transport=browser??NeonBrowserTransport.originalPage(auth.origin);
 final session=transport.forCompany(auth,canonical);
 bool allowed()=>identical(auth,current())&&auth.profile?.account==profile.account&&
     auth.profile?.companies.any((c)=>c.id==canonical&&(c.legacyId==company||c.id==company))==true;
 return RondaReportEvidence(companyId:company,authorized:allowed,reader:(record,manifest)async{
  final result=<int,Uint8List>{};
  for(final m in manifest){
   if(!allowed())throw const CentralSyncException('session_closed');
   final token=await session.token();
   if(token==null)throw const CentralSyncException('authentication_required');
   final bytes=await transport.rondaPhoto(token,companyId:canonical,recordId:record,
    assetId:m['assetId'] as String,epoch:session.expectedEpoch,mime:m['mime'] as String,
    checksum:m['sha256'] as String,size:m['size'] as int);
   if(!allowed()||await session.token()!=token)throw const CentralSyncException('session_closed');
   result[m['slot'] as int]=bytes;
  }
  return result;
 });
}
