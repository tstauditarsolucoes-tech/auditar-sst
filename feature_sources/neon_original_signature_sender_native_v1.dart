// Reuse authenticated private HTTPS upload; no legacy endpoint.
import 'neon_media_http_v1.dart';
import 'neon_media_queue_v1.dart';
import 'neon_original_save_bridge_v1.dart';
NeonMediaSender originalSignatureSender(String epoch)=>NeonMediaHttp(epoch).upload;

// Reuse the existing verified private image download contract.
OriginalSignatureReader originalSignatureReader(String epoch)=>(origin,token,company,record,ref)=>NeonMediaHttp(epoch).downloadInspectionSignature(origin,token,companyId:company,recordId:record,assetId:ref['assetId'] as String,mime:ref['mime'] as String,checksum:ref['sha256'] as String,size:ref['size'] as int);
