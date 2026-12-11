import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:signature/signature.dart';
import '../database.dart';
import '../models.dart';
import '../services/auth_service.dart';
import '../services/sst_activity_photo_pdf.dart';

/// Native local pilot. No cloud upload or email dispatch is performed here.
class SstActivityPhotoScreen extends StatefulWidget {
  const SstActivityPhotoScreen({super.key, required this.company});
  final Company company;
  @override
  State<SstActivityPhotoScreen> createState() => _SstActivityPhotoScreenState();
}
class _SstActivityPhotoScreenState extends State<SstActivityPhotoScreen> {
  final location = TextEditingController(), responsible = TextEditingController(),
      duration = TextEditingController(), participants = TextEditingController();
  final photos = <SstActivityPhoto>[];
  final picker = ImagePicker();
  late final String owner = AppDatabase.activeUserId.toString();
  String activity = SstActivityPhotoPdf.categories.first;
  DateTime date = DateTime.now();
  Directory? directory;
  List<File> archive = [];
  Uint8List? signature;
  bool busy = true;
  String? failure;
  bool get allowed => owner.isNotEmpty && owner != 'null' &&
      AppDatabase.activeUserId.toString() == owner &&
      AuthService.canAccessCompany(widget.company.id);

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() {
    location.dispose(); responsible.dispose(); duration.dispose(); participants.dispose();
    super.dispose();
  }
  void notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
  void requireScope() {
    if (!allowed) throw StateError('Acesso à empresa não disponível nesta conta.');
  }
  Future<void> _load() async {
    try {
      if (kIsWeb) throw StateError('Prévia disponível no aplicativo nativo.');
      requireScope();
      final root = await getApplicationSupportDirectory();
      requireScope();
      final key = base64Url.encode(utf8.encode(jsonEncode([owner, widget.company.id])));
      final dir = Directory(root.path + '/sst_activity_photo_v1/' + key);
      await dir.create(recursive: true);
      requireScope();
      directory = dir;
      final draft = File(dir.path + '/draft.json');
      if (await draft.exists()) {
        final raw = jsonDecode(await draft.readAsString()) as Map;
        requireScope();
        if (!mounted) return;
        if (raw['version'] != 1 || raw['company'] != widget.company.id || raw['owner'] != owner) {
          throw const FormatException('Rascunho de outro acesso ou inválido.');
        }
        final type = raw['activity'] as String;
        if (!SstActivityPhotoPdf.categories.contains(type)) throw const FormatException('Atividade inválida.');
        final items = (raw['photos'] as List).map((p) {
          final row = p as Map;
          return SstActivityPhoto(base64Decode(row['bytes'] as String), row['caption'] as String);
        }).toList();
        if (items.length > 20 || items.fold<int>(0, (n,p) => n+p.bytes.length) > 30*1024*1024) {
          throw const FormatException('Rascunho excede o limite de fotos.');
        }
        activity = type;
        date = DateTime.parse(raw['date'] as String);
        location.text = raw['location'] as String;
        responsible.text = raw['responsible'] as String;
        duration.text = raw['duration'] as String;
        participants.text = raw['participants'] as String;
        photos.addAll(items);
        final mark = raw['signature'];
        if (mark is String && mark.isNotEmpty) {
          final bytes = base64Decode(mark);
          if (bytes.length > 1024*1024) throw const FormatException('Assinatura excede o limite.');
          signature = bytes;
        }
      }
      await refreshArchive();
    } catch (e) {
      failure = 'Não foi possível abrir os registros locais: ' + e.toString();
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> refreshArchive() async {
    requireScope();
    final files = await directory!.list().where((f) => f is File && f.path.endsWith('.pdf')).cast<File>().toList();
    requireScope();
    files.sort((a,b) => b.path.compareTo(a.path));
    if (mounted) setState(() => archive = files);
  }
  Map<String,dynamic> snapshot() => {
    'version': 1, 'owner': owner, 'company': widget.company.id,
    'activity': activity, 'date': date.toIso8601String(),
    'location': location.text, 'responsible': responsible.text,
    'duration': duration.text, 'participants': participants.text,
    'photos': photos.map((p) => {'bytes': base64Encode(p.bytes), 'caption': p.caption}).toList(),
    'signature': signature == null ? null : base64Encode(signature!),
  };
  Future<void> atomicWrite(String name, List<int> bytes) async {
    requireScope();
    final target = File(directory!.path + '/' + name);
    final tmp = File(target.path + '.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    requireScope();
    await tmp.rename(target.path);
  }
  Future<void> perform(Future<void> Function() action) async {
    if (busy || failure != null || !allowed) return;
    setState(() => busy = true);
    try { await action(); }
    catch (e) { notice(e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> pick(ImageSource source) => perform(() async {
    if (photos.length >= 20) throw StateError('Limite de 20 fotos.');
    final image = await picker.pickImage(source: source);
    if (image == null || !mounted) return;
    requireScope();
    final length = await image.length();
    if (length > 10*1024*1024 || photos.fold<int>(length,(n,p)=>n+p.bytes.length)>30*1024*1024) {
      throw StateError('Foto acima do limite de 10 MB ou total de 30 MB.');
    }
    final bytes = await image.readAsBytes();
    requireScope();
    if (!mounted) return;
    final caption = await askCaption('Fotografia ' + (photos.length+1).toString());
    if (caption == null || !mounted) return;
    requireScope();
    setState(() { photos.add(SstActivityPhoto(bytes,caption)); signature=null; });
    await saveDraft();
  });
  Future<String?> askCaption(String initial) async {
    final ctrl = TextEditingController(text: initial);
    try {
      return await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Legenda da fotografia'),
        content: TextField(controller: ctrl, maxLength: 180, maxLines: 2),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () { if (ctrl.text.trim().isNotEmpty) Navigator.pop(ctx,ctrl.text.trim()); },
            child: const Text('Confirmar')),
        ],
      ));
    } finally { ctrl.dispose(); }
  }
  Future<void> saveDraft() async {
    await atomicWrite('draft.json', utf8.encode(jsonEncode(snapshot())));
  }
  Future<Uint8List> pdf() {
    requireScope();
    final raw = participants.text.trim();
    final count = raw.isEmpty ? null : int.tryParse(raw);
    if (raw.isNotEmpty && count == null) throw StateError('Informe um número válido de participantes.');
    return SstActivityPhotoPdf.generate(company: widget.company.name, activity: activity,
      date: date, location: location.text, responsible: responsible.text,
      duration: duration.text, participants: count, photos: photos, signature: signature);
  }
  Future<void> sign() => perform(() async {
    // Require complete metadata and renderable evidence before taking the signature.
    await pdf();
    requireScope();
    if (!mounted) return;
    final controller = SignatureController(penStrokeWidth: 3,
      penColor: Colors.black, exportBackgroundColor: Colors.white);
    try {
      final result = await showDialog<bool>(context: context,
        barrierDismissible: false, builder: (ctx) => AlertDialog(
          title: const Text('Assinatura manuscrita'),
          content: SizedBox(width: 360, child: Column(mainAxisSize: MainAxisSize.min,children:[
            Text('Responsável declarado: '+responsible.text),
            const Text('O traço registra a assinatura manuscrita informada. Não comprova identidade nem é assinatura digital certificada.'),
            const SizedBox(height: 8),
            SizedBox(height: 160,child:Signature(controller:controller,backgroundColor:Colors.white)),
            TextButton(onPressed:controller.clear,child:const Text('Limpar')),
          ])),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmar')),
          ],
        ));
      if(result!=true||!mounted)return;
      requireScope();
      if(controller.isEmpty)throw StateError('Desenhe a assinatura.');
      final bytes=await controller.toPngBytes();
      requireScope();
      if(bytes==null||bytes.isEmpty||bytes.length>1024*1024)throw StateError('Assinatura inválida.');
      if(!mounted)return;
      setState(()=>signature=bytes);
      await saveDraft();
    } finally {controller.dispose();}
  });
  Future<void> preview() => perform(() async {
    final data = await pdf();
    requireScope();
    await Printing.layoutPdf(onLayout: (_) async => data, name: 'Registro_Fotografico.pdf');
  });
  Future<void> finish() => perform(() async {
    final data = await pdf();
    requireScope();
    final id = DateTime.now().microsecondsSinceEpoch.toString()+'-'+Random.secure().nextInt(0x7fffffff).toString();
    // Save the original photo bytes and metadata before publishing the PDF in history.
    await atomicWrite(id+'.json',utf8.encode(jsonEncode(snapshot())));
    await atomicWrite(id+'.pdf',data);
    await refreshArchive();
    notice('Registro arquivado neste aparelho. O rascunho continua disponível.');
  });
  Future<void> openArchive(File file) => perform(() async {
    requireScope();
    final data = await file.readAsBytes();
    requireScope();
    await Printing.layoutPdf(onLayout: (_) async => data, name: 'Registro_Fotografico.pdf');
  });
  Future<void> newDraft() => perform(() async {
    final yes = await showDialog<bool>(context: context,builder: (ctx) => AlertDialog(
      title: const Text('Iniciar novo registro?'),
      content: const Text('O rascunho atual será limpo. Documentos arquivados serão mantidos.'),
      actions: [
        TextButton(onPressed: ()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),
        FilledButton(onPressed: ()=>Navigator.pop(ctx,true),child:const Text('Novo registro')),
      ],
    ));
    if (yes != true || !mounted) return;
    requireScope();
    setState(() {
      activity=SstActivityPhotoPdf.categories.first;date=DateTime.now();
      location.clear();responsible.clear();duration.clear();participants.clear();photos.clear();signature=null;
    });
    await saveDraft();
  });
  Widget field(TextEditingController ctrl,String label,{int max=120,bool numeric=false}) =>
    TextField(controller:ctrl,enabled:!busy,maxLength:max,
      keyboardType:numeric?TextInputType.number:TextInputType.text,
      onChanged: (_) { if(signature!=null)setState(()=>signature=null); },
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()));
  @override
  Widget build(BuildContext context) {
    if (!allowed || failure != null || (busy && directory == null)) {
      return Scaffold(appBar:AppBar(title:const Text('Registro fotográfico')),
        body:Center(child:busy&&failure==null&&allowed?const CircularProgressIndicator():
          Padding(padding:const EdgeInsets.all(20),child:Text(failure??'Acesso não disponível.'))));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Registro fotográfico')),
      body: ListView(padding:const EdgeInsets.all(16), children:[
        Text(widget.company.name,style:Theme.of(context).textTheme.titleLarge),
        const Text('Prévia local: fotos e documentos permanecem neste aparelho.'),
        const SizedBox(height:12),
        if (busy) const LinearProgressIndicator(),
        DropdownButtonFormField<String>(value:activity,isExpanded:true,
          decoration:const InputDecoration(labelText:'Atividade',border:OutlineInputBorder()),
          items:SstActivityPhotoPdf.categories.map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),
          onChanged:busy?null:(v)=>setState((){activity=v!;signature=null;})),
        ListTile(contentPadding:EdgeInsets.zero,title:const Text('Data da atividade'),
          subtitle:Text(date.toLocal().toString().split(' ').first),
          trailing:const Icon(Icons.calendar_month),
          onTap:busy?null:() async {
            final d=await showDatePicker(context:context,initialDate:date,firstDate:DateTime(2000),lastDate:DateTime(2100));
            if(d!=null&&mounted&&allowed)setState((){date=d;signature=null;});
          }),
        field(location,'Local'),field(responsible,'Responsável / instrutor'),
        field(duration,'Carga horária (opcional)',max:60),
        field(participants,'Participantes (opcional)',max:6,numeric:true),
        Wrap(spacing:8,runSpacing:8,children:[
          OutlinedButton.icon(onPressed:busy?null:()=>pick(ImageSource.camera),
            icon:const Icon(Icons.camera_alt),label:const Text('Câmera')),
          OutlinedButton.icon(onPressed:busy?null:()=>pick(ImageSource.gallery),
            icon:const Icon(Icons.photo_library),label:const Text('Galeria')),
        ]),
        for(var i=0;i<photos.length;i++) Card(child:Column(children:[
          Image.memory(photos[i].bytes,height:160,width:double.infinity,fit:BoxFit.contain,
            errorBuilder:(_,__,___)=>const Text('Formato não visualizável. Substitua a fotografia.')),
          ListTile(title:Text(photos[i].caption),subtitle:Text('Foto '+(i+1).toString()),
            onTap:busy?null:()=>perform(() async {
              final caption=await askCaption(photos[i].caption);
              if(caption!=null&&mounted&&allowed){setState((){photos[i]=SstActivityPhoto(photos[i].bytes,caption);signature=null;});await saveDraft();}
            }),
            trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:busy?null:()=>perform(() async {
              setState((){photos.removeAt(i);signature=null;});await saveDraft();
            }))),
        ])),
        const SizedBox(height:12),
        OutlinedButton(onPressed:busy?null:()=>perform(() async {await saveDraft();notice('Rascunho salvo.');}),child:const Text('Salvar rascunho')),
        if(signature!=null) ...[
          const Text('Assinatura registrada para este conteúdo'),
          Image.memory(signature!,height:70),
        ],
        OutlinedButton.icon(onPressed:busy?null:sign,
          icon:const Icon(Icons.draw),label:Text(signature==null?'Assinar na tela':'Refazer assinatura')),
        OutlinedButton(onPressed:busy?null:preview,child:const Text('Visualizar PDF')),
        FilledButton(onPressed:busy?null:finish,child:const Text('Arquivar PDF')),
        TextButton(onPressed:busy?null:newDraft,child:const Text('Novo registro')),
        const Divider(),
        Text('Histórico local',style:Theme.of(context).textTheme.titleMedium),
        if(archive.isEmpty)const Text('Nenhum registro arquivado.'),
        for(final file in archive) ListTile(
          leading:const Icon(Icons.picture_as_pdf),
          title:const Text('Registro fotográfico'),
          subtitle:Text(file.path.split(Platform.pathSeparator).last),
          onTap:busy?null:()=>openArchive(file)),
      ]),
    );
  }
}
