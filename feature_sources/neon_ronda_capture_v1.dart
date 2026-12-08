// Adapter for the existing Ronda Expressa photo slots; no filesystem paths.
// Opt-in QA only. The original screen still owns its draft and save flow.
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';

typedef RondaPicker = Future<XFile?> Function(ImageSource source);
typedef RondaStage = Future<List<Map<String,dynamic>>> Function(String recordId,Map<int,Uint8List> selected);

class NeonRondaCapture {
  static const maxBytes=3*1024*1024;
  final RondaPicker _pick;
  final bool Function() _authorized;
  final Map<int,Uint8List> _slots={};
  bool _busy=false,_closed=false;
  NeonRondaCapture({required bool Function() authorized,RondaPicker? picker})
    :_authorized=authorized,_pick=picker??_platformPick;
  static Future<XFile?> _platformPick(ImageSource source)=>ImagePicker().pickImage(
    source:source,maxWidth:1920,maxHeight:1920,imageQuality:82,requestFullMetadata:false);
  void _check(){if(_closed||!_authorized())throw StateError('Sessão de captura encerrada.');}
  void _slot(int slot){if(slot!=1&&slot!=2)throw ArgumentError.value(slot,'slot');}
  bool get busy=>_busy;
  Uint8List? preview(int slot){
    _check();_slot(slot);final bytes=_slots[slot];
    return bytes==null?null:Uint8List.fromList(bytes);
  }
  static bool _valid(Uint8List b){
    if(b.length<4||b.length>maxBytes)return false;
    if(b[0]==255&&b[1]==216&&b[2]==255&&b[b.length-2]==255&&b.last==217)return true;
    return b.length>=8&&[137,80,78,71,13,10,26,10].asMap().entries.every((e)=>b[e.key]==e.value);
  }
  Future<bool> capture(int slot,ImageSource source)async{
    _check();_slot(slot);
    if(_busy)throw StateError('Captura ou salvamento em andamento.');
    _busy=true;
    try{
      final file=await _pick(source);
      _check();
      if(file==null)return false; // cancel never clears the existing photo
      final size=await file.length();
      _check();
      if(size<4||size>maxBytes)throw StateError('Foto fora do limite de 3 MiB.');
      final bytes=await file.readAsBytes();
      _check();
      if(bytes.length!=size||!_valid(bytes))throw StateError('Foto JPEG ou PNG inválida.');
      _slots[slot]=Uint8List.fromList(bytes);
      return true;
    }finally{_busy=false;}
  }
  void remove(int slot){
    _check();_slot(slot);
    if(_busy)throw StateError('Captura ou salvamento em andamento.');
    _slots.remove(slot);
  }
  Future<List<Map<String,dynamic>>> stage(String recordId,RondaStage persist)async{
    _check();
    if(_busy)throw StateError('Captura ou salvamento em andamento.');
    if(_slots.isEmpty)throw StateError('Selecione pelo menos uma foto.');
    _busy=true;
    try{
      final copy={for(final e in _slots.entries)e.key:Uint8List.fromList(e.value)};
      final manifest=await persist(recordId,copy);
      _check();
      // Preserve previews even on successful staging. Only original form
      // may clear its draft after a confirmed local save.
      return manifest;
    }finally{_busy=false;}
  }
  void close(){_closed=true;_slots.clear();}
}
