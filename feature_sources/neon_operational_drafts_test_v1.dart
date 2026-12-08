import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_operational_drafts_v1.dart';
import 'sst_risk_documents_models_v1.dart';
import 'sst_pet_nr33_models_v1.dart';
import 'sst_report_center_models_v1.dart';
import 'sst_document_signature_models_v1.dart';
import 'neon_draft_marks_v1.dart';
const c='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa',epoch='sst-homologacao-20261207';
void check(bool b,String msg){if(!b)throw StateError(msg);}
Future<void> fails(Future<void> Function() f,String code)async{try{await f();}on CentralSyncException catch(e){check(e.code==code,e.code);return;}throw StateError('expected '+code);}
Future<void> main()async{
 final token=['e30',base64Url.encode(utf8.encode(jsonEncode({'sub':'qa','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=',''),'sig'].join('.');
 final auth=NeonDeviceAuth(origin:Uri.parse('https://qa.example'),epoch:epoch,sender:(m,u,t,b)async=>CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,'profile':{'ok':true,'account':'qa','name':'QA','role':'tecnico','requiresCompanyAssignment':false,'companies':[{'id':c,'name':'QA','role':'technician'}]}})));
 await auth.login('qa@example.com','password');
 final stored=<String,String>{};
 var corrupt=false,requests=0;
 final client=NeonOperationalDrafts(auth:auth,company:c,sender:(m,u,t,b)async{
  requests++;final parts=u.pathSegments,kind=parts[5],id=parts[6],key=kind+'/'+id;
  final data=b==null?null:jsonDecode(b) as Map<String,dynamic>;
  final old=stored[key],conflict=data!=null&&old!=null&&data['snapshot']!=old&&data['baseVersion']==0;
  if(data!=null&&!conflict)stored[key]=data['snapshot'] as String;
  final raw=stored[key];
  return CentralResponse(conflict?409:200,jsonEncode({'ok':!conflict,'code':conflict?'DRAFT_CONFLICT':null,'kind':kind,'draftId':id,'revision':raw==null?0:1,'snapshot':raw,'fingerprint':raw==null?null:corrupt?'wrong':sha256.convert(utf8.encode(raw)).toString(),'status':'draft','authorizesWork':false}));
 });
 for(final kind in SstRiskDocKind.values){
  final d=SstRiskDocDraft(id:'qa-doc-1',kind:kind,companyId:c,activity:'QA');
  final r=await client.saveRisk(d,baseVersion:0);
  check(r.revision==1&&!r.conflict,'save');
  check(client.restoreRisk(kind,await client.readRisk(kind,d.id)).activity=='QA','restore');
  final conflict=await client.saveRisk(d.copyWith(activity:'changed'),baseVersion:0);
  check(conflict.conflict,'conflict');
  await fails(()async{client.restoreRisk(kind,conflict);},'draft_requires_review');
 }
 final pet=SstPetDraft(id:'qa-pet-1',companyId:c,userId:'qa',values:{'activity':'QA'});
 final r=await client.savePet(pet,baseVersion:0);
 check(client.restorePet(r).value('activity')=='QA','PET restore');
 await fails(()async{await client.savePet(const SstPetDraft(id:'qa-pet-2',companyId:c,userId:'other'),baseVersion:0);},'scope_mismatch');
 final local=<String,String>{};
 final store=SstHandwrittenSignatureStore(read:(k)async=>local[k]??'',write:(k,v)async{local[k]=v;});
 final d=SstRiskDocDraft(id:'qa-doc-1',kind:SstRiskDocKind.apr,companyId:c,activity:'QA');
 final saved=await client.readRisk(d.kind,d.id);
 await store.save(user:'qa',company:c,kind:'risk_apr',id:d.id,allowedRoles:{'author'},mark:SstHandwrittenMark(roleCode:'author',roleLabel:'Ciência',declaredName:'QA',declaredFunction:'TST',signedAt:'2026-12-07T12:00:00Z',documentSnapshot:sstDocumentFingerprint(d.toJson()),pngBase64:'iVBORw0KGgoAAAANSUhEUgAAAGQAAAAtCAIAAADX11mnAAABmklEQVR4nO2awRKCMAxErf//z3hwZJxCt9kkW8TJO3hwsAnPDVORtm3bo7DxvLqBO1GyCEoWQckiKFkEJYugZBHcXlZrbX9VkyNr73VN013dZb5afAd/7HLBr4KRGmlpyRiqv2SwvrR0VNaoOVHTrbXpyjpfIVm4rfSmTxfcPkhLv8kcQ13To0B9l1vgyy+r62bvNb1pEKjjm7mlO5yycB9ZTVsCJSp9Ss4YTr9kB/ZA4dKJvjyyRgPY8f0+1bEjUPjILF+0LKqww5c7UKC0vTomOobUOUy3GsFAZX1wBCfLOIDgGGoT6wgUqB4PFyHLYer0yG6d9ECBdYK+rLKCZUa+RIECRE7Eec1ynMzRlzRQuLRvHZMs9wB24A9KA5Xiay4rdxNs2ZSJiPuixzB+Vt0K0kDh0qyviaysAezYBa1/0iLiC8lS3/C86pkUty9iDP/peRufr6Es0QD+Dg5fQ1krr7tXwfqajOFVl+FlgBvTR+bXrD829cYeiNv/fZ+CMRAli6BkEZQsgpJFULIIShZBySIoWQQli+AFeGQCTZnCS3cAAAAASUVORK5CYII='));
 final marks=NeonDraftMarks(client:client,store:store);
 check((await marks.forRisk(d,saved)).length==1,'matching local mark');
 check((await marks.forRisk(d.copyWith(activity:'changed'),saved)).isEmpty,'changed document invalidates mark');
 check((await marks.forRisk(d,NeonDraftRevision(saved.revision+1,saved.snapshot,saved.fingerprint,false))).isEmpty,'wrong revision rejected');
 final incident=const SstFieldDraft(kind:SstFieldReportKind.incident,companyId:c,technician:'Private name',signaturePath:'/private/signature.png',eventNarrative:'QA factual text',answers:{'incident-01':SstFieldAnswer(status:SstFieldStatus.documented,observation:'QA',photoPaths:['/private/photo.jpg'])});
 await fails(()async{await client.saveIncident('qa-inc-1',incident,baseVersion:0,reviewedForPrivacy:false);},'privacy_review_required');
 final inc=await client.saveIncident('qa-inc-1',incident,baseVersion:0,reviewedForPrivacy:true);
 check(inc.revision==1,'incident saved');
 check(!inc.snapshot!.contains('/private/')&&!inc.snapshot!.contains('Private name'),'no private paths or technician name');
 final preview=client.previewIncident('qa-inc-1',await client.readIncident('qa-inc-1'));
 check(preview.eventNarrative==incident.eventNarrative&&preview.signaturePath.isEmpty&&preview.answer('incident-01').photoPaths.isEmpty,'preview without attachments');
 check(incident.signaturePath.isNotEmpty&&incident.answer('incident-01').photoPaths.length==1,'original unchanged');
 await fails(()async{client.previewIncident('qa-inc-2',inc);},'scope_mismatch');
 final incConflict=await client.saveIncident('qa-inc-1',incident.copyWith(eventNarrative:'changed'),baseVersion:0,reviewedForPrivacy:true);
 check(incConflict.conflict,'incident conflict');
 await fails(()async{client.previewIncident('qa-inc-1',incConflict);},'draft_requires_review');
 corrupt=true;await fails(()async{await client.readPet(pet.id);},'invalid_response');
 final before=requests;auth.logout();await fails(()async{await client.readPet(pet.id);},'authentication_required');check(requests==before,'revoked session blocked');
 print('NEON_OPERATIONAL_DRAFTS_TEST_OK');
}
