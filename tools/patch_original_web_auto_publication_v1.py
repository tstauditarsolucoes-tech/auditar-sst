#!/usr/bin/env python3
"""Exact checkpoint patch. Feature is opt-in at compile time, QA Web only."""
import argparse
import hashlib
import shutil
from pathlib import Path

BASE = {
 'lib/neon_pilot/neon_original_inspection_insert_v1.dart':'6f5d6554b785816395a0bf1a3a05a24e793195dcb8af29b684f33b03cb493672',
 'lib/neon_pilot/neon_original_save_bridge_v1.dart':'f280e0bdcef7d4cade52634083e83b8f6559e83eb4bda3b5b6b4c3dcbc7221cb',
 'lib/database.dart':'15b140c19fb7a928a17468194c97f7b4ae0c4193642fb776f3b611c0219bee61',
 'lib/screens/signature_screen.dart':'095d4034d4a35538f8159628ea70c208614d78ff2264047c59e7e87a1993d8c7',
 'lib/screens/report_screen.dart':'9eccc4a4f8019feaafb51633849a43344f335b3611c0f35be9ec9d785651bfa6',
}

def once(s,a,b):
 if s.count(a)!=1: raise ValueError('Unexpected anchor: '+a[:140])
 return s.replace(a,b,1)

def entry(s):
 s=once(s,"import 'neon_original_publication_v1.dart';","import 'neon_original_publication_v1.dart';\nimport 'neon_original_auto_publication_v1.dart';")
 s=once(s,'class NeonOriginalInspectionInsert {','''// Never enabled by the production or native build, even if the define is set.
const neonOriginalAutoPublication=neonOriginalWebPublication&&neonWebTarget=='homologacao'&&
 neonOriginalOrigin==neonWebHomologationOrigin&&neonOriginalEpoch==neonWebHomologationEpoch&&
 bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_AUTO_PUBLICATION_QA',defaultValue:false);
class NeonOriginalInspectionInsert {
 static Future<String?> autoPublicationStatus(Database db,String company,String record){
  if(!neonOriginalAutoPublication)return Future.value(null);
  return _publication(db,company,(c)=>OriginalAutoPublicationQueue(c).status(record));
 }''')
 s=once(s,'''       photoSender:neonOriginalPhotoWeb?originalPhotoSender(auth.epoch):null);''','''       photoSender:neonOriginalPhotoWeb?originalPhotoSender(auth.epoch):null,
       afterCatchup:neonOriginalAutoPublication?()async{
        final coordinator=OriginalPublicationCoordinator(db:db,scope:bridge.outbox.scope,
         companyId:bridge.mapping.centralCompanyId,localCompanyId:company.legacyId!,
         transport:auth.transportFor(company.id),
         authorized:()=>identical(NeonOriginalSession.auth,auth)&&identical(auth.profile,profile)&&bridge.mapping.matches(auth.profile),
         newOperationId:()=>const Uuid().v4());
        return OriginalAutoPublicationQueue(coordinator).runOne(caughtUp:true);
       }:null);''')
 s=once(s,'''String? where,List<Object?>? whereArgs,ConflictAlgorithm? conflictAlgorithm,Map<String,Uint8List>? webSignatures,
 })async{''','''String? where,List<Object?>? whereArgs,ConflictAlgorithm? conflictAlgorithm,Map<String,Uint8List>? webSignatures,
  bool autoPublish=false,
 })async{''')
 s=once(s,"    if(count!=1)throw StateError('Finalização não confirmada.');",'''    if(count!=1)throw StateError('Finalização não confirmada.');
    if(neonOriginalAutoPublication&&autoPublish&&values['status']=='Finalizada'){
     await OriginalAutoPublicationQueue.enqueueFinalization(tx,scope:bridge.outbox.scope,
      record:id,localCompany:rows.single['company_id'] as String,selected:true,
      previousStatus:current.single['status'] as String?,
      authorized:()=>identical(NeonOriginalSession.auth,auth)&&bridge.mapping.matches(auth.profile));
    }''')
 return s

def bridge(s):
 s=once(s,'''Future<bool> synchronizeOnce(NeonSyncTransport transport,{required bool receive,NeonMediaSender? signatureSender,NeonMediaSender? photoSender})async{''','''Future<bool> synchronizeOnce(NeonSyncTransport transport,{required bool receive,NeonMediaSender? signatureSender,NeonMediaSender? photoSender,
  Future<bool> Function()? afterCatchup})async{''')
 s=once(s,"   didWork=didWork||received['applied']!>0;","""   didWork=didWork||received['applied']!>0;
   // Only after an acknowledged full inbound page AND original writes.
   if(received['hasMore']==0&&afterCatchup!=null){
    _check();
    final published=await afterCatchup();
    _check();didWork=didWork||published;
   }""")
 s=once(s,"   return await inbox.applyPage(since,page,limit:limit,applyOperational:(tx,remote)async{","   final received=await inbox.applyPage(since,page,limit:limit,applyOperational:(tx,remote)async{")
 s=once(s,'''    _check();
   });
  }finally{_sending=false;}
 }
 void close(){_closed=true;}''','''    _check();
   });
   return {...received,'hasMore':page['hasMore']==true?1:0};
  }finally{_sending=false;}
 }
 void close(){_closed=true;}''')
 return s

