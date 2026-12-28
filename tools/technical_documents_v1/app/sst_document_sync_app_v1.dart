// Liga a sincronização dos documentos técnicos ao app original (Web, Android
// e Windows). Só funciona com a sessão da Central e o interruptor de
// compilação SST_TECH_DOCUMENTS_SYNC; sem eles, nada muda no aparelho.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common/sqlite_api.dart';
import '../database.dart';
import '../neon_pilot/neon_device_auth_v1.dart';
import '../neon_pilot/neon_external_photo_prepare_v1.dart';
import '../neon_pilot/neon_original_session_v1.dart';
import '../neon_pilot/neon_sync_transport_v1.dart';
import 'sst_document_sync_v1.dart';
import 'sst_document_sync_web_media_v1.dart';

const sstTechnicalDocumentsSync=bool.fromEnvironment('SST_TECH_DOCUMENTS_SYNC',defaultValue:false);

class SstDocumentSyncApp {
  SstDocumentSyncApp._();
  static final Map<String,Future<void>> _chains={};
  static final Map<String,Timer> _timers={};

  static String _safe(String v){
    final c=v.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'),'_');
    return c.length<=80?c:c.substring(0,80);
  }
  static SstDocScope? _scope(String company){
    if(!sstTechnicalDocumentsSync||!neonOriginalQa)return null;
    final p=NeonOriginalSession.auth?.profile,user=AppDatabase.activeUserId;
    if(p==null||user.isEmpty||p.legacyUserId==null||_safe(p.legacyUserId!)!=user||
       !const ['admin','tecnico'].contains(p.role))return null;
    final matches=p.companies.where((c)=>c.legacyId==company&&
      const ['technician','auditar_admin'].contains(c.role)).toList();
    return matches.length==1?SstDocScope(user,company,matches.single.id):null;
  }
  static SstDocumentSyncEngine _engine(NeonDeviceAuth auth)=>SstDocumentSyncEngine(
    remote:_NeonDocRemote(auth),media:const _AppDocMedia(),
    reencode:(bytes)async{
      try{return await compute(prepareExternalPhoto,bytes);}catch(_){return null;}
    });
  static bool _maybeSynced(String key)=>key.startsWith('risk_doc_v2|')||
    key.startsWith('pet_nr33_draft_v2|')||key.startsWith('field_report_v1_')||
    key.startsWith('field_report_history_v1_')||key.startsWith('sst_hand_sign_v2|')||
    key.startsWith('sst_activity_plan_v2|');

  static Future<void> _serialize(String key,Future<void> Function() run){
    final previous=_chains[key]??Future<void>.value();
    final next=previous.catchError((_){}).then((_)=>run()).catchError((_){});
    _chains[key]=next;
    return next;
  }

  /// Chamado por AppDatabase.setSetting depois da gravação local.
  /// Nunca falha nem atrasa a gravação original.
  static Future<void> afterLocalWrite(Database db,String key)async{
    try{
      if(!sstTechnicalDocumentsSync||!neonOriginalQa||!_maybeSynced(key))return;
      final auth=NeonOriginalSession.auth,p=auth?.profile;
      if(auth==null||p==null)return;
      for(final c in p.companies){
        final id=c.legacyId;
        if(id==null||id.isEmpty)continue;
        final s=_scope(id);
        if(s==null||s.keys.entry(key)==null)continue;
        if(await _engine(auth).noteLocalWrite(db,s,key))_schedule(id);
        return;
      }
    }catch(_){}
  }

  // Envia alguns segundos depois da última edição e traz o que chegou.
  // Não grava nada nas telas: só a abertura aplica o que foi recebido.
  static void _schedule(String company){
    _timers.remove(company)?.cancel();
    _timers[company]=Timer(const Duration(seconds:3),(){
      _timers.remove(company);
      final s=_scope(company),auth=NeonOriginalSession.auth;
      if(s==null||auth==null)return;
      unawaited(_serialize(s.central,()async{
        if(_scope(company)==null)return;
        final db=await AppDatabase.instance.database;
        await _engine(auth).sync(db,s,reconcile:false);
      }));
    });
  }

