// Auditar SST — documentos técnicos do técnico entre os aparelhos da conta:
// APR, PT, AR, PET NR-33, relatórios de campo (NR-10/12/18/35 e investigação),
// assinaturas desenhadas e plano de atividade. As cópias locais continuam a ser
// a fonte das telas: este motor envia o que mudou, recebe numa caixa de entrada
// e só aplica nas chaves locais quando a tela correspondente vai abrir.
// Nunca publica para o cliente e nunca apaga um documento local.
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'sst_scope_key.dart';

const sstDocMediaPrefix='sstdoc-media:v1:';
final _mediaRef=RegExp(r'^sstdoc-media:v1:([0-9a-f]{64})$');
final _entryPattern=RegExp(r'^(risk/(apr|pt|ar)/(draft|item/[A-Za-z0-9_-]{5,80})|pet/(draft|item/[A-Za-z0-9_-]{5,80})|field/(nr12|nr18|nr10|nr35|incident)/(draft|item/[a-z0-9-]{8,80})|sign/(risk_apr|risk_pt|risk_ar|pet_nr33)/[A-Za-z0-9_-]{5,80}|plan/current)$');
const _maxValue=400000;
const _maxBatchBytes=900000;
const _maxBatch=20;
const sstDocMaxMediaBytes=1400000;
const _state='sst_doc_sync_state_v1';
const _cursorTable='sst_doc_sync_cursor_v1';
const _inbox='sst_doc_sync_inbox_v1';
const _media='sst_doc_sync_media_v1';
const _backup='sst_doc_sync_backup_v1';
// dirty: 0 sincronizado, 1 alterado neste aparelho, 3 recusado pela Central
// (só volta a ser enviado depois de uma nova edição).
const _rejected=3;

bool sstDocEntryValid(String entry)=>_entryPattern.hasMatch(entry);
bool sstDocEntryIsItem(String entry)=>entry.contains('/item/');
String _sha(List<int> bytes)=>sha256.convert(bytes).toString();
String _likeEscape(String s)=>s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
String? sstDocMime(Uint8List b){
  if(b.length>=8&&b[0]==137&&b[1]==80&&b[2]==78&&b[3]==71&&b[4]==13&&b[5]==10&&b[6]==26&&b[7]==10)return 'image/png';
  if(b.length>=4&&b[0]==255&&b[1]==216&&b[2]==255)return 'image/jpeg';
  return null;
}

/// A recusa da Central para um documento (formato, escopo ou mídia).
class SstDocRejected implements Exception {
  const SstDocRejected();
}

/// Chaves locais (as mesmas das telas originais) de um usuário e empresa.
class SstDocKeys {
  SstDocKeys(this.user,this.company);
  final String user,company;
  static const riskKinds=<String>['apr','pt','ar'];
  static const fieldKinds=<String>['nr12','nr18','nr10','nr35','incident'];
  static const signKinds=<String>['risk_apr','risk_pt','risk_ar','pet_nr33'];
  static final _docId=RegExp(r'^[A-Za-z0-9_-]{5,80}$');
  static final _visitId=RegExp(r'^[a-z0-9-]{8,80}$');
  String risk(String kind)=>sstScopedKey('risk_doc_v2',[user,company,kind]);
  String get pet=>sstScopedKey('pet_nr33_draft_v2',[user,company]);
  String fieldDraft(String kind)=>'field_report_v1_'+Uri.encodeComponent(user)+'_'+Uri.encodeComponent(company)+'_'+kind;
  String fieldHistory(String kind)=>'field_report_history_v1_'+Uri.encodeComponent(user)+'_'+Uri.encodeComponent(company)+'_'+kind;
  String sign(String kind,String id)=>sstScopedKey('sst_hand_sign_v2',[user,company,kind,id]);
  String _signPrefix(String kind)=>sstScopedKey('sst_hand_sign_v2',[user,company,kind])+'|';
  String get plan=>sstScopedKey('sst_activity_plan_v2',[user,company]);

