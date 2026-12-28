#!/usr/bin/env python3
"""Add staff management after the pinned Web target patch; no native changes."""
from pathlib import Path
import argparse,hashlib
BASE={'lib/neon_pilot/neon_original_publication_v1.dart': '21bafcb9f1769c27bb0235f5712eb54154ae958d9cfc9116f05fb0540c9cde7f', 'lib/neon_pilot/neon_sync_transport_v1.dart': 'fbdb7311202bab2874d87d2d467e5a81443ec3b1faa444780eacaec667210b85', 'lib/neon_pilot/neon_original_inspection_insert_v1.dart': '7d2fb7face96b548b0de3ffd1d67d552df82eb78e3aeeca3283ef63f0a010c6b', 'lib/screens/report_screen.dart': '75eb795eee3a68ee39cfc0943a753ed038af69c347370e6e26caac2af56e36e3'}

def once(s,a,b):
 if s.count(a)!=1:raise ValueError('Unexpected anchor: '+a[:100])
 return s.replace(a,b,1)
def manage_coordinator(s):
 s=once(s,'class OriginalPublicationCoordinator {','''class OriginalSharedMediaItem {
 final String kind,assetId,mime;
 final int size;
 final DateTime sharedAt;
 const OriginalSharedMediaItem._(this.kind,this.assetId,this.mime,this.size,this.sharedAt);
 String get label=>'${kind=='pdf'?'PDF':'Fotografia'} • ${assetId.substring(0,8)}';
}
class OriginalSharedMediaReview {
 final String scope,companyId,recordId;
 final String? inspectionId;
 final List<OriginalSharedMediaItem> items;
 const OriginalSharedMediaReview._(this.scope,this.companyId,this.recordId,this.inspectionId,this.items);
 factory OriginalSharedMediaReview.parse(String scope,String company,String record,Map<String,dynamic> r){
  final inspection=r['inspectionId'],items=r['items'];
  if(!_keys(r,['ok','companyId','recordId','inspectionId','items'])||r['ok']!=true||r['companyId']!=company||r['recordId']!=record||
     (inspection!=null&&(inspection is! String||!_uuid.hasMatch(inspection)))||items is! List||items.length>100||(inspection==null&&items.isNotEmpty))_fail('invalid_response');
  final seen=<String>{},out=<OriginalSharedMediaItem>[];
  for(final x in items){
   if(!_keys(x,['kind','assetId','mime','size','sharedAt']))_fail('invalid_response');
   final kind=x['kind'],asset=x['assetId'],mime=x['mime'],size=x['size'],date=x['sharedAt'];
   if(!const ['photo','pdf'].contains(kind)||asset is! String||!_uuid.hasMatch(asset)||!seen.add('$kind:$asset')||
      !(kind=='pdf'?mime=='application/pdf':const ['image/jpeg','image/png','image/webp'].contains(mime))||
      size is! int||size<1||size>3145728||!_time(date))_fail('invalid_response');
   out.add(OriginalSharedMediaItem._(kind as String,asset,mime as String,size,DateTime.parse(date as String)));
  }
  return OriginalSharedMediaReview._(scope,company,record,inspection as String?,List.unmodifiable(out));
 }
}

class OriginalPublicationCoordinator {''')
 return once(s,' Future<OriginalPublicationReview> confirmedReview(String id)async{',''' Future<void> _localMediaScope(String id)async{
  _check();
  final rows=await db.query('inspections',columns:['id','company_id'],where:'id=?',whereArgs:[id],limit:1);
  if(rows.length!=1||rows.single['company_id']!=localCompanyId)_fail('scope_mismatch');
  _check();
 }
 Future<OriginalSharedMediaReview> sharedMedia(String record)async{
  await _localMediaScope(record);
  final r=await transport.listPublicationMedia(companyId,record);
  _check();
  return OriginalSharedMediaReview.parse(scope,companyId,record,r);
 }
 Future<void> revokeMedia(OriginalSharedMediaReview review,OriginalSharedMediaItem item,{required bool confirmed})async{
  if(!confirmed||review.scope!=scope||review.companyId!=companyId||review.inspectionId==null||!review.items.contains(item))_fail('publication_confirmation_required');
  await _localMediaScope(review.recordId);
  // No upload, fresh sync, version check or local publication receipt needed
  // for withdrawal. The server independently rechecks the exact scope.
  await transport.sharePublicationMedia(companyId,review.inspectionId!,review.recordId,item.kind,item.assetId,share:false);
  _check();
 }
 Future<OriginalPublicationReview> confirmedReview(String id)async{''')

