#!/usr/bin/env python3
"""Opt-in Web-only attachment sharing, after the exact reviewed publication patch."""
from pathlib import Path
import argparse,hashlib
BASE={
 'lib/neon_pilot/neon_original_publication_v1.dart':'e8bc570430f8f2579c52c0c7ee421e152830df1303fa75cdec7d037ea6804bd7',
 'lib/neon_pilot/neon_sync_transport_v1.dart':'ab9c188a68c559d495d848e7d02b7ba97c34e836fc8914dcfa252f8d3ffe4155',
 'lib/neon_pilot/neon_original_inspection_insert_v1.dart':'f501d620f25fb37241af4cb4ec9f53a3a4b5a36e51b111ce3ceeddb56efdf7cf',
 'lib/neon_pilot/neon_original_signature_sender_web_v1.dart':'5f975dd06470594c716a7c444aac0473f6aea71db5288ff292b1833f21ad9445',
 'lib/neon_pilot/neon_original_signature_sender_native_v1.dart':'15187f9ed68a73bb02ee5b24b804d97e7ffa19d288c82030fd96e9c64d8a93ff',
 'lib/neon_pilot/neon_media_queue_v1.dart':'bb68d080d2b2f4340231aa01eb686101dae58a3734e058043b109e1dc4f069e6',
 'lib/screens/report_screen.dart':'963f4cb65dc79ab401f203bb8f0a8ff41754aa4b477569e415f8a4da56e78830',
}
def once(s,a,b):
 if s.count(a)!=1:raise ValueError('Unexpected anchor: '+a[:100])
 return s.replace(a,b,1)
def coordinator(s):
 return once(s,' Future<OriginalPublicationReview> review(String id)async{',''' Future<OriginalPublicationReview> confirmedReview(String id)async{
  _check();
  final result=await db.transaction((tx)async{
   await _table(tx);
   final rows=await _saved(tx,id);
   if(rows.length!=1)_fail('publication_required');
   final review=_restore(id,rows.single);
   if(review.receiptId==null)_fail('publication_required');
   if(await _versionReady(tx,id)!=review.version)_fail('publication_review_changed');
   return review;
  });
  _check();return result;
 }
 Future<void> shareMedia(String record,String kind,String asset,{required String expectedReceipt})async{
  final review=await confirmedReview(record);
  if(review.receiptId!=expectedReceipt)_fail('publication_review_changed');
  if(kind=='photo'){
   final rows=await db.rawQuery("""
    SELECT p.asset_id FROM neon_original_photo_v1 p
    JOIN evidence_photos e ON e.id=p.asset_id AND e.answer_id=p.answer_id
    JOIN answers a ON a.id=e.answer_id AND a.inspection_id=p.record_id
    WHERE p.scope=? AND p.record_id=? AND p.asset_id=? AND p.confirmed=1
   """,[scope,record,asset]);
   if(rows.length!=1)_fail('media_not_ready');
  }
  _check();
  await transport.sharePublicationMedia(companyId,expectedReceipt,record,kind,asset);
  _check();
 }
 Future<OriginalPublicationReview> review(String id)async{''')
def transport(s):
 return once(s,'  /// Only explicit, frozen publication requests; retry the identical body.','''  Future<void> sharePublicationMedia(String companyId,String inspectionId,String recordId,String kind,String assetId)async{
    if(expectedCompany!=companyId||!_uuid.hasMatch(companyId)||!_uuid.hasMatch(inspectionId)||!_uuid.hasMatch(assetId)||
      !RegExp(r'^[A-Za-z0-9_-]{1,120}$').hasMatch(recordId)||!const ['pdf','photo'].contains(kind))_bad('invalid_scope');
    await verifyEpoch();
    final r=await _request('POST','/api/v1/companies/$companyId/sync/publication-media',
      query:{'epoch':expectedEpoch},body:jsonEncode({'action':'share','inspectionId':inspectionId,'recordId':recordId,'kind':kind,'assetId':assetId}));
    if(r['shared']!=true||r['changed'] is! bool)_bad('invalid_response');
  }

  /// Only explicit, frozen publication requests; retry the identical body.''')