  /// Chave local de um documento da Central, ou null.
  String? local(String entry){
    if(!sstDocEntryValid(entry))return null;
    final p=entry.split('/');
    switch(p[0]){
      case 'risk':return p[2]=='draft'?risk(p[1])+'_draft':risk(p[1])+'_archive_'+p[3];
      case 'pet':return p[1]=='draft'?pet+'_active':pet+'_item_'+p[2];
      case 'field':return p[2]=='draft'?fieldDraft(p[1]):fieldHistory(p[1])+'_item_'+p[3];
      case 'sign':return sign(p[1],p[2]);
      case 'plan':return plan;
    }
    return null;
  }

  /// Documento da Central de uma chave local deste escopo, ou null
  /// (índices, configurações e chaves de outro usuário ou empresa).
  String? entry(String key){
    for(final k in riskKinds){
      final p=risk(k);
      if(key==p+'_draft')return 'risk/'+k+'/draft';
      if(key.startsWith(p+'_archive_')){
        final id=key.substring(p.length+9);
        return _docId.hasMatch(id)?'risk/'+k+'/item/'+id:null;
      }
    }
    if(key==pet+'_active')return 'pet/draft';
    if(key.startsWith(pet+'_item_')){
      final id=key.substring(pet.length+6);
      return _docId.hasMatch(id)?'pet/item/'+id:null;
    }
    for(final k in fieldKinds){
      if(key==fieldDraft(k))return 'field/'+k+'/draft';
      final h=fieldHistory(k)+'_item_';
      if(key.startsWith(h)){
        final id=key.substring(h.length);
        return _visitId.hasMatch(id)?'field/'+k+'/item/'+id:null;
      }
    }
    for(final k in signKinds){
      final prefix=_signPrefix(k);
      if(!key.startsWith(prefix))continue;
      final rest=key.substring(prefix.length),colon=rest.indexOf(':');
      if(colon<1)return null;
      String id;
      try{id=Uri.decodeComponent(rest.substring(colon+1));}catch(_){return null;}
      return _docId.hasMatch(id)&&sign(k,id)==key?'sign/'+k+'/'+id:null;
    }
    if(key==plan)return 'plan/current';
    return null;
  }

  /// Padrões LIKE (com escape '\') que cobrem todas as chaves sincronizadas.
  List<String> get likePatterns=>[
    for(final k in riskKinds)_likeEscape(risk(k)+'_')+'%',
    _likeEscape(pet+'_')+'%',
    for(final k in fieldKinds)_likeEscape(fieldDraft(k)),
    for(final k in fieldKinds)_likeEscape(fieldHistory(k)+'_item_')+'%',
    for(final k in signKinds)_likeEscape(_signPrefix(k))+'%',
    _likeEscape(plan),
  ];
}

/// Conta, empresa local (id legado usado nas chaves) e empresa na Central.
class SstDocScope {
  SstDocScope(this.user,this.company,this.central):keys=SstDocKeys(user,company);
  final String user,company,central;
  final SstDocKeys keys;
  String get id=>jsonEncode([user,company]);
}

abstract class SstDocRemote {
  Future<Map<String,dynamic>> pull(String company,int since);
  Future<Map<String,dynamic>> push(String company,List<Map<String,dynamic>> entries);
  Future<void> upload(String company,String sha256,String mime,Uint8List bytes);
  Future<Uint8List> download(String company,String sha256);
}

/// Fotos e assinaturas dos relatórios de campo: caminhos de arquivo no
/// Android/Windows e referências do navegador na Web.
abstract class SstDocMediaIo {
  Future<Uint8List?> read(String user,String company,String kind,String ref);
  Future<String?> store(String user,String company,String kind,String sha256,String mime,Uint8List bytes);
  Future<bool> exists(String user,String company,String kind,String ref);
}

class SstDocSyncResult {
  int pushed=0,received=0,applied=0,conflicts=0,failed=0;
}

class _Pending {
  _Pending(this.entry,this.base,this.changes,this.editedAt,this.value,this.hash);
  final String entry,value,hash;
  final int base,changes,editedAt;
  Map<String,dynamic> get json=>{'key':entry,'baseRevision':base,'editedAt':editedAt,'value':value};
}

