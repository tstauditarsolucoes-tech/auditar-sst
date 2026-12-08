import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:auditar_cipa_membro/services/neon_cipa_photo.dart';
void main(){
 test('photo creates fresh bounded JPEG raster',(){
  final source=img.Image(width:1800,height:900);
  img.fill(source,color:img.ColorRgb8(20,100,180));
  final bytes=prepareCipaPhoto(img.encodePng(source));
  expect(bytes.length,lessThanOrEqualTo(1048576));
  final decoded=img.decodeJpg(bytes)!;
  expect(decoded.width,1600);expect(decoded.height,800);
  expect(decoded.exif.isEmpty,true);
 });
 test('invalid image rejected',()=>expect(()=>prepareCipaPhoto(Uint8List(32)),throwsStateError));
}
