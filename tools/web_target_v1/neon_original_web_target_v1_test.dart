import 'package:flutter_test/flutter_test.dart';
import '../lib/neon_pilot/neon_original_session_v1.dart';
import '../lib/neon_pilot/neon_sync_transport_v1.dart';

// Run once per target: default (production) and
// --dart-define=SST_NEON_WEB_TARGET=homologacao.
void main(){
 bool allowed({bool qa=false,bool prod=true,bool web=true,required String origin,required String epoch})=>
   originalCentralConfigAllowed(qa:qa,production:prod,web:web,origin:origin,epoch:epoch);
 final homologation=neonWebTarget=='homologacao';
 test('production-mode Web build accepts only its pinned Fly target',(){
  expect(neonWebTargetValid,isTrue);
  expect(neonWebProductionOrigin,homologation?'https://auditar-sst-qa.fly.dev':'https://auditar-sst-prod.fly.dev');
  expect(neonWebProductionEpoch,homologation?'sst-homologacao-fly-20261223':'sst-producao-limpa-20261222');
  expect(allowed(origin:neonWebProductionOrigin,epoch:neonWebProductionEpoch),isTrue);
  expect(allowed(origin:neonWebRealProductionOrigin,epoch:neonWebRealProductionEpoch),!homologation);
  expect(allowed(origin:neonWebHomologationOrigin,epoch:neonWebHomologationEpoch),homologation);
  expect(allowed(origin:neonWebRealProductionOrigin,epoch:neonWebHomologationEpoch),isFalse);
  expect(allowed(origin:neonWebHomologationOrigin,epoch:neonWebRealProductionEpoch),isFalse);
  expect(allowed(web:false,origin:neonWebProductionOrigin,epoch:neonWebProductionEpoch),isFalse);
 });
 test('QA mode never reaches either pinned Fly target',(){
  for(final pair in [[neonWebRealProductionOrigin,neonWebRealProductionEpoch],[neonWebHomologationOrigin,neonWebHomologationEpoch]]){
   expect(allowed(qa:true,prod:false,origin:pair[0],epoch:'sst-qa-other-20261223'),isFalse);
   expect(allowed(qa:true,prod:false,origin:'https://auditar-sst-web.vercel.app',epoch:pair[1]),isFalse);
  }
  expect(allowed(qa:true,prod:false,origin:'https://auditar-sst-web.vercel.app',epoch:'sst-homologacao-20261208-v1'),!homologation);
 });
 test('Web batches freeze only the pinned target epoch',(){
  const id='00000000-0000-4000-8000-000000000001';
  CentralBatch batch(String epoch)=>CentralBatch(companyId:id,epoch:epoch,operationId:id,deviceId:'test-device',platform:'web',changes:[
   {'table':'inspections','id':'synthetic','companyId':id,'deleted':false,'baseServerVersion':0,'localVersion':1,'payload':{'companyId':id}},
  ]);
  if(neonOriginalWebProduction){
   expect(batch(neonWebProductionEpoch).epoch,neonWebProductionEpoch);
   expect(()=>batch(homologation?neonWebRealProductionEpoch:neonWebHomologationEpoch),throwsA(isA<CentralSyncException>()));
  }
 });
}
