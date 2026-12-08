import 'dart:typed_data';
import 'neon_original_ronda_photos_v1.dart';
import 'neon_sync_transport_v1.dart';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const r='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
void check(bool b,String m){if(!b)throw StateError(m);}
void main(){
 final image=Uint8List.fromList([255,216,255,1,2,255,217]);
 final other=Uint8List.fromList([255,216,255,3,4,255,217]);
 final p=NeonOriginalRondaPhotos(companyId:c,recordId:r,selected:{2:other,1:image});
 final repeat=NeonOriginalRondaPhotos(companyId:c,recordId:r,selected:{1:image,2:other});
 check(p.photos.length==2&&p.photos.first.slot==1&&p.photos.last.slot==2,'two ordered slots');
 check(p.photos.first.assetId==repeat.photos.first.assetId&&p.photos.last.assetId==repeat.photos.last.assetId,'retry stable');
 final same=NeonOriginalRondaPhotos(companyId:c,recordId:r,selected:{1:image,2:image});
 check(same.photos.first.assetId!=same.photos.last.assetId,'slot separation');
 final changed=NeonOriginalRondaPhotos(companyId:c,recordId:r,selected:{1:other});
 check(changed.photos.first.assetId!=p.photos.first.assetId,'immutable new image');
 check(p.mediaRecordId=='ronda-'+r,'separate record namespace');
 check(p.manifest.every((m)=>m.length==5&&!m.containsKey('path')&&!m.containsKey('bytes')),'metadata only');
 image[3]=9;check(p.photos.first.bytes[3]==1,'frozen bytes');
 try{NeonOriginalRondaPhotos(companyId:c,recordId:r,selected:{3:image});throw StateError('invalid slot accepted');}
 on CentralSyncException catch(e){check(e.code=='invalid_scope','invalid slot rejected');}
 print('NEON_ORIGINAL_RONDA_PHOTOS_QA_OK');
}
