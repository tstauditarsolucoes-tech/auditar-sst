import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import '../services/neon_cipa_member_api.dart';
import '../services/neon_cipa_photo.dart';

/// Optional profile image; does not identify or authenticate the member.
class NeonCipaProfilePhoto extends StatefulWidget{
 const NeonCipaProfilePhoto({super.key,required this.api,required this.pickPhoto});
 final NeonCipaMemberApi api;
 final Future<Uint8List?> Function(ImageSource) pickPhoto;
 @override
 State<NeonCipaProfilePhoto> createState()=>_NeonCipaProfilePhotoState();
}
class _NeonCipaProfilePhotoState extends State<NeonCipaProfilePhoto>{
 int? revision;
 Uint8List? stored,pending;
 bool busy=false,confirmed=false,removing=false;
 String message='';
 @override
 void initState(){super.initState();WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)run(load);});}
 @override
 void dispose(){
  if(stored!=null){MemoryImage(stored!).evict();}
  if(pending!=null){MemoryImage(pending!).evict();}
  stored=null;pending=null;super.dispose();
 }
 Future<void> run(Future<void> Function() action)async{
  if(busy||!widget.api.hasSession)return;
  setState((){busy=true;message='';});
  try{await action();}
  catch(e){if(mounted){setState(()=>message=e is StateError?e.message.toString():'Não foi possível atualizar a foto.');}}
  finally{if(mounted){setState(()=>busy=false);}}
 }
 Future<void> load()async{
  final r=await widget.api.readProfilePhoto();
  if(!mounted||!widget.api.hasSession)return;
  if(stored!=null){await MemoryImage(stored!).evict();}
  if(pending!=null){await MemoryImage(pending!).evict();}
  if(!mounted||!widget.api.hasSession)return;
  setState((){revision=r.revision;stored=r.bytes;pending=null;confirmed=false;removing=false;});
 }
 Future<void> pick(ImageSource source)async{
  final bytes=await widget.pickPhoto(source);
  if(bytes==null||!mounted||!widget.api.hasSession)return;
  final prepared=await compute(prepareCipaProfilePhoto,bytes);
  if(!mounted||!widget.api.hasSession)return;
  if(pending!=null){await MemoryImage(pending!).evict();}
  if(!mounted||!widget.api.hasSession)return;
  setState((){pending=prepared;confirmed=false;removing=false;});
 }
 @override
 Widget build(BuildContext context){
  final photo=removing?null:pending??stored;
  return Column(crossAxisAlignment:CrossAxisAlignment.center,children:[
   CircleAvatar(radius:42,foregroundImage:photo==null?null:MemoryImage(photo),child:const Icon(Icons.person_outline,size:40)),
   const SizedBox(height:6),
   const Text('Foto opcional • acesso restrito'),
   if(busy)const LinearProgressIndicator(),
   if(message.isNotEmpty)Text(message),
   TextButton(onPressed:busy?null:()=>run(load),child:Text(revision==null?'Carregar foto':'Atualizar foto do servidor')),
   if(revision!=null)...[
    Wrap(spacing:6,children:[
     TextButton.icon(onPressed:busy?null:()=>run(()=>pick(ImageSource.gallery)),icon:const Icon(Icons.image_outlined),label:const Text('Galeria')),
     if(Theme.of(context).platform==TargetPlatform.android)TextButton.icon(onPressed:busy?null:()=>run(()=>pick(ImageSource.camera)),icon:const Icon(Icons.camera_alt_outlined),label:const Text('Câmera')),
     if(stored!=null)TextButton(onPressed:busy?null:()=>setState((){removing=true;confirmed=false;}),child:const Text('Remover')),
    ]),
    if(pending!=null||removing)...[
     CheckboxListTile(value:confirmed,onChanged:busy?null:(v)=>setState(()=>confirmed=v==true),
      title:Text(removing?'Confirmo a remoção da foto atual.':'Confirmo que a foto é minha e desejo exibi-la apenas no perfil autorizado.')),
     Row(mainAxisAlignment:MainAxisAlignment.center,children:[
      TextButton(onPressed:busy?null:()=>run(load),child:const Text('Cancelar')),
      FilledButton(onPressed:busy||!confirmed?null:()=>run(()async{
       if(removing){await widget.api.removeProfilePhoto(revision!);}
       else{await widget.api.saveProfilePhoto(revision!,pending!);}
       await load();
       if(mounted){setState(()=>message='Foto de perfil atualizada.');}
      }),child:Text(removing?'Excluir foto':'Salvar foto')),
     ]),
    ],
   ],
  ]);
 }
}