class SstDocumentSyncEngine {
  SstDocumentSyncEngine({required this.remote,required this.media,DateTime Function()? clock,
    Future<Uint8List?> Function(Uint8List bytes)? reencode})
    :_clock=clock??DateTime.now,_reencode=reencode;
  final SstDocRemote remote;
  final SstDocMediaIo media;
  final DateTime Function() _clock;
  final Future<Uint8List?> Function(Uint8List bytes)? _reencode;
  int get _now{
    final n=_clock().millisecondsSinceEpoch;
    // A Central recusa datas anteriores a 2020; um relógio atrasado não bloqueia o envio.
    return n<1577836800001?1577836800001:n;
  }

  static Future<void> ensureSchema(DatabaseExecutor db)async{
    await db.execute('CREATE TABLE IF NOT EXISTS $_state(scope TEXT NOT NULL, entry TEXT NOT NULL, base INTEGER NOT NULL DEFAULT 0, synced_hash TEXT, dirty INTEGER NOT NULL DEFAULT 0, changes INTEGER NOT NULL DEFAULT 0, edited_at INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(scope,entry))');
    await db.execute('CREATE TABLE IF NOT EXISTS $_cursorTable(scope TEXT PRIMARY KEY, cursor INTEGER NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS $_inbox(scope TEXT NOT NULL, entry TEXT NOT NULL, revision INTEGER NOT NULL, value TEXT NOT NULL, edited_at INTEGER NOT NULL, force INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(scope,entry))');
    await db.execute('CREATE TABLE IF NOT EXISTS $_media(scope TEXT NOT NULL, ref TEXT NOT NULL, kind TEXT NOT NULL, sha256 TEXT NOT NULL, mime TEXT NOT NULL, uploaded INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(scope,ref))');
    await db.execute('CREATE TABLE IF NOT EXISTS $_backup(scope TEXT NOT NULL, entry TEXT NOT NULL, value TEXT NOT NULL, saved_at INTEGER NOT NULL)');
  }

  /// Marca um documento alterado neste aparelho. Chamado depois de cada
  /// gravação local; devolve false para chaves que não são sincronizadas.
  Future<bool> noteLocalWrite(Database db,SstDocScope s,String key)async{
    final entry=s.keys.entry(key);
    if(entry==null)return false;
    await ensureSchema(db);
    final now=_now;
    await db.transaction((tx)async{
      await tx.insert(_state,{'scope':s.id,'entry':entry,'base':0,'dirty':0,'changes':0,'edited_at':0},conflictAlgorithm:ConflictAlgorithm.ignore);
      await tx.rawUpdate('UPDATE $_state SET dirty=1,changes=changes+1,edited_at=? WHERE scope=? AND entry=?',[now,s.id,entry]);
      // A edição mais recente substitui uma versão da Central ainda não aplicada.
      await tx.delete(_inbox,where:'scope=? AND entry=? AND force=1',whereArgs:[s.id,entry]);
    });
    return true;
  }

  /// Envia o que mudou e recebe o que chegou de outros aparelhos. Com
  /// [apply], grava localmente os documentos cujas chaves começam por um dos
  /// prefixos, até [deadline]. Erros de rede deixam tudo para a próxima vez.
  Future<SstDocSyncResult> sync(Database db,SstDocScope s,{List<String> apply=const [],DateTime? deadline,bool reconcile=true})async{
    final r=SstDocSyncResult();
    await ensureSchema(db);
    if(reconcile)await _reconcile(db,s);
    try{await _push(db,s,r);}catch(_){r.failed++;}
    try{await _pull(db,s,r);}catch(_){r.failed++;}
    if(apply.isNotEmpty)await _apply(db,s,apply,r,deadline);
    return r;
  }

