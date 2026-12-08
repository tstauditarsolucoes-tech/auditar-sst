import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';
import 'neon_media_queue_v1.dart';

const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
const asset='bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
const epoch='sst-homologacao-20261207';
void check(bool b,String m){if(!b)throw StateError(m);}
Future<void> fails(Future<void> Function() f,String code)async{
 try{await f();}on CentralSyncException catch(e){check(e.code==code,'expected $code got ${e.code}');return;}
 throw StateError('expected $code');
}
Future<void> main()async{
 sqfliteFfiInit();
 final dir=await Directory.systemTemp.createTemp('sst-media-qa-');
 final path='${dir.path}/media.sqlite';
 var account='qa1',revoked=false,mode='offline',calls=0;
 final auth=NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,
  sender:(method,uri,bearer,body)async{
   if(revoked)return const CentralResponse(403,'');
   final token='qa.${base64Url.encode(utf8.encode(jsonEncode({'sub':account,'exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')}.qa';
   return CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':token,
    'profile':{'ok':true,'account':account,'name':'QA','role':'tecnico','requiresCompanyAssignment':false,
     'companies':[{'id':company,'name':'QA','role':'technician'}]}}));
  });
 final bytes=Uint8List.fromList(utf8.encode('%PDF-1.7 QA'));
 var db=await databaseFactoryFfi.openDatabase(path);
 Future<NeonMediaQueue> attach()=>NeonMediaQueue.attach(db:db,auth:auth,companyId:company,
  sender:(origin,token,item)async{
   calls++;check(origin.host=='central.example','trusted host');
   check(item.assetId==asset&&item.bytes.length==bytes.length,'stable asset');
   if(mode=='offline')throw StateError('offline');
   final meta=Map<String,Object>.of(item.metadata);
   if(mode=='bad_ack')meta['sha256']='bad';
   if(mode=='logout')auth.logout();
   return CentralResponse(200,jsonEncode({'ok':true,'asset':meta}));
  });
 await auth.login('qa@example.com','password');
 var q=await attach();
 Future<void> add(Uint8List data)=>q.enqueue(recordId:'inspection-1',assetId:asset,
  kind:'pdf',mime:'application/pdf',bytes:data);
 try{
  await fails(()async{await attach();},'media_already_attached');
  await add(bytes);await add(bytes);
  check(await q.pendingCount()==1,'idempotent enqueue');
  await fails(()=>add(Uint8List.fromList(utf8.encode('%PDF-1.7 changed'))),'asset_conflict');
  await fails(()=>add(Uint8List.fromList([1,2,3])),'invalid_media');
  await fails(()async{await q.sendOnce();},'connection_unavailable');
  check(await q.pendingCount()==1,'offline preserves bytes');
  await q.close();await db.close();
  db=await databaseFactoryFfi.openDatabase(path);
  account='qa2';await auth.login('qa@example.com','password');
  await fails(()async{await attach();},'scope_mismatch');
  account='qa1';await auth.login('qa@example.com','password');
  q=await attach();
  check(await q.pendingCount()==1,'reopen restores pending');
  mode='bad_ack';await fails(()async{await q.sendOnce();},'invalid_media_ack');
  check(await q.pendingCount()==1,'bad ack preserves file');
  mode='logout';await fails(()async{await q.sendOnce();},'authentication_required');
  await q.close();await auth.login('qa@example.com','password');q=await attach();
  revoked=true;final before=calls;
  await fails(()async{await q.sendOnce();},'forbidden');
  check(calls==before,'revoked before upload');
  await q.close();revoked=false;await auth.login('qa@example.com','password');q=await attach();
  mode='ok';check(await q.sendOnce(),'confirmed');
  check(await q.pendingCount()==0,'queue acknowledged');
  final row=(await db.query('neon_media_queue_v1')).single;
  check(row['state']=='confirmed'&&row['data']==null,'receipt retained, queued copy released');
  await add(bytes);check(await q.pendingCount()==0,'confirmed retry does not resend');
 }finally{await q.close();await db.close();auth.logout();await dir.delete(recursive:true);}
 print('NEON_MEDIA_QUEUE_TEST_OK');
}