def database(s):
 s=once(s,'''    Map<String,Uint8List>? webSignatures,
  }) async {
    final db = await database;
    await NeonOriginalInspectionInsert.updateFinalData''','''    Map<String,Uint8List>? webSignatures,
    bool autoPublish = false,
  }) async {
    final db = await database;
    await NeonOriginalInspectionInsert.updateFinalData''')
 return once(s,'''      webSignatures: webSignatures,
    );
  }

  Future<void> updateInspectionReportPreferences''','''      webSignatures: webSignatures,
      autoPublish: autoPublish,
    );
  }

  Future<void> updateInspectionReportPreferences''')

def signature(s):
 s=once(s,"import '../neon_pilot/neon_original_session_v1.dart';","import '../neon_pilot/neon_original_session_v1.dart';\nimport '../neon_pilot/neon_original_inspection_insert_v1.dart' show neonOriginalAutoPublication;")
 s=once(s,"  bool includeActionPlan = true;","""  bool includeActionPlan = true;
  bool _autoPublicationSelected = true;
  bool _alreadyFinalized = true; // fail closed until header was loaded""")
 s=once(s,"    if (header != null) {","    if (header != null) {\n      _alreadyFinalized = header['status']=='Finalizada';")
 s=once(s,"      webSignatures: _centralWebSignatures ? selectedWeb : null,","""      webSignatures: _centralWebSignatures ? selectedWeb : null,
      autoPublish: neonOriginalAutoPublication&&!_alreadyFinalized&&_autoPublicationSelected,""")
 s=once(s,'''        children: [
          if (widget.preserveExisting)''','''        children: [
          if(neonOriginalAutoPublication&&!_alreadyFinalized)
            Card(child:CheckboxListTile(
              title:const Text('Publicar automaticamente no Painel do Cliente'),
              subtitle:const Text('Ao finalizar e sincronizar, os dados da vistoria e as ações serão publicados. PDF, fotos e assinaturas permanecem privados. Desmarque para publicar manualmente depois.'),
              value:_autoPublicationSelected,
              onChanged:finishing?null:(value)=>setState(()=>_autoPublicationSelected=value??false),
            )),
          if (widget.preserveExisting)''')
 return s

def report(s):
 s=once(s,'''            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _reportBusy || _publicationBusy ? null : _reviewClientPublication,''','''            const SizedBox(height: 10),
            if(neonOriginalAutoPublication)
              FutureBuilder<String?>(
                future:AppDatabase.instance.database.then((db)=>NeonOriginalInspectionInsert.autoPublicationStatus(db,reportCompanyId,widget.inspectionId)),
                builder:(context,snapshot){
                  final label=switch(snapshot.data){
                   'pending'=>'Última consulta: publicação automática agendada. Aguarde a sincronização.',
                   'published'=>'Publicação da vistoria confirmada.',
                   'review_required'=>'Publicação automática precisa de revisão. Confira a situação antes de reenviar.',
                   _=>null,
                  };
                  return label==null?const SizedBox.shrink():Text(label);
                },
              ),
            OutlinedButton.icon(
              onPressed: _reportBusy || _publicationBusy ? null : _reviewClientPublication,''')
 return s

def main(root):
 funcs=[entry,bridge,database,signature,report]
 edits={}
 for (name,digest),fn in zip(BASE.items(),funcs):
  p=root/name;raw=p.read_bytes()
  if hashlib.sha256(raw).hexdigest()!=digest:raise ValueError('Source checkpoint mismatch: '+name)
  edits[p]=fn(raw.decode())
 fixtures=Path(__file__).resolve().parent/'web_auto_publication_v1'
 for p,code in edits.items():p.write_text(code)
 shutil.copyfile(fixtures/'neon_original_auto_publication_v1.dart',root/'lib/neon_pilot/neon_original_auto_publication_v1.dart')
 shutil.copyfile(fixtures/'neon_original_auto_publication_v1_test.dart',root/'test/neon_original_auto_publication_v1_test.dart')

if __name__=='__main__':
 parser=argparse.ArgumentParser();parser.add_argument('root',type=Path)
 main(parser.parse_args().root)