def manage_transport(s):
 s=once(s,'  Future<void> sharePublicationMedia(String companyId,String inspectionId,String recordId,String kind,String assetId)async{','''  Future<Map<String,dynamic>> listPublicationMedia(String companyId,String recordId)async{
    if(expectedCompany!=companyId||!_uuid.hasMatch(companyId)||!RegExp(r'^[A-Za-z0-9_-]{1,120}$').hasMatch(recordId))_bad('invalid_scope');
    await verifyEpoch();
    return _request('POST','/api/v1/companies/$companyId/sync/publication-media',
      query:{'epoch':expectedEpoch},body:jsonEncode({'action':'list','recordId':recordId}));
  }
  Future<void> sharePublicationMedia(String companyId,String inspectionId,String recordId,String kind,String assetId,{bool share=true})async{''')
 s=once(s,"{'action':'share','inspectionId':inspectionId","{'action':share?'share':'unshare','inspectionId':inspectionId")
 return once(s,"if(r['shared']!=true||r['changed'] is! bool)","if(r['shared']!=share||r['changed'] is! bool)")

def manage_entry(s):
 return once(s,' static Future<void> shareClientPhoto',''' static Future<OriginalSharedMediaReview> clientSharedMedia(Database db,String company,String record){
  if(!neonOriginalWebPublicationMedia)throw const CentralSyncException('publication_disabled');
  return _publication(db,company,(c)=>c.sharedMedia(record));
 }
 static Future<void> revokeClientMedia(Database db,String company,OriginalSharedMediaReview review,OriginalSharedMediaItem item,{required bool confirmed}){
  if(!neonOriginalWebPublicationMedia)throw const CentralSyncException('publication_disabled');
  return _publication(db,company,(c)=>c.revokeMedia(review,item,confirmed:confirmed));
 }
 static Future<void> shareClientPhoto''')

def manage_report(s):
 s=once(s,"import '../neon_pilot/neon_sync_transport_v1.dart';","import '../neon_pilot/neon_sync_transport_v1.dart';\nimport '../neon_pilot/neon_original_publication_v1.dart';")
 s=once(s,'  Future<void> _shareClientPdf(BuildContext preview,Uint8List bytes) async{','''  Future<void> _manageClientMedia() async {
    if(!neonOriginalWebPublicationMedia||reportCompanyId.isEmpty||_publicationBusy)return;
    setState(()=>_publicationBusy=true);
    try{
      final db=await AppDatabase.instance.database;
      final company=reportCompanyId,record=widget.inspectionId;
      while(mounted&&reportCompanyId==company&&widget.inspectionId==record){
        final review=await NeonOriginalInspectionInsert.clientSharedMedia(db,company,record);
        if(!mounted||reportCompanyId!=company||widget.inspectionId!=record)return;
        final choice=await showDialog<OriginalSharedMediaItem>(context:context,builder:(c)=>SimpleDialog(
          title:const Text('Arquivos compartilhados com o cliente'),
          children:[
            if(review.items.isEmpty)Padding(padding:const EdgeInsets.all(20),child:Text(review.inspectionId==null?'Esta vistoria ainda não foi publicada.':'Nenhum arquivo está compartilhado.')),
            for(final item in review.items)SimpleDialogOption(
              onPressed:()=>Navigator.pop(c,item),
              child:SizedBox(width:360,child:Row(children:[Icon(item.kind=='pdf'?Icons.picture_as_pdf_outlined:Icons.photo_outlined),const SizedBox(width:10),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text('Retirar ${item.label}'),Text('${(item.size/1024).toStringAsFixed(1)} KB • ${item.sharedAt.toUtc().subtract(const Duration(hours:3)).toIso8601String().substring(0,16).replaceFirst("T"," ")} UTC-3',style:Theme.of(c).textTheme.bodySmall),
                ]))]))),
            SimpleDialogOption(onPressed:()=>Navigator.pop(c),child:const Text('Fechar')),
          ]));
        if(choice==null||!mounted||reportCompanyId!=company||widget.inspectionId!=record)return;
        final confirmed=await showDialog<bool>(context:context,barrierDismissible:false,builder:(c)=>AlertDialog(
          title:const Text('Retirar arquivo do Painel do Cliente?'),
          content:Text('${choice.label} deixará de estar disponível para esta empresa no painel. O arquivo original será preservado. Cópias já baixadas pelo cliente não podem ser removidas.'),
          actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cancelar')),
            FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Confirmar retirada'))]));
        if(!mounted||reportCompanyId!=company||widget.inspectionId!=record)return;
        if(confirmed!=true)continue;
        await NeonOriginalInspectionInsert.revokeClientMedia(db,company,review,choice,confirmed:true);
        if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Acesso ao arquivo retirado do Painel do Cliente.')));
      }
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Não foi possível consultar ou retirar o acesso. Confira a conexão e tente novamente.')));
    }finally{if(mounted)setState(()=>_publicationBusy=false);}
  }
  Future<void> _shareClientPdf(BuildContext preview,Uint8List bytes) async{''')
 return once(s,"          const SizedBox(height: 10),\n          OutlinedButton.icon(\n            onPressed: _reportBusy ? null : _sendReportByEmail,","""          if (neonOriginalWebPublicationMedia && reportCompanyId.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _reportBusy||_publicationBusy?null:_manageClientMedia,
              icon:const Icon(Icons.manage_search),
              label:const Text('Gerenciar arquivos compartilhados'),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _reportBusy ? null : _sendReportByEmail,""")


