import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// New raster and JPEG encoding: never copy original EXIF or GPS blocks.
/// The source file is not modified.
Uint8List prepareCipaPhoto(Uint8List bytes)=>_prepare(bytes,1600,1048576);
Uint8List prepareCipaProfilePhoto(Uint8List bytes)=>_prepare(bytes,480,262144);
Uint8List _prepare(Uint8List bytes,int maxSide,int maxBytes){
 if(bytes.length<16||bytes.length>12*1024*1024)throw StateError('Selecione uma imagem de até 12 MB.');
 final decoder=img.findDecoderForData(bytes);
 final info=decoder?.startDecode(bytes);
 if(info==null||info.width<1||info.height<1||info.width*info.height>24000000)throw StateError('Imagem inválida ou grande demais.');
 final source=decoder!.decodeFrame(0);
 if(source==null)throw StateError('Não foi possível ler a imagem.');
 final oriented=img.bakeOrientation(source);
 final reduced=oriented.width>maxSide||oriented.height>maxSide
  ?img.copyResize(oriented,width:oriented.width>=oriented.height?maxSide:null,height:oriented.height>oriented.width?maxSide:null)
  :oriented;
 final rgb=reduced.getBytes(order:img.ChannelOrder.rgb);
 final clean=img.Image.fromBytes(width:reduced.width,height:reduced.height,bytes:rgb.buffer,bytesOffset:rgb.offsetInBytes,numChannels:3,order:img.ChannelOrder.rgb);
 for(final quality in [85,75,65,50,35]){
  final result=img.encodeJpg(clean,quality:quality);
  if(result.length<=maxBytes)return result;
 }
 throw StateError('Não foi possível reduzir a foto ao limite de tamanho.');
}
