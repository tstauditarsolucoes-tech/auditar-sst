import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:auditar_sst/services/sst_activity_guide_models.dart';
import 'package:auditar_sst/services/sst_document_signature_models.dart';
import 'package:auditar_sst/services/sst_document_sync_v1.dart';
import 'package:auditar_sst/services/sst_pet_nr33_models.dart';
import 'package:auditar_sst/services/sst_report_center_history.dart';
import 'package:auditar_sst/services/sst_report_center_models.dart';
import 'package:auditar_sst/services/sst_risk_documents_models.dart';

const user='tec_1_qa',company='empresa_a',central='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
final _ref=RegExp(r'sstdoc-media:v1:([0-9a-f]{64})');

/// The Central's rules (technical_document_v1) in memory.
class FakeServer {
  final docs=<String,Map<String,dynamic>>{};
  final media=<String,Uint8List>{};
  int seq=0,uploads=0,downloads=0;
  bool offline=false,pushOffline=false;
  bool Function(String value)? refuse;
  Map<String,dynamic> pull(int since){
    if(offline)throw StateError('offline');
    final rows=docs.entries.where((e)=>(e.value['seq'] as int)>since).toList()
      ..sort((a,b)=>(a.value['seq'] as int).compareTo(b.value['seq'] as int));
    return {'ok':true,'cursor':rows.isEmpty?since:rows.last.value['seq'],'reset':false,'hasMore':false,
      'entries':[for(final r in rows){'key':r.key,'revision':r.value['revision'],'seq':r.value['seq'],'value':r.value['value'],'editedAt':r.value['editedAt']}]};
  }
  Map<String,dynamic> push(List<Map<String,dynamic>> entries){
    if(offline||pushOffline)throw StateError('offline');
    for(final e in entries){
      final v=e['value'] as String;
      if(refuse?.call(v)==true||!sstDocEntryValid(e['key'] as String))throw const SstDocRejected();
      for(final m in _ref.allMatches(v)){if(!media.containsKey(m.group(1)))throw const SstDocRejected();}
    }
    final accepted=<Map<String,dynamic>>[],conflicts=<Map<String,dynamic>>[];
    for(final e in entries){
      final k=e['key'] as String,v=e['value'] as String,base=e['baseRevision'] as int,cur=docs[k];
      if(cur!=null&&cur['value']==v){accepted.add({'key':k,'revision':cur['revision'],'seq':cur['seq'],'unchanged':true});continue;}
      if(cur!=null&&(sstDocEntryIsItem(k)||base!=cur['revision'])||cur==null&&base!=0){
        conflicts.add(cur==null?{'key':k,'revision':0}:{'key':k,'revision':cur['revision'],'seq':cur['seq'],'value':cur['value'],'editedAt':cur['editedAt']});
        continue;
      }
      seq++;
      docs[k]={'revision':(cur?['revision'] as int? ?? 0)+1,'seq':seq,'value':v,'editedAt':e['editedAt'],'previous':cur?['value']};
      accepted.add({'key':k,'revision':docs[k]!['revision'],'seq':seq});
    }
    return {'ok':true,'accepted':accepted,'conflicts':conflicts};
  }
}
class FakeRemote implements SstDocRemote {
  FakeRemote(this.server);
  final FakeServer server;
  @override Future<Map<String,dynamic>> pull(String c,int since)async{expect(c,central);return server.pull(since);}
  @override Future<Map<String,dynamic>> push(String c,List<Map<String,dynamic>> entries)async{expect(c,central);return server.push(entries);}
  @override Future<void> upload(String c,String sha,String mime,Uint8List bytes)async{
    if(server.offline)throw StateError('offline');
    expect(sha256.convert(bytes).toString(),sha);expect(sstDocMime(bytes),mime);
    server.uploads++;server.media[sha]=Uint8List.fromList(bytes);
  }
  @override Future<Uint8List> download(String c,String sha)async{
    if(server.offline)throw StateError('offline');
    server.downloads++;return server.media[sha]!;
  }
}
class FakeMedia implements SstDocMediaIo {
  FakeMedia(this.device);
  final String device;
  final files=<String,Uint8List>{};
  @override Future<Uint8List?> read(String u,String c,String kind,String ref)async=>files[ref];
  @override Future<String?> store(String u,String c,String kind,String sha,String mime,Uint8List bytes)async{
    final ref='/$device/auditar_sst_field_reports/${u}_${c}_$kind/sync_$sha';
    files[ref]=bytes;return ref;
  }
  @override Future<bool> exists(String u,String c,String kind,String ref)async=>files.containsKey(ref);
}
class Clock {DateTime now=DateTime.utc(2026,12,28,10);void tick()=>now=now.add(const Duration(minutes:1));}
class Device {
  Device._(this.db,this.server,this.name,this.clock);
  static Future<Device> open(FakeServer server,String name,Clock clock)async{
    final db=await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,options:OpenDatabaseOptions(singleInstance:false));
    await db.execute('CREATE TABLE app_settings(key TEXT PRIMARY KEY, value TEXT)');
    return Device._(db,server,name,clock);
  }
  final Database db;
  final FakeServer server;
  final String name;
  final Clock clock;
  late final FakeMedia media=FakeMedia(name);
  late final SstDocumentSyncEngine engine=SstDocumentSyncEngine(remote:FakeRemote(server),media:media,clock:()=>clock.now);
  final scope=SstDocScope(user,company,central);
  Future<String> read(String key)async{
    final rows=await db.query('app_settings',where:'key=?',whereArgs:[key]);
    return rows.isEmpty?'':rows.single['value'] as String;
  }
  // Same path as AppDatabase.setSetting with its synchronization notice.
  Future<void> write(String key,String value)async{
    await db.insert('app_settings',{'key':key,'value':value},conflictAlgorithm:ConflictAlgorithm.replace);
    await engine.noteLocalWrite(db,scope,key);
  }
  Future<SstDocSyncResult> sync({List<String> apply=const ['risk/','pet/','field/','sign/','plan/'],DateTime? deadline})=>
    engine.sync(db,scope,apply:apply,deadline:deadline);
  SstRiskDocStore get risk=>SstRiskDocStore(read:read,write:write);
  SstPetStore get pet=>SstPetStore(read:read,write:write);
  SstFieldReportHistory get history=>SstFieldReportHistory(read:read,write:write);
  SstHandwrittenSignatureStore get signatures=>SstHandwrittenSignatureStore(read:read,write:write);
  SstActivityPlanStore get plans=>SstActivityPlanStore(read:read,write:write);
}

