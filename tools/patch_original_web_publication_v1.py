#!/usr/bin/env python3
"""Apply only to the exact photo-enabled checkpoint, after the connection patch.
No changes to native builds unless explicitly compiled with the Web-only gate.
"""
from pathlib import Path
import argparse,hashlib
BASE={
 'lib/neon_pilot/neon_sync_transport_v1.dart':'865d71741eee04eab615713bf0a31c147f5a640c1271bda003b5ddf055622091',
 'lib/neon_pilot/neon_original_inspection_insert_v1.dart':'562e1b42544573652253b3c366111cab35d680768c83bbfa2a15d866598665c1',
 'lib/screens/report_screen.dart':'3578f99b190e069520cfa6b78f5b23ae67fe41ec7d6979e82f62badb97fb63a7',
}
def once(s,a,b):
 if s.count(a)!=1: raise ValueError('Unexpected anchor: '+a[:100])
 return s.replace(a,b,1)
def transport(s):
 return once(s,'  /// Only explicit, frozen publication requests; retry the identical body.', '''  /// Read-only, version-bound review from the central source. No publication.
  Future<Map<String,dynamic>> publicationPreview(String companyId,String recordId,int version) async {
    if(expectedCompany!=companyId||!_uuid.hasMatch(companyId)||!_id(recordId)||!_version(version)||version<1) _bad('invalid_publication');
    await verifyEpoch();
    return _request('POST','/api/v1/companies/$companyId/sync/publication-preview',
      query:{'epoch':expectedEpoch},body:jsonEncode({'recordId':recordId,'serverVersion':version}));
  }

  /// Only explicit, frozen publication requests; retry the identical body.''')
def entry(s):
 s=once(s,"import 'dart:typed_data';", """import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'neon_original_publication_v1.dart';""")
 s=once(s,'class NeonOriginalInspectionInsert {', '''const neonOriginalWebPublication=kIsWeb&&neonOriginalWebProduction&&bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_PUBLICATION',defaultValue:false);
class NeonOriginalInspectionInsert {
 static Future<T> _publication<T>(Database db,String company,Future<T> Function(OriginalPublicationCoordinator) run)async{
  if(!neonOriginalWebPublication||!neonOriginalSaveQa||!neonOriginalReceiveQa)throw const CentralSyncException('publication_disabled');
  final auth=NeonOriginalSession.auth;
  if(auth==null)throw const CentralSyncException('authentication_required');
  final bridge=await _attach(db,auth,company);
  try{
   await bridge.initialize();
   final coordinator=OriginalPublicationCoordinator(db:db,scope:bridge.outbox.scope,
    companyId:bridge.mapping.centralCompanyId,localCompanyId:company,
    transport:auth.transportFor(bridge.mapping.centralCompanyId),
    authorized:()=>identical(NeonOriginalSession.auth,auth)&&bridge.mapping.matches(auth.profile),
    newOperationId:()=>const Uuid().v4());
   return await run(coordinator);
  }finally{bridge.close();}
 }
 static Future<OriginalPublicationReview> reviewPublication(Database db,String company,String id)=>
  _publication(db,company,(coordinator)=>coordinator.review(id));
 static Future<String> publishReviewed(Database db,String company,OriginalPublicationReview review,{required bool confirmed})=>
  _publication(db,company,(coordinator)=>coordinator.publish(review,confirmed:confirmed));
''')
 return s
def report(s):
 s=once(s,"import '../neon_pilot/neon_original_save_bridge_v1.dart';", """import '../neon_pilot/neon_original_save_bridge_v1.dart';
import '../neon_pilot/neon_original_inspection_insert_v1.dart';
import '../neon_pilot/neon_sync_transport_v1.dart';
import '../widgets/original_publication_review_dialog.dart';""")
 s=once(s,"  String reportCompanyId = '';", """  String reportCompanyId = '';
  bool _reportFinalized=false;
  bool _publicationBusy=false;""")
 s=once(s,"      reportCompanyId = '${header?['company_id'] ?? ''}'.trim();", """      reportCompanyId = '${header?['company_id'] ?? ''}'.trim();
      _reportFinalized=header?['status']=='Finalizada';""")
 s=once(s,"  Future<void> _sharePdf({required bool executive}) async {", """  Future<void> _reviewClientPublication() async {
    if (!neonOriginalWebPublication || !_reportFinalized || reportCompanyId.isEmpty || _publicationBusy) return;
    setState(()=>_publicationBusy=true);
    try {
      final db=await AppDatabase.instance.database;
      final review=await NeonOriginalInspectionInsert.reviewPublication(db,reportCompanyId,widget.inspectionId);
      if(!mounted)return;
      if(review.receiptId!=null){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Publicação desta vistoria já confirmada no servidor.')));
        return;
      }
      final confirmed=await showOriginalPublicationReview(context,review);
      if(!mounted||!confirmed)return;
      await NeonOriginalInspectionInsert.publishReviewed(db,reportCompanyId,review,confirmed:true);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Dados da vistoria publicados no Painel do Cliente. PDF e fotos ainda não compartilhados.')));
    }catch(e){
      if(!mounted)return;
      final code=e is CentralSyncException?e.code:'central_unavailable';
      final message=switch(code){
        'publication_pending_sync'=>'Aguarde a sincronização das alterações desta empresa e tente novamente.',
        'inspection_not_finalized'=>'Finalize a vistoria antes de publicar.',
        'sync_conflict'||'publication_review_changed'=>'A vistoria foi alterada ou já publicada. Confira a situação antes de tentar novamente.',
        'authentication_required'||'session_closed'||'forbidden'=>'A sessão ou o acesso à empresa não está autorizado.',
        'central_not_ready'=>'Publicação ainda indisponível na Central.',
        _=>'Não foi possível confirmar a operação. Confira a publicação antes de reenviar.',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
    }finally{if(mounted)setState(()=>_publicationBusy=false);}
  }

  Future<void> _sharePdf({required bool executive}) async {""")
 s=once(s,"""          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _reportBusy ? null : _sendReportByEmail,""", """          if (neonOriginalWebPublication && _reportFinalized && reportCompanyId.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _reportBusy || _publicationBusy ? null : _reviewClientPublication,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(_publicationBusy ? 'Conferindo publicação...' : 'Publicar vistoria no Painel do Cliente'),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _reportBusy ? null : _sendReportByEmail,""")
 return s
def main(root):
 for name,fn in zip(BASE,[transport,entry,report]):
  p=root/name;raw=p.read_bytes()
  if hashlib.sha256(raw).hexdigest()!=BASE[name]:raise ValueError('Source checkpoint mismatch: '+name)
  out=fn(raw.decode().replace('\r\n','\n'))
  if b'\r\n' in raw:out=out.replace('\n','\r\n')
  p.write_bytes(out.encode())
 here=Path(__file__).parent/'web_publication_v1'
 for file,target in [
 ('neon_original_publication_v1.dart','lib/neon_pilot/neon_original_publication_v1.dart'),
 ('original_publication_review_dialog.dart','lib/widgets/original_publication_review_dialog.dart'),
 ('neon_original_publication_v1_test.dart','test/neon_original_publication_v1_test.dart')]:
  p=root/target
  if p.exists():raise ValueError('Unexpected new file: '+target)
  p.write_bytes((here/file).read_bytes())
 print('WEB_PUBLICATION_CHECKPOINT_OK')
if __name__=='__main__':
 ap=argparse.ArgumentParser();ap.add_argument('root',type=Path);main(ap.parse_args().root)
