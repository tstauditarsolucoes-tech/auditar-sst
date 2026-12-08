import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'neon_ronda_capture_v1.dart';

final jpeg=Uint8List.fromList([255,216,255,1,2,255,217]);
final png=Uint8List.fromList([137,80,78,71,13,10,26,10,1]);
XFile file(Uint8List data)=>XFile.fromData(data,name:'qa',length:data.length);

void main(){
 test('two original slots, camera/gallery, cancellation and defensive copies',()async{
  final results=<XFile?>[file(jpeg),file(png),null];
  final sources=<ImageSource>[];
  final c=NeonRondaCapture(authorized:()=>true,picker:(s)async{sources.add(s);return results.removeAt(0);});
  expect(await c.capture(1,ImageSource.camera),true);
  expect(await c.capture(2,ImageSource.gallery),true);
  expect(await c.capture(1,ImageSource.camera),false);
  expect(sources,[ImageSource.camera,ImageSource.gallery,ImageSource.camera]);
  final copy=c.preview(1)!;copy[0]=0;
  expect(c.preview(1),jpeg);expect(c.preview(2),png);
  final manifest=await c.stage('qa-record',(id,selected)async{
   expect(id,'qa-record');expect(selected.keys,{1,2});
   expect(selected[1],jpeg);expect(selected[2],png);
   selected[1]![0]=0;
   return [{'slot':1},{'slot':2}];
  });
  expect(manifest.length,2);expect(c.preview(1),jpeg);
  c.close();expect(()=>c.preview(1),throwsStateError);
 });
 test('failed stage and invalid replacement preserve previous photo',()async{
  final results=[file(jpeg),file(Uint8List.fromList([1,2,3,4]))];
  final c=NeonRondaCapture(authorized:()=>true,picker:(_)async=>results.removeAt(0));
  await c.capture(1,ImageSource.gallery);
  await expectLater(c.capture(1,ImageSource.gallery),throwsStateError);
  await expectLater(c.stage('qa-record',(_,__)async=>throw StateError('offline')),throwsStateError);
  expect(c.preview(1),jpeg);expect(c.busy,false);
  c.remove(1);expect(c.preview(1),isNull);c.close();
 });
 test('logout while picker is open blocks result and concurrent captures',()async{
  var authorized=true;final pending=Completer<XFile?>();
  final c=NeonRondaCapture(authorized:()=>authorized,picker:(_)=>pending.future);
  final first=c.capture(1,ImageSource.camera);
  await expectLater(c.capture(2,ImageSource.gallery),throwsStateError);
  authorized=false;pending.complete(file(jpeg));
  await expectLater(first,throwsStateError);
  expect(()=>c.preview(1),throwsStateError);c.close();
 });
}