def replace_pdf_coordinator(s):
 return once(s,' Future<OriginalPublicationReview> confirmedReview(String id)async{',''' Future<void> replacePdf(String record,String newAsset,OriginalSharedMediaReview previous,OriginalSharedMediaItem item,{required String expectedReceipt})async{
  if(previous.scope!=scope||previous.companyId!=companyId||previous.recordId!=record||previous.inspectionId!=expectedReceipt||
    !previous.items.contains(item)||item.kind!='pdf'||!_uuid.hasMatch(newAsset)||newAsset==item.assetId)_fail('publication_confirmation_required');
  final fresh=await confirmedReview(record);
  if(fresh.receiptId!=expectedReceipt)_fail('publication_review_changed');
  _check();
  await transport.replacePublicationPdf(companyId,expectedReceipt,record,newAsset,item.assetId);
  _check();
 }
 Future<OriginalPublicationReview> confirmedReview(String id)async{''')

def replace_pdf_transport(s):
 return once(s,'  Future<void> sharePublicationMedia(String companyId,String inspectionId,String recordId,String kind,String assetId,{bool share=true})async{','''  Future<void> replacePublicationPdf(String companyId,String inspectionId,String recordId,String assetId,String previousAssetId)async{
    if(expectedCompany!=companyId||!_uuid.hasMatch(companyId)||!_uuid.hasMatch(inspectionId)||!_uuid.hasMatch(assetId)||!_uuid.hasMatch(previousAssetId)||assetId==previousAssetId||
      !RegExp(r'^[A-Za-z0-9_-]{1,120}$').hasMatch(recordId))_bad('invalid_scope');
    await verifyEpoch();
    final r=await _request('POST','/api/v1/companies/$companyId/sync/publication-media',
      query:{'epoch':expectedEpoch},body:jsonEncode({'action':'replace','inspectionId':inspectionId,'recordId':recordId,'kind':'pdf','assetId':assetId,'previousAssetId':previousAssetId}));
    if(r['shared']!=true||r['changed'] is! bool)_bad('invalid_response');
  }
  Future<void> sharePublicationMedia(String companyId,String inspectionId,String recordId,String kind,String assetId,{bool share=true})async{''')

def replace_pdf_entry(s):
 s=once(s,'static Future<void> shareClientPdf(Database db,String company,String record,Uint8List bytes)async{',
         'static Future<void> shareClientPdf(Database db,String company,String record,Uint8List bytes,{OriginalSharedMediaReview? replacementReview,OriginalSharedMediaItem? replacementItem})async{')
 s=once(s,'   final item=NeonMediaItem.inspectionPdf(companyId:c.companyId,recordId:record,assetId:asset,bytes:bytes);','''   if((replacementReview==null)!=(replacementItem==null))throw const CentralSyncException('publication_confirmation_required');
   if(replacementReview!=null&&replacementItem!=null){
    if(replacementReview.scope!=c.scope||replacementReview.companyId!=c.companyId||replacementReview.recordId!=record||
      replacementReview.inspectionId!=review.receiptId||replacementItem.kind!='pdf'||!replacementReview.items.contains(replacementItem))throw const CentralSyncException('publication_confirmation_required');
    if(replacementItem.assetId==asset)throw const CentralSyncException('already_shared_pdf');
   }
   final item=NeonMediaItem.inspectionPdf(companyId:c.companyId,recordId:record,assetId:asset,bytes:bytes);''')
 return once(s,"   await c.shareMedia(record,'pdf',asset,expectedReceipt:review.receiptId!);",'''   if(replacementReview!=null&&replacementItem!=null){
    await c.replacePdf(record,asset,replacementReview,replacementItem,expectedReceipt:review.receiptId!);
   }else{
    await c.shareMedia(record,'pdf',asset,expectedReceipt:review.receiptId!);
   }''')