  /// Antes de abrir uma tela de documentos: envia, recebe e aplica os
  /// documentos daquela tela. Sem rede, abre com o que já está no aparelho.
  static Future<void> beforeOpen(String company,List<String> prefixes)async{
    try{
      final s=_scope(company),auth=NeonOriginalSession.auth;
      if(s==null||auth==null)return;
      final deadline=DateTime.now().add(const Duration(seconds:20));
      await _serialize(s.central,()async{
        if(_scope(company)==null)return;
        final db=await AppDatabase.instance.database;
        await _engine(auth).sync(db,s,apply:prefixes,deadline:deadline);
      }).timeout(const Duration(seconds:22));
    }catch(_){}
  }
}

class _NeonDocRemote implements SstDocRemote {
  const _NeonDocRemote(this.auth);
  final NeonDeviceAuth auth;
  Future<Map<String,dynamic>> _call(String company,String mode,{int? since,Map<String,dynamic>? data,String? sha256})async{
    try{return await auth.technicalDocuments(company,mode,since:since,data:data,sha256:sha256);}
    on CentralSyncException catch(e){
      if(e.code=='invalid_request')throw const SstDocRejected();
      rethrow;
    }
  }
  @override
  Future<Map<String,dynamic>> pull(String company,int since)=>_call(company,'pull',since:since);
  @override
  Future<Map<String,dynamic>> push(String company,List<Map<String,dynamic>> entries)=>
    _call(company,'push',data:{'entries':entries});
  @override
  Future<void> upload(String company,String sha256,String mime,Uint8List bytes)async{
    final r=await _call(company,'upload',data:{'sha256':sha256,'mime':mime,'base64':base64Encode(bytes)});
    if(r['sha256']!=sha256)throw const CentralSyncException('invalid_response');
  }
  @override
  Future<Uint8List> download(String company,String sha256)async{
    final r=await _call(company,'download',sha256:sha256);
    final b64=r['base64'];
    if(r['sha256']!=sha256||b64 is! String||b64.length>1900000)throw const CentralSyncException('invalid_response');
    try{return base64Decode(b64);}catch(_){throw const CentralSyncException('invalid_response');}
  }
}

class _AppDocMedia implements SstDocMediaIo {
  const _AppDocMedia();
  // Mesma pasta privada usada pelos relatórios de campo originais.
  static Future<String> _root()async=>(await getApplicationDocumentsDirectory()).path+'/auditar_sst_field_reports';
  static String _seg(String s)=>s.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'),'_');
  @override
  Future<Uint8List?> read(String user,String company,String kind,String ref)async{
    if(kIsWeb)return sstDocWebMediaRead(user,company,kind,ref);
    try{
      final root=await _root();
      if(!ref.startsWith(root)||ref.contains('..'))return null;
      final file=File(ref);
      if(!await file.exists())return null;
      return await file.readAsBytes();
    }catch(_){return null;}
  }
  @override
  Future<String?> store(String user,String company,String kind,String sha256,String mime,Uint8List bytes)async{
    if(kIsWeb)return sstDocWebMediaStore(user,company,kind,bytes);
    final folder=Directory((await _root())+'/'+[user,company,kind].map(_seg).join('_'));
    if(!await folder.exists())await folder.create(recursive:true);
    final file=File(folder.path+'/sync_'+sha256+(mime=='image/png'?'.png':'.jpg'));
    if(!await file.exists()||await file.length()!=bytes.length)await file.writeAsBytes(bytes,flush:true);
    return file.path;
  }
  @override
  Future<bool> exists(String user,String company,String kind,String ref)async{
    if(kIsWeb)return sstDocWebMediaExists(user,company,kind,ref);
    try{return await File(ref).exists();}catch(_){return false;}
  }
}
