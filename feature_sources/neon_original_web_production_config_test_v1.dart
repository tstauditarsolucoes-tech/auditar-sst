import 'package:flutter_test/flutter_test.dart';
import '../lib/neon_pilot/neon_original_session_v1.dart';
import '../lib/neon_pilot/neon_sync_transport_v1.dart';

void main(){
 test('production is explicit Web only and pinned to one origin and clean epoch',(){
  bool allowed({bool qa=false,bool prod=true,bool web=true,String origin=neonWebProductionOrigin,String epoch=neonWebProductionEpoch})
    =>originalCentralConfigAllowed(qa:qa,production:prod,web:web,origin:origin,epoch:epoch);
  expect(allowed(),isTrue);
  expect(allowed(qa:true),isFalse);
  expect(allowed(web:false),isFalse);
  expect(allowed(origin:'https://auditar-sst-web.vercel.app'),isFalse);
  expect(allowed(origin:'https://auditar-sst-prod.fly.dev/cliente'),isFalse);
  expect(allowed(epoch:'sst-homologacao-20261208-v1'),isFalse);
  expect(allowed(qa:true,prod:false),isFalse);
  expect(allowed(qa:true,prod:false,origin:'https://auditar-sst-web.vercel.app',epoch:'sst-homologacao-20261208-v1'),isTrue);
  expect(allowed(prod:false),isFalse);
 });
 test('only the explicitly compiled Web mode can freeze a production batch',(){
  const id='00000000-0000-4000-8000-000000000001';
  CentralBatch batch(String epoch)=>CentralBatch(companyId:id,epoch:epoch,operationId:id,deviceId:'test-device',platform:'web',changes:[
   {'table':'inspections','id':'synthetic','companyId':id,'deleted':false,'baseServerVersion':0,'localVersion':1,'payload':{'companyId':id}},
  ]);
  if(neonOriginalWebProduction){
   expect(batch(neonWebProductionEpoch).epoch,neonWebProductionEpoch);
   expect(()=>batch('sst-homologacao-20261208-v1'),throwsA(isA<CentralSyncException>()));
  }else{
   expect(()=>batch(neonWebProductionEpoch),throwsA(isA<CentralSyncException>()));
   expect(batch('sst-homologacao-20261208-v1').epoch,'sst-homologacao-20261208-v1');
  }
 });
}