  Future<String> _read(DatabaseExecutor db,String key)async{
    final rows=await db.query('app_settings',columns:['value'],where:'key = ?',whereArgs:[key],limit:1);
    return rows.isEmpty?'':(rows.single['value'] as String?)??'';
  }
  Future<Map<String,Object?>?> _stateOf(DatabaseExecutor db,SstDocScope s,String entry)async{
    final rows=await db.query(_state,where:'scope=? AND entry=?',whereArgs:[s.id,entry],limit:1);
    return rows.isEmpty?null:rows.single;
  }
  Future<void> _setDirty(DatabaseExecutor db,SstDocScope s,String entry,int dirty)=>
    db.rawUpdate('UPDATE $_state SET dirty=? WHERE scope=? AND entry=?',[dirty,s.id,entry]);

  // Documentos já existentes no aparelho (inclusive de antes desta versão) e
  // gravações que não passaram pelo aviso local entram na fila de envio.
  Future<void> _reconcile(Database db,SstDocScope s)async{
    final patterns=s.keys.likePatterns;
    final rows=await db.rawQuery('SELECT key FROM app_settings WHERE '+List.filled(patterns.length,"key LIKE ? ESCAPE '\\'").join(' OR '),patterns);
    final states={for(final r in await db.query(_state,where:'scope=?',whereArgs:[s.id]))r['entry'] as String:r};
    for(final row in rows){
      final key=row['key'] as String,entry=s.keys.entry(key);
      if(entry==null)continue;
      final st=states[entry];
      if(st!=null&&(sstDocEntryIsItem(entry)||(st['dirty'] as int)!=0))continue;
      final value=await _read(db,key);
      if(value.isEmpty)continue;
      if(st==null){
        await db.insert(_state,{'scope':s.id,'entry':entry,'base':0,'dirty':1,'changes':1,'edited_at':_now},conflictAlgorithm:ConflictAlgorithm.ignore);
      }else if(_sha(utf8.encode(value))!=st['synced_hash']){
        await db.rawUpdate('UPDATE $_state SET dirty=1,changes=changes+1,edited_at=? WHERE scope=? AND entry=?',[_now,s.id,entry]);
      }
    }
  }

  Future<void> _push(Database db,SstDocScope s,SstDocSyncResult r)async{
    for(var round=0;round<3;round++){
      final rows=await db.rawQuery('SELECT entry,base,changes,edited_at FROM $_state t WHERE t.scope=? AND t.dirty=1 '
        'AND NOT EXISTS(SELECT 1 FROM $_inbox i WHERE i.scope=t.scope AND i.entry=t.entry AND i.force=1) ORDER BY t.edited_at LIMIT 200',[s.id]);
      if(rows.isEmpty)return;
      var retry=false,bytes=0;
      final batch=<_Pending>[];
      for(final row in rows){
        final entry=row['entry'] as String,key=s.keys.local(entry);
        if(key==null){await _setDirty(db,s,entry,_rejected);continue;}
        final value=await _read(db,key);
        if(value.isEmpty){await _setDirty(db,s,entry,0);continue;}
        String portable;
        try{portable=await _toPortable(db,s,entry,value);}
        on FormatException{await _setDirty(db,s,entry,_rejected);r.failed++;continue;}
        final size=utf8.encode(portable).length;
        if(size>_maxValue){await _setDirty(db,s,entry,_rejected);r.failed++;continue;}
        if(batch.isNotEmpty&&(batch.length>=_maxBatch||bytes+size>_maxBatchBytes)){
          retry=await _send(db,s,List.of(batch),r)||retry;
          batch.clear();bytes=0;
        }
        batch.add(_Pending(entry,row['base'] as int,row['changes'] as int,row['edited_at'] as int,portable,_sha(utf8.encode(value))));
        bytes+=size;
      }
      if(batch.isNotEmpty)retry=await _send(db,s,batch,r)||retry;
      if(!retry)return;
    }
  }