Uint8List _png(){
  final i=img.Image(width:48,height:48,numChannels:3);
  for(var y=0;y<48;y++){for(var x=0;x<48;x++){i.setPixelRgb(x,y,(x*13)%255,(y*29)%255,(x*y)%255);}}
  return img.encodePng(i);
}
Uint8List _jpg(int seed){
  final i=img.Image(width:40,height:40,numChannels:3);
  for(var y=0;y<40;y++){for(var x=0;x<40;x++){i.setPixelRgb(x,y,(x*7+seed)%255,(y*11)%255,(x+y+seed)%255);}}
  return img.encodeJpg(i);
}
SstRiskDocDraft _apr(String activity)=>SstRiskDocDraft(id:'apr-00001',kind:SstRiskDocKind.apr,companyId:company,
  activity:activity,sector:'Galpão 2',date:'2026-12-28',preparedBy:'Ana',blockers:'Chuva forte',emergency:'Ligar 193',
  items:const [SstRiskDocItem(id:'step-00001',step:'Isolar área',hazard:'Queda de material',consequence:'Lesão',controls:'Isolamento',owner:'Ana')]);
String _fieldDraftKey(SstFieldReportKind kind)=>'field_report_v1_'+Uri.encodeComponent(user)+'_'+Uri.encodeComponent(company)+'_'+kind.name;