def entry(s):
 s=once(s,"import 'package:uuid/uuid.dart';","import 'package:uuid/uuid.dart';\nimport 'package:crypto/crypto.dart';\nimport 'neon_media_queue_v1.dart';")
 s=once(s,'class NeonOriginalInspectionInsert {','''const neonOriginalWebPublicationMedia=neonOriginalWebPublication&&bool.fromEnvironment('SST_NEON_ORIGINAL_WEB_PUBLICATION_MEDIA',defaultValue:false);
class NeonOriginalInspectionInsert {
 static Future<void> shareClientPhoto(Database db,String company,String record,String path)async{
  if(!neonOriginalWebPublicationMedia)throw const CentralSyncException('publication_disabled');
  final (source,asset)=parseWebPhotoPath(path);
  if(source!=record)throw const CentralSyncException('scope_mismatch');
  await _publication(db,company,(c)async{
   final review=await c.confirmedReview(record);
   await c.shareMedia(record,'photo',asset,expectedReceipt:review.receiptId!);
  });
 }
 static Future<void> shareClientPdf(Database db,String company,String record,Uint8List bytes)async{
  if(!neonOriginalWebPublicationMedia)throw const CentralSyncException('publication_disabled');
  await _publication(db,company,(c)async{
   final review=await c.confirmedReview(record);
   final checksum=sha256.convert(bytes).toString();
   final asset=const Uuid().v5('6ba7b810-9dad-11d1-80b4-00c04fd430c8','auditar-pdf-v1:${c.companyId}:$record:$checksum');
   final item=NeonMediaItem.inspectionPdf(companyId:c.companyId,recordId:record,assetId:asset,bytes:bytes);
   final token=await c.transport.token();
   if(token==null||!c.authorized())throw const CentralSyncException('authentication_required');
   await c.transport.verifyEpoch();
   if(!c.authorized())throw const CentralSyncException('session_closed');
   await originalPdfSender(c.transport.expectedEpoch)(c.transport.origin,token,item);
   if(!c.authorized())throw const CentralSyncException('session_closed');
   await c.shareMedia(record,'pdf',asset,expectedReceipt:review.receiptId!);
  });
 }
''')
 return s
def web(s):
 return s+'''
NeonMediaSender originalPdfSender(String epoch)=>(origin,token,item)async{
 if(item.kind!='pdf')throw const CentralSyncException('invalid_scope');
 await NeonBrowserTransport.originalPage(origin).uploadInspectionMedia(token,companyId:item.companyId,
  recordId:item.recordId,assetId:item.assetId,epoch:epoch,kind:item.kind,mime:item.mime,checksum:item.checksum,bytes:item.bytes);
 return CentralResponse(200,jsonEncode({'ok':true,'asset':item.metadata}));
};
'''
def native(s):
 return s+"\nNeonMediaSender originalPdfSender(String epoch)=>(origin,token,item)async=>throw StateError('Somente Web.');\n"
def item(s):
 return once(s,' Uint8List get bytes=>Uint8List.fromList(_bytes);',''' factory NeonMediaItem.inspectionPdf({required String companyId,required String recordId,required String assetId,required Uint8List bytes}){
  if(!_uuid.hasMatch(companyId)||!_id.hasMatch(recordId)||recordId.startsWith('ronda-')||!_uuid.hasMatch(assetId))_fail('invalid_scope');
  final copy=Uint8List.fromList(bytes);
  if(copy.length<5||copy.length>maxMediaBytes)_fail('invalid_size');
  if(ascii.decode(copy.sublist(0,5),allowInvalid:true)!='%PDF-')_fail('invalid_media');
  return NeonMediaItem._(companyId,recordId,assetId,'pdf','application/pdf',sha256.convert(copy).toString(),copy);
 }
 Uint8List get bytes=>Uint8List.fromList(_bytes);''')