  Future<bool> _send(Database db,SstDocScope s,List<_Pending> batch,SstDocSyncResult r)async{
    Map<String,dynamic> res;
    try{res=await remote.push(s.central,[for(final p in batch)p.json]);}
    on SstDocRejected{
      // Um documento recusado não pode travar os outros: reenvia um a um.
      if(batch.length==1){await _setDirty(db,s,batch.single.entry,_rejected);r.failed++;return false;}
      var retry=false;
      for(final p in batch){retry=await _send(db,s,[p],r)||retry;}
      return retry;
    }
    final accepted=res['accepted'],conflicts=res['conflicts'];
    if(accepted is! List||conflicts is! List)throw const FormatException('Resposta inválida da Central.');
    final byEntry={for(final p in batch)p.entry:p};
    var retry=false;
    for(final a in accepted){
      if(a is! Map)continue;
      final p=byEntry[a['key']],rev=a['revision'];
      if(p==null||rev is! int)continue;
      await db.rawUpdate('UPDATE $_state SET base=?,synced_hash=?,dirty=CASE WHEN changes=? THEN 0 ELSE dirty END WHERE scope=? AND entry=?',
        [rev,p.hash,p.changes,s.id,p.entry]);
      await db.delete(_inbox,where:'scope=? AND entry=? AND revision<=?',whereArgs:[s.id,p.entry,rev]);
      r.pushed++;
    }
    for(final c in conflicts){
      if(c is! Map)continue;
      final p=byEntry[c['key']],rev=c['revision'];
      if(p==null||rev is! int)continue;
      r.conflicts++;
      if(rev==0){
        // A Central não tem esse documento: envia de novo como novo.
        await db.rawUpdate('UPDATE $_state SET base=0 WHERE scope=? AND entry=?',[s.id,p.entry]);
        retry=true;continue;
      }
      if(sstDocEntryIsItem(p.entry)){await _setDirty(db,s,p.entry,_rejected);continue;}
      final edited=c['editedAt'],value=c['value'];
      if(edited is! int||value is! String)continue;
      if(p.editedAt>edited){
        // A edição deste aparelho é a mais recente; a Central guarda a anterior.
        await db.rawUpdate('UPDATE $_state SET base=? WHERE scope=? AND entry=?',[rev,s.id,p.entry]);
        retry=true;
      }else{
        // A versão de outro aparelho é a mais recente: será aplicada na abertura,
        // com cópia de segurança da versão deste aparelho.
        await _inboxPut(db,s,p.entry,rev,value,edited,force:true);
      }
    }
    return retry;
  }

  Future<void> _inboxPut(DatabaseExecutor db,SstDocScope s,String entry,int rev,String value,int edited,{required bool force})async{
    final old=await db.query(_inbox,columns:['revision','force'],where:'scope=? AND entry=?',whereArgs:[s.id,entry],limit:1);
    var keepForce=force;
    if(old.isNotEmpty){
      final oldRev=old.single['revision'] as int,oldForce=old.single['force']==1;
      if(oldRev>rev||(oldRev==rev&&(!force||oldForce)))return;
      keepForce=force||oldForce;
    }
    await db.insert(_inbox,{'scope':s.id,'entry':entry,'revision':rev,'value':value,'edited_at':edited,'force':keepForce?1:0},
      conflictAlgorithm:ConflictAlgorithm.replace);
  }

  Future<void> _pull(Database db,SstDocScope s,SstDocSyncResult r)async{
    final saved=await db.query(_cursorTable,where:'scope=?',whereArgs:[s.id],limit:1);
    var cursor=saved.isEmpty?0:saved.single['cursor'] as int;
    for(var page=0;page<30;page++){
      final res=await remote.pull(s.central,cursor);
      final entries=res['entries'],next=res['cursor'],more=res['hasMore'];
      if(entries is! List||next is! int||more is! bool||res['reset'] is! bool)throw const FormatException('Resposta inválida da Central.');
      for(final e in entries){
        if(e is! Map)continue;
        final entry=e['key'],rev=e['revision'],value=e['value'],edited=e['editedAt'];
        if(entry is! String||!sstDocEntryValid(entry)||rev is! int||value is! String||edited is! int)continue;
        final st=await _stateOf(db,s,entry);
        if(st!=null&&rev<=(st['base'] as int))continue;
        await _inboxPut(db,s,entry,rev,value,edited,force:false);
        r.received++;
      }
      await db.insert(_cursorTable,{'scope':s.id,'cursor':next},conflictAlgorithm:ConflictAlgorithm.replace);
      cursor=next;
      if(!more)break;
    }
  }

