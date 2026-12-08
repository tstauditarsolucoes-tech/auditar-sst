// Local handwritten marks are acknowledgement only. Never upload PNG/name,
// assert identity, authorize work, or infer validity after normalization.
import 'dart:convert';
import 'neon_operational_drafts_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'sst_document_signature_models_v1.dart';
import 'sst_risk_documents_models_v1.dart';
import 'sst_pet_nr33_models_v1.dart';

class NeonDraftMarks {
 final NeonOperationalDrafts client;
 final SstHandwrittenSignatureStore store;
 const NeonDraftMarks({required this.client,required this.store});
 Future<List<SstHandwrittenMark>> forRisk(SstRiskDocDraft draft,NeonDraftRevision confirmed) =>
  _current(draft.companyId,'risk_'+draft.kind.name,draft.id,draft.toJson(),confirmed);
 Future<List<SstHandwrittenMark>> forPet(SstPetDraft draft,NeonDraftRevision confirmed){
  if(draft.userId!=client.account)throw const CentralSyncException('scope_mismatch');
  return _current(draft.companyId,'pet_nr33',draft.id,draft.toJson(),confirmed);
 }
 Future<List<SstHandwrittenMark>> _current(String company,String kind,String id,Map<String,dynamic> fields,NeonDraftRevision confirmed)async{
  if(company!=client.company)throw const CentralSyncException('scope_mismatch');
  final raw=jsonEncode(fields),fingerprint=sstDocumentFingerprint(fields);
  if(confirmed.conflict||confirmed.revision<=0||confirmed.snapshot!=raw||confirmed.fingerprint!=fingerprint)return const [];
  // Re-read the server revision using current account authorization. A receipt
  // from another document/account or a stale server revision cannot qualify.
  final live=kind=='pet_nr33'?await client.readPet(id):await client.readRisk(
    SstRiskDocKind.values.byName(kind.substring(5)),id);
  if(live.conflict||live.revision!=confirmed.revision||live.snapshot!=raw||live.fingerprint!=fingerprint)return const [];
  final marks=await store.validForDocument(user:client.account,company:company,kind:kind,id:id,snapshot:fingerprint);
  await client.requireCurrentSession();
  return List.unmodifiable(marks);
 }
}
