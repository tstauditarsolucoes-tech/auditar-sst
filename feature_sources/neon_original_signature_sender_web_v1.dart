// Same-origin Web transport verifies every server receipt field.
import 'dart:convert';
import 'neon_browser_transport_v1.dart';
import 'neon_media_queue_v1.dart';
import 'neon_sync_transport_v1.dart';
NeonMediaSender originalSignatureSender(String epoch)=>(origin,token,item)async{
 if(item.kind!='signature')throw const CentralSyncException('invalid_scope');
 final browser=NeonBrowserTransport.originalPage(origin);
 await browser.uploadInspectionMedia(token,companyId:item.companyId,recordId:item.recordId,
  assetId:item.assetId,epoch:epoch,kind:item.kind,mime:item.mime,checksum:item.checksum,bytes:item.bytes);
 return CentralResponse(200,jsonEncode({'ok':true,'asset':item.metadata}));
};