  Future<void> _apply(Database db,SstDocScope s,List<String> prefixes,SstDocSyncResult r,DateTime? deadline)async{
    final rows=await db.query(_inbox,where:'scope=?',whereArgs:[s.id],orderBy:'edited_at ASC, revision ASC');
    for(final row in rows){
      if(deadline!=null&&_clock().isAfter(deadline))return;
      final entry=row['entry'] as String,rev=row['revision'] as int,force=row['force']==1;
      if(!prefixes.any(entry.startsWith))continue;
      final key=s.keys.local(entry);
      if(key==null){await db.delete(_inbox,where:'scope=? AND entry=?',whereArgs:[s.id,entry]);continue;}
      final before=await _stateOf(db,s,entry);
      if(before!=null&&(before['dirty'] as int)==1&&!force)continue;
      String local;
      try{local=await _toLocal(db,s,entry,row['value'] as String);}
      on FormatException{
        await db.delete(_inbox,where:'scope=? AND entry=? AND revision=?',whereArgs:[s.id,entry,rev]);
        r.failed++;continue;
      }catch(_){r.failed++;continue;} // mídia indisponível agora: tenta na próxima abertura
      if(deadline!=null&&_clock().isAfter(deadline))return;
      final applied=await db.transaction((tx)async{
        final st=await _stateOf(tx,s,entry);
        final dirty=st==null?0:st['dirty'] as int;
        // Uma gravação local feita durante o download vence a versão recebida.
        if(dirty==1&&(!force||(st!['changes'] as int)!=(before?['changes'] as int?)))return false;
        final current=await _read(tx,key);
        if(dirty!=0&&current.isNotEmpty){
          await tx.insert(_backup,{'scope':s.id,'entry':entry,'value':current,'saved_at':_now});
        }
        await tx.insert('app_settings',{'key':key,'value':local},conflictAlgorithm:ConflictAlgorithm.replace);
        if(sstDocEntryIsItem(entry))await _index(tx,s,entry,local);
        await tx.insert(_state,{'scope':s.id,'entry':entry,'base':0,'dirty':0,'changes':0,'edited_at':0},conflictAlgorithm:ConflictAlgorithm.ignore);
        await tx.rawUpdate('UPDATE $_state SET base=?,synced_hash=?,dirty=0,edited_at=? WHERE scope=? AND entry=?',
          [rev,_sha(utf8.encode(local)),row['edited_at'],s.id,entry]);
        await tx.delete(_inbox,where:'scope=? AND entry=? AND revision<=?',whereArgs:[s.id,entry,rev]);
        return true;
      });
      if(applied)r.applied++;
    }
  }

  Object? _decode(String raw){try{return jsonDecode(raw);}catch(_){return null;}}

  // Índices locais das telas: só acrescenta; nunca reescreve um índice ilegível.
  Future<void> _index(DatabaseExecutor tx,SstDocScope s,String entry,String value)async{
    final p=entry.split('/'),k=s.keys;
    if(p[0]=='risk'||p[0]=='pet'){
      final risk=p[0]=='risk',id=risk?p[3]:p[2];
      final key=(risk?k.risk(p[1]):k.pet)+'_index';
      final raw=await _read(tx,key);
      var ids=<String>[];
      if(raw.isNotEmpty){
        final j=_decode(raw);
        if(j is! Map||j['version']!=1||j['companyId']!=s.company||j['ids'] is! List)return;
        if(risk&&(j['user']!=s.user||j['kind']!=p[1]))return;
        if(!risk&&j['userId']!=s.user)return;
        ids=(j['ids'] as List).whereType<String>().toList();
      }
      if(ids.contains(id))return;
      ids=[id,...ids].take(risk?30:50).toList();
      await tx.insert('app_settings',{'key':key,'value':jsonEncode(risk
        ?{'version':1,'user':s.user,'companyId':s.company,'kind':p[1],'ids':ids}
        :{'version':1,'userId':s.user,'companyId':s.company,'ids':ids})},conflictAlgorithm:ConflictAlgorithm.replace);
      return;
    }
    if(p[0]!='field')return;
    final item=_decode(value);
    if(item is! Map||item['summary'] is! Map||(item['summary'] as Map)['id']!=p[3])return;
    final key=k.fieldHistory(p[1])+'_index';
    final raw=await _read(tx,key);
    var items=<Map>[];
    if(raw.isNotEmpty){
      final j=_decode(raw);
      if(j is! Map||j['version']!=1||j['companyId']!=s.company||j['userId']!=s.user||j['kind']!=p[1]||j['items'] is! List)return;
      items=(j['items'] as List).whereType<Map>().toList();
    }
    if(items.any((x)=>x['id']==p[3]))return;
    items=[item['summary'] as Map,...items];
    items.sort((a,b)=>(b['archivedAt']??'').toString().compareTo((a['archivedAt']??'').toString()));
    await tx.insert('app_settings',{'key':key,'value':jsonEncode({'version':1,'companyId':s.company,'userId':s.user,'kind':p[1],
      'items':items.take(500).toList()})},conflictAlgorithm:ConflictAlgorithm.replace);
  }