def replace_pdf_report(s):
 s=once(s,"'media_not_ready'=>'A fotografia ainda não foi confirmada na Central.',",''' 'media_not_ready'=>'O arquivo ou o vínculo anterior ainda não foi confirmado na Central. Confira os arquivos compartilhados e tente novamente.',
      'already_shared_pdf'=>'Este mesmo PDF já está compartilhado. Não é necessário substituí-lo.',
      'media_share_limit'=>'Esta vistoria já tem 100 arquivos compartilhados. Retire um vínculo ou use a opção de substituir um PDF.',
      'publication_confirmation_required'=>'Confira novamente o arquivo anterior antes de substituí-lo.', ''')
 s=once(s,"      final confirmed=await showDialog<bool>(context:preview,barrierDismissible:false,builder:(c)=>AlertDialog(\n        title:const Text('Compartilhar este PDF com o cliente?'),",'''      final db=await AppDatabase.instance.database;
      final company=reportCompanyId,record=widget.inspectionId;
      final review=await NeonOriginalInspectionInsert.clientSharedMedia(db,company,record);
      if(!mounted||!preview.mounted||reportCompanyId!=company||widget.inspectionId!=record)return;
      final pdfs=review.items.where((item)=>item.kind=='pdf').toList(growable:false);
      OriginalSharedMediaItem? previous;
      if(pdfs.isNotEmpty){
        final selected=await showDialog<String>(context:preview,builder:(c)=>SimpleDialog(
          title:const Text('Como compartilhar este PDF?'),
          children:[
            SimpleDialogOption(onPressed:()=>Navigator.pop(c,'new'),child:const Text('Compartilhar como novo arquivo')),
            for(final item in pdfs)SimpleDialogOption(
              onPressed:()=>Navigator.pop(c,item.assetId),
              child:Text('Substituir ${item.label} — ${item.sharedAt.toUtc().subtract(const Duration(hours:3)).toIso8601String().substring(0,16).replaceFirst("T"," ")} UTC-3')),
            SimpleDialogOption(onPressed:()=>Navigator.pop(c),child:const Text('Cancelar')),
          ]));
        if(selected==null||!mounted||!preview.mounted||reportCompanyId!=company||widget.inspectionId!=record)return;
        if(selected!='new')previous=pdfs.firstWhere((item)=>item.assetId==selected);
      }
      final confirmed=await showDialog<bool>(context:preview,barrierDismissible:false,builder:(c)=>AlertDialog(
        title:Text(previous==null?'Compartilhar este PDF com o cliente?':'Substituir o PDF compartilhado?'),''')
 s=once(s,"        content:const Text('O arquivo mostrado nesta pré-visualização, incluindo as informações e assinaturas contidas no relatório, ficará disponível aos usuários autorizados desta empresa.'),",'''        content:Text(previous==null?'O arquivo mostrado nesta pré-visualização, incluindo as informações e assinaturas contidas no relatório, ficará disponível aos usuários autorizados desta empresa.':
          'Somente ${previous!.label} será retirado do painel quando o novo PDF estiver confirmado. O arquivo original será preservado, mas cópias já baixadas não podem ser removidas.'),''')
 return once(s,"      if(confirmed!=true||!mounted||!preview.mounted)return;\n      await NeonOriginalInspectionInsert.shareClientPdf(await AppDatabase.instance.database,reportCompanyId,widget.inspectionId,bytes);\n      if(preview.mounted)ScaffoldMessenger.of(preview).showSnackBar(const SnackBar(content:Text('PDF compartilhado no Painel do Cliente.')));",'''      if(confirmed!=true||!mounted||!preview.mounted||reportCompanyId!=company||widget.inspectionId!=record)return;
      await NeonOriginalInspectionInsert.shareClientPdf(db,company,record,bytes,replacementReview:previous==null?null:review,replacementItem:previous);
      if(preview.mounted)ScaffoldMessenger.of(preview).showSnackBar(SnackBar(content:Text(previous==null?'PDF compartilhado no Painel do Cliente.':'PDF substituído no Painel do Cliente.')));''')


def main(root):
 for name,fn,replace in zip(BASE,[manage_coordinator,manage_transport,manage_entry,manage_report],[replace_pdf_coordinator,replace_pdf_transport,replace_pdf_entry,replace_pdf_report]):
  p=root/name;raw=p.read_bytes()
  if hashlib.sha256(raw).hexdigest()!=BASE[name]:raise ValueError('Source checkpoint mismatch: '+name)
  out=replace(fn(raw.decode().replace('\r\n','\n')))
  if b'\r\n' in raw:out=out.replace('\n','\r\n')
  p.write_bytes(out.encode())
 print('WEB_PUBLICATION_MANAGEMENT_CHECKPOINT_OK')
if __name__=='__main__':
 ap=argparse.ArgumentParser();ap.add_argument('root',type=Path);main(ap.parse_args().root)