def report(s):
 s=once(s,'  Future<void> _sharePdf({required bool executive}) async {','''  String _mediaShareError(Object error){
    final code=error is CentralSyncException?error.code:'';
    return switch(code){
      'publication_required'=>'Publique primeiro os dados desta vistoria no Painel do Cliente.',
      'publication_pending_sync'||'publication_review_changed'=>'Aguarde a sincronização ou revise a publicação desta vistoria.',
      'invalid_size'=>'O PDF excede o limite de 3 MB para compartilhamento.',
      'media_not_ready'=>'A fotografia ainda não foi confirmada na Central.',
      'authentication_required'||'session_closed'||'forbidden'=>'Sessão ou empresa não autorizada.',
      _=>'Não foi possível confirmar o compartilhamento. Tente novamente com o mesmo arquivo.',
    };
  }
  Future<void> _shareClientPdf(BuildContext preview,Uint8List bytes) async{
    if(!neonOriginalWebPublicationMedia||!_reportFinalized||_publicationBusy)return;
    setState(()=>_publicationBusy=true);
    try{
      final confirmed=await showDialog<bool>(context:preview,barrierDismissible:false,builder:(c)=>AlertDialog(
        title:const Text('Compartilhar este PDF com o cliente?'),
        content:const Text('O arquivo mostrado nesta pré-visualização, incluindo as informações e assinaturas contidas no relatório, ficará disponível aos usuários autorizados desta empresa.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancelar')),
          FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Confirmar PDF'))]));
      if(confirmed!=true||!mounted||!preview.mounted)return;
      await NeonOriginalInspectionInsert.shareClientPdf(await AppDatabase.instance.database,reportCompanyId,widget.inspectionId,bytes);
      if(preview.mounted)ScaffoldMessenger.of(preview).showSnackBar(const SnackBar(content:Text('PDF compartilhado no Painel do Cliente.')));
    }catch(e){if(preview.mounted)ScaffoldMessenger.of(preview).showSnackBar(SnackBar(content:Text(_mediaShareError(e))));}
    finally{if(mounted)setState(()=>_publicationBusy=false);}
  }
  Future<void> _shareClientPhoto() async {
    if(!neonOriginalWebPublicationMedia||!_reportFinalized||_publicationBusy)return;
    setState(()=>_publicationBusy=true);
    try{
      final db=AppDatabase.instance;
      final choices=<({String path,String label})>[];
      for(final answer in await db.getAnswers(widget.inspectionId)){
        for(final photo in await db.getPhotosForAnswer(answer.id)){
          if(photo.path.startsWith('sst-web-photo-v1:${widget.inspectionId}:')){
            choices.add((path:photo.path,label:'${answer.questionText} • Foto ${photo.sortOrder+1}'));
          }
        }
      }
      if(!mounted)return;
      if(choices.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Não há fotografias Web desta vistoria para compartilhar.')));return;}
      final choice=await showDialog<({String path,String label})>(context:context,builder:(c)=>SimpleDialog(
        title:const Text('Escolher fotografia'),children:[
          for(final item in choices)SimpleDialogOption(onPressed:()=>Navigator.pop(c,item),child:Text(item.label)),
          SimpleDialogOption(onPressed:()=>Navigator.pop(c),child:const Text('Cancelar'))]));
      if(choice==null||!mounted)return;
      final bytes=await NeonOriginalInspectionInsert.readWebPhoto(await db.database,choice.path);
      if(!mounted)return;
      final confirmed=await showDialog<bool>(context:context,barrierDismissible:false,builder:(c)=>AlertDialog(
        title:const Text('Compartilhar esta fotografia?'),
        content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          Text(choice.label),const SizedBox(height:8),Image.memory(bytes,fit:BoxFit.contain),
          const SizedBox(height:8),const Text('Confira o conteúdo. A foto ficará disponível aos usuários autorizados desta empresa.')] ))),
        actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancelar')),
          FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Confirmar fotografia'))]));
      if(confirmed!=true||!mounted)return;
      await NeonOriginalInspectionInsert.shareClientPhoto(await db.database,reportCompanyId,widget.inspectionId,choice.path);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Fotografia compartilhada no Painel do Cliente.')));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(_mediaShareError(e))));}
    finally{if(mounted)setState(()=>_publicationBusy=false);}
  }

  Future<void> _sharePdf({required bool executive}) async {''')
 # The existing PDF preview remains intact. Add a client-share action only to its exact builder.
 s=once(s,"            (_) => Scaffold(\n              appBar: AppBar(\n                title: Text(\n                  executive","            (previewContext) => Scaffold(\n              appBar: AppBar(\n                actions: [if(neonOriginalWebPublicationMedia&&_reportFinalized&&reportCompanyId.isNotEmpty)\n                  TextButton(onPressed:()=>_shareClientPdf(previewContext,bytes),child:const Text('Compartilhar PDF com cliente'))],\n                title: Text(\n                  executive")
 s=once(s,"label: Text(_publicationBusy ? 'Conferindo publicação...' : 'Publicar vistoria no Painel do Cliente'),\n            ),","""label: Text(_publicationBusy ? 'Conferindo publicação...' : 'Publicar vistoria no Painel do Cliente'),
            ),
            if(neonOriginalWebPublicationMedia) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _reportBusy||_publicationBusy?null:_shareClientPhoto,
                icon:const Icon(Icons.photo_outlined),
                label:const Text('Compartilhar fotografia com cliente'),
              ),
            ],""")
 return s
def main(root):
 for name,fn in zip(BASE,[coordinator,transport,entry,web,native,item,report]):
  p=root/name;raw=p.read_bytes()
  if hashlib.sha256(raw).hexdigest()!=BASE[name]:raise ValueError('Source checkpoint mismatch: '+name)
  out=fn(raw.decode().replace('\r\n','\n'))
  if b'\r\n' in raw:out=out.replace('\n','\r\n')
  p.write_bytes(out.encode())
 print('WEB_PUBLICATION_MEDIA_CHECKPOINT_OK')
if __name__=='__main__':
 ap=argparse.ArgumentParser();ap.add_argument('root',type=Path);main(ap.parse_args().root)