  // Local -> Central: fotos e assinaturas viram referências da mídia enviada.
  Future<String> _toPortable(Database db,SstDocScope s,String entry,String value)async{
    final family=entry.split('/').first;
    if(family!='field'&&family!='sign')return value;
    final j=_decode(value);
    if(j is! Map<String,dynamic>)throw const FormatException('Documento local inválido.');
    if(family=='sign'){
      final marks=j['marks'];
      if(marks is! List)throw const FormatException('Assinaturas inválidas.');
      for(final m in marks){
        if(m is! Map)throw const FormatException('Assinatura inválida.');
        final b64=m['pngBase64'];
        if(b64 is! String)throw const FormatException('Assinatura inválida.');
        if(_mediaRef.hasMatch(b64))continue;
        Uint8List bytes;
        try{bytes=base64Decode(b64);}catch(_){throw const FormatException('Assinatura inválida.');}
        if(sstDocMime(bytes)!='image/png'||bytes.length<100||bytes.length>sstDocMaxMediaBytes)throw const FormatException('Assinatura inválida.');
        final sha=_sha(bytes);
        final known=await db.query(_media,columns:['uploaded'],where:'scope=? AND ref=?',whereArgs:[s.id,'sign:'+sha],limit:1);
        if(known.isEmpty||known.single['uploaded']!=1){
          await remote.upload(s.central,sha,'image/png',bytes);
          await db.insert(_media,{'scope':s.id,'ref':'sign:'+sha,'kind':'sign','sha256':sha,'mime':'image/png','uploaded':1},conflictAlgorithm:ConflictAlgorithm.replace);
        }
        m['pngBase64']=sstDocMediaPrefix+sha;
      }
      return jsonEncode(j);
    }
    final p=entry.split('/'),kind=p[1];
    final d=p[2]=='item'?j['draft']:j;
    if(d is! Map)throw const FormatException('Relatório local inválido.');
    final sig=d['signaturePath'];
    if(sig is String&&sig.isNotEmpty&&!_mediaRef.hasMatch(sig)){
      final sha=await _localToSha(db,s,kind,sig);
      d['signaturePath']=sha==null?'':sstDocMediaPrefix+sha;
    }
    final answers=d['answers'];
    if(answers is Map){
      for(final a in answers.values){
        if(a is! Map||a['photoPaths'] is! List)continue;
        final next=<String>[];
        for(final ref in a['photoPaths'] as List){
          if(ref is! String||ref.isEmpty)continue;
          if(_mediaRef.hasMatch(ref)){next.add(ref);continue;}
          final sha=await _localToSha(db,s,kind,ref);
          if(sha!=null)next.add(sstDocMediaPrefix+sha);
        }
        a['photoPaths']=next;
      }
    }
    return jsonEncode(j);
  }