void main(){
  sqfliteFfiInit();

  test('keys are the original stores\' keys, both ways, never indexes or other scopes',(){
    final k=SstDocKeys(user,company);
    expect(k.local('risk/apr/draft'),SstRiskDocStore.draftKey(user,company,SstRiskDocKind.apr));
    expect(k.local('risk/pt/item/abc12345'),SstRiskDocStore.archiveKey(user,company,SstRiskDocKind.pt,'abc12345'));
    expect(k.local('pet/draft'),SstPetStore.draftKey(user,company));
    expect(k.local('pet/item/pet-00001'),SstPetStore.itemKey(user,company,'pet-00001'));
    expect(k.local('field/nr12/draft'),_fieldDraftKey(SstFieldReportKind.nr12));
    expect(k.local('field/incident/item/visit-0001'),SstFieldReportHistory.visitKey(company,user,SstFieldReportKind.incident,'visit-0001'));
    expect(k.local('sign/risk_apr/apr-00001'),SstHandwrittenSignatureStore.key(user,company,'risk_apr','apr-00001'));
    expect(k.local('plan/current'),SstActivityPlanStore.key(user,company));
    for(final e in ['risk/apr/draft','risk/pt/item/abc12345','pet/draft','pet/item/pet-00001','field/nr12/draft',
      'field/incident/item/visit-0001','sign/risk_apr/apr-00001','sign/pet_nr33/pet-00001','plan/current']){
      expect(k.entry(k.local(e)!),e);
    }
    for(final other in [SstRiskDocStore.indexKey(user,company,SstRiskDocKind.apr),SstPetStore.indexKey(user,company),
      SstFieldReportHistory.indexKey(company,user,SstFieldReportKind.nr12),SstRiskDocStore.draftKey('tec_2',company,SstRiskDocKind.apr),
      SstRiskDocStore.draftKey(user,'empresa',SstRiskDocKind.apr),'field_report_v1_tec_1_qa_empresa_a_monthly','theme_mode']){
      expect(k.entry(other),isNull,reason:other);
    }
    expect(k.local('field/monthly/draft'),isNull);
    expect(k.local('../risk/apr/draft'),isNull);
  });

  test('documents made on one device open on another, with photos and signatures',()async{
    final server=FakeServer(),clock=Clock();
    final a=await Device.open(server,'phone',clock),b=await Device.open(server,'pc',clock);
    // Device A: APR draft and archived copy, its drawn signature, PET draft, plan, NR-12 visit with photo and signature.
    await a.risk.save(user,company,_apr('Solda'));
    await a.risk.archive(user,company,_apr('Solda'));
    final signed=SstHandwrittenMark(roleCode:'elaborador',roleLabel:'Elaborador',declaredName:'Ana',declaredFunction:'Técnica',
      signedAt:'2026-12-28T10:00:00Z',documentSnapshot:sstDocumentFingerprint(_apr('Solda').toJson()),pngBase64:base64Encode(_png()));
    await a.signatures.save(user:user,company:company,kind:'risk_apr',id:'apr-00001',mark:signed,allowedRoles:{'elaborador'});
    final pet=SstPetDraft(id:'pet-0000001',companyId:company,userId:user,values:const {'spaceId':'Tanque 3','location':'Área B'});
    await a.pet.save(pet);
    await a.plans.save(SstActivityPlan(userId:user,companyId:company,templateCode:'altura',activity:'Telhado',sector:'Galpão',updatedAt:'2026-12-28'));
    a.media.files['/phone/auditar_sst_field_reports/x/foto.jpg']=_jpg(1);
    a.media.files['/phone/auditar_sst_field_reports/x/assinatura.png']=_png();
    final q=SstFieldTemplates.of(SstFieldReportKind.nr12).questions.first.id;
    final visit=SstFieldDraft(kind:SstFieldReportKind.nr12,companyId:company,technician:'Ana',date:'2026-12-28',
      signaturePath:'/phone/auditar_sst_field_reports/x/assinatura.png')
      .update(q,const SstFieldAnswer(status:SstFieldStatus.conforming,photoPaths:['/phone/auditar_sst_field_reports/x/foto.jpg']));
    await a.write(_fieldDraftKey(SstFieldReportKind.nr12),jsonEncode(visit.toJson()));
    await a.history.archive(draft:visit,userId:user,id:'visit-0001');
    final pushed=await a.sync(apply:const []);
    expect(pushed.failed,0);
    expect(server.docs.keys.toSet(),{'risk/apr/draft','risk/apr/item/apr-00001','sign/risk_apr/apr-00001','pet/draft','plan/current',
      'field/nr12/draft','field/nr12/item/visit-0001'});
    // Only references reach the Central; each image is uploaded once.
    expect(server.docs['sign/risk_apr/apr-00001']!['value'],isNot(contains(signed.pngBase64)));
    expect(server.docs['field/nr12/draft']!['value'],isNot(contains('/phone/')));
    expect(server.uploads,3);
    // The APR text arrives exactly as saved (signature fingerprints depend on it).
    expect(server.docs['risk/apr/draft']!['value'],await a.read(SstRiskDocStore.draftKey(user,company,SstRiskDocKind.apr)));

    final received=await b.sync();
    expect(received.failed,0);
    expect(jsonEncode((await b.risk.load(user,company,SstRiskDocKind.apr)).toJson()),jsonEncode(_apr('Solda').toJson()));
    expect(await b.risk.listArchives(user,company,SstRiskDocKind.apr),['apr-00001']);
    expect((await b.risk.openArchive(user,company,SstRiskDocKind.apr,'apr-00001')).activity,'Solda');
    final marks=await b.signatures.validForDocument(user:user,company:company,kind:'risk_apr',id:'apr-00001',
      snapshot:sstDocumentFingerprint((await b.risk.load(user,company,SstRiskDocKind.apr)).toJson()));
    expect(marks.single.pngBase64,signed.pngBase64);
    expect((await b.pet.load(user,company)).values['spaceId'],'Tanque 3');
    expect((await b.plans.load(user,company))!.activity,'Telhado');
    final draftOnB=jsonDecode(await b.read(_fieldDraftKey(SstFieldReportKind.nr12))) as Map;
    final photo=((draftOnB['answers'] as Map)[q] as Map)['photoPaths'][0] as String;
    expect(photo,startsWith('/pc/'));
    expect(b.media.files[photo],a.media.files['/phone/auditar_sst_field_reports/x/foto.jpg']);
    expect(b.media.files[draftOnB['signaturePath']],a.media.files['/phone/auditar_sst_field_reports/x/assinatura.png']);
    final visits=await b.history.list(companyId:company,userId:user,kind:SstFieldReportKind.nr12);
    expect(visits.single.id,'visit-0001');
    final archived=await b.history.open(companyId:company,userId:user,kind:SstFieldReportKind.nr12,id:'visit-0001');
    expect(archived.draft.answer(q).photoPaths.single,photo);
    // Nothing new on a second pass; media already present is not downloaded again.
    final downloads=server.downloads;
    final again=await b.sync();
    expect(again.applied,0);expect(again.pushed,0);expect(server.downloads,downloads);
  });

  test('a draft started on one device continues on the other',()async{
    final server=FakeServer(),clock=Clock();
    final a=await Device.open(server,'phone',clock),b=await Device.open(server,'pc',clock);
    await a.risk.save(user,company,_apr('Solda'));
    await a.sync(apply:const []);
    await b.sync();
    clock.tick();
    await b.risk.save(user,company,_apr('Solda e corte'));
    await b.sync(apply:const []);
    await a.sync();
    expect((await a.risk.load(user,company,SstRiskDocKind.apr)).activity,'Solda e corte');
    expect(server.docs['risk/apr/draft']!['revision'],2);
  });

  test('the most recent edit wins a conflict and the other version is kept',()async{
    final server=FakeServer(),clock=Clock();
    final a=await Device.open(server,'phone',clock),b=await Device.open(server,'pc',clock);
    await a.risk.save(user,company,_apr('Base'));
    await a.sync(apply:const []);await b.sync();
    // A edits offline first; B edits later and syncs: B's version is newer.
    clock.tick();await a.risk.save(user,company,_apr('Edição antiga do celular'));
    clock.tick();await b.risk.save(user,company,_apr('Edição recente do PC'));
    await b.sync(apply:const []);
    final r=await a.sync();
    expect(r.conflicts,1);
    expect((await a.risk.load(user,company,SstRiskDocKind.apr)).activity,'Edição recente do PC');
    final backup=await a.db.query('sst_doc_sync_backup_v1');
    expect(backup.single['value'],contains('Edição antiga do celular'));
    // Now A edits after B: A's newer edit replaces it, and the Central keeps B's as previous.
    clock.tick();await b.risk.save(user,company,_apr('PC de novo'));
    clock.tick();await a.risk.save(user,company,_apr('Celular por último'));
    await b.sync(apply:const []);
    await a.sync(apply:const []);
    expect(server.docs['risk/apr/draft']!['value'],contains('Celular por último'));
    expect(server.docs['risk/apr/draft']!['previous'],contains('PC de novo'));
    await b.sync();
    expect((await b.risk.load(user,company,SstRiskDocKind.apr)).activity,'Celular por último');
  });

  test('a received version never replaces unsent local edits',()async{
    final server=FakeServer(),clock=Clock();
    final a=await Device.open(server,'phone',clock),b=await Device.open(server,'pc',clock);
    await a.risk.save(user,company,_apr('Base'));
    await a.sync(apply:const []);await b.sync();
    clock.tick();await b.risk.save(user,company,_apr('PC'));await b.sync(apply:const []);
    clock.tick();await a.risk.save(user,company,_apr('Celular sem rede'));
    server.pushOffline=true;
    await a.sync();
    expect((await a.risk.load(user,company,SstRiskDocKind.apr)).activity,'Celular sem rede');
    server.pushOffline=false;
    await a.sync();
    expect(server.docs['risk/apr/draft']!['value'],contains('Celular sem rede'));
  });

  test('documents already on the device before this version are sent on the first synchronization',()async{
    final server=FakeServer(),clock=Clock();
    final a=await Device.open(server,'phone',clock);
    await a.db.insert('app_settings',{'key':SstRiskDocStore.draftKey(user,company,SstRiskDocKind.ar),'value':jsonEncode(
      SstRiskDocDraft(id:'ar-000001',kind:SstRiskDocKind.ar,companyId:company,activity:'Antiga').toJson())});
    await a.db.insert('app_settings',{'key':SstRiskDocStore.indexKey(user,company,SstRiskDocKind.ar),'value':'{}'});
    await a.db.insert('app_settings',{'key':'theme_mode','value':'dark'});
    await a.sync(apply:const []);
    expect(server.docs.keys,['risk/ar/draft']);
  });

  test('a document refused by the Central does not hold back the others',()async{
    final server=FakeServer()..refuse=(v)=>v.contains('RECUSAR'),clock=Clock();
    final a=await Device.open(server,'phone',clock);
    await a.risk.save(user,company,_apr('RECUSAR'));
    await a.pet.save(SstPetDraft(id:'pet-0000002',companyId:company,userId:user));
    final r=await a.sync(apply:const []);
    expect(r.failed,1);
    expect(server.docs.keys,['pet/draft']);
    final again=await a.sync(apply:const []);
    expect(again.pushed,0);
    clock.tick();await a.risk.save(user,company,_apr('Corrigida'));
    await a.sync(apply:const []);
    expect(server.docs['risk/apr/draft']!['value'],contains('Corrigida'));
  });

  test('received archives respect the original index limits and the deadline',()async{
    final server=FakeServer(),clock=Clock();
    final a=await Device.open(server,'phone',clock),b=await Device.open(server,'pc',clock);
    final ids=[for(var i=0;i<30;i++)'old-'+i.toString().padLeft(5,'0')];
    await b.db.insert('app_settings',{'key':SstRiskDocStore.indexKey(user,company,SstRiskDocKind.apr),'value':jsonEncode(
      {'version':1,'user':user,'companyId':company,'kind':'apr','ids':ids})});
    await a.risk.archive(user,company,_apr('Nova'));
    await a.sync(apply:const []);
    // Past the deadline nothing is written.
    await b.sync(deadline:clock.now.subtract(const Duration(seconds:1)));
    expect(await b.read(SstRiskDocStore.archiveKey(user,company,SstRiskDocKind.apr,'apr-00001')),'');
    await b.sync();
    final list=await b.risk.listArchives(user,company,SstRiskDocKind.apr);
    expect(list.length,30);expect(list.first,'apr-00001');expect(list,isNot(contains('old-00029')));
  });

  test('without network the device keeps working with what it has',()async{
    final server=FakeServer()..offline=true,clock=Clock();
    final a=await Device.open(server,'phone',clock);
    await a.risk.save(user,company,_apr('Sem rede'));
    final r=await a.sync();
    expect(r.failed,greaterThan(0));
    expect((await a.risk.load(user,company,SstRiskDocKind.apr)).activity,'Sem rede');
    server.offline=false;
    await a.sync();
    expect(server.docs.keys,['risk/apr/draft']);
  });
}