  // Uma foto ilegível ou recusada fica só neste aparelho; o documento segue.
  Future<String?> _localToSha(Database db,SstDocScope s,String kind,String ref)async{
    final known=await db.query(_media,columns:['sha256','uploaded'],where:'scope=? AND ref=?',whereArgs:[s.id,ref],limit:1);
    if(known.isNotEmpty&&known.single['uploaded']==1)return known.single['sha256'] as String;
    final raw=await media.read(s.user,s.company,kind,ref);
    if(raw==null||raw.length<100)return null;
    Uint8List bytes=raw;
    final detected=sstDocMime(raw);
    String type=detected??'image/jpeg';
    if(detected==null||raw.length>sstDocMaxMediaBytes){
      final reencode=_reencode;
      final again=reencode==null?null:await reencode(raw);
      if(again==null||again.length<100||again.length>sstDocMaxMediaBytes||sstDocMime(again)!='image/jpeg')return null;
      bytes=again;type='image/jpeg';
    }
    final sha=_sha(bytes);
    try{await remote.upload(s.central,sha,type,bytes);}on SstDocRejected{return null;}
    await db.insert(_media,{'scope':s.id,'ref':ref,'kind':kind,'sha256':sha,'mime':type,'uploaded':1},conflictAlgorithm:ConflictAlgorithm.replace);
    return sha;
  }

  // Central -> local: baixa só a mídia que este aparelho ainda não tem.
  Future<String> _toLocal(Database db,SstDocScope s,String entry,String value)async{
    final family=entry.split('/').first;
    if(family!='field'&&family!='sign')return value;
    final j=_decode(value);
    if(j is! Map<String,dynamic>)throw const FormatException('Documento recebido inválido.');
    if(family=='sign'){
      final marks=j['marks'];
      if(marks is! List)throw const FormatException('Assinaturas recebidas inválidas.');
      for(final m in marks){
        if(m is! Map)throw const FormatException('Assinatura recebida inválida.');
        final match=_mediaRef.firstMatch((m['pngBase64']??'').toString());
        if(match==null)continue;
        final bytes=await _download(s,match.group(1)!);
        if(sstDocMime(bytes)!='image/png')throw const FormatException('Assinatura recebida inválida.');
        m['pngBase64']=base64Encode(bytes);
      }
      return jsonEncode(j);
    }
    final p=entry.split('/'),kind=p[1];
    final d=p[2]=='item'?j['draft']:j;
    if(d is! Map)throw const FormatException('Relatório recebido inválido.');
    final sig=_mediaRef.firstMatch((d['signaturePath']??'').toString());
    if(sig!=null)d['signaturePath']=await _shaToLocal(db,s,kind,sig.group(1)!);
    final answers=d['answers'];
    if(answers is Map){
      for(final a in answers.values){
        if(a is! Map||a['photoPaths'] is! List)continue;
        final next=<String>[];
        for(final ref in a['photoPaths'] as List){
          if(ref is! String)continue;
          final m=_mediaRef.firstMatch(ref);
          next.add(m==null?ref:await _shaToLocal(db,s,kind,m.group(1)!));
        }
        a['photoPaths']=next;
      }
    }
    return jsonEncode(j);
  }

  Future<String> _shaToLocal(Database db,SstDocScope s,String kind,String sha)async{
    final known=await db.query(_media,columns:['ref'],where:'scope=? AND kind=? AND sha256=?',whereArgs:[s.id,kind,sha]);
    for(final row in known){
      final ref=row['ref'] as String;
      if(await media.exists(s.user,s.company,kind,ref))return ref;
    }
    final bytes=await _download(s,sha);
    final type=sstDocMime(bytes)!;
    final ref=await media.store(s.user,s.company,kind,sha,type,bytes);
    if(ref==null||ref.isEmpty)throw StateError('Mídia local indisponível.');
    await db.insert(_media,{'scope':s.id,'ref':ref,'kind':kind,'sha256':sha,'mime':type,'uploaded':1},conflictAlgorithm:ConflictAlgorithm.replace);
    return ref;
  }

  Future<Uint8List> _download(SstDocScope s,String sha)async{
    final bytes=await remote.download(s.central,sha);
    if(_sha(bytes)!=sha||sstDocMime(bytes)==null)throw StateError('Mídia corrompida.');
    return bytes;
  }
}
