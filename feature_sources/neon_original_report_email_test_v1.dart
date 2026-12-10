import 'dart:convert';
import 'dart:typed_data';
import 'neon_device_auth_v1.dart';
import 'neon_sync_transport_v1.dart';

void check(bool v,String why){if(!v)throw StateError(why);}
Future<void> fails(Future<void> Function() f,String code)async{
 try{await f();}on CentralSyncException catch(e){check(e.code==code,'wrong error: '+e.code);return;}
 throw StateError('expected '+code);
}
Future<void> main()async{
 const c='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',epoch='sst-homologacao-20261207';
 final jwt='qa.'+base64Url.encode(utf8.encode(jsonEncode({'sub':'qa1','exp':DateTime.now().millisecondsSinceEpoch~/1000+3600}))).replaceAll('=','')+'.qa';
 final profile=CentralResponse(200,jsonEncode({'ok':true,'protocol':'sst-sync-v1','epoch':epoch,'token':jwt,'profile':{'ok':true,'account':'qa1','name':'QA','role':'tecnico','companies':[{'id':c,'legacyId':'legacy-a','role':'technician','name':'QA'}],'requiresCompanyAssignment':false}}));
 final bytes=Uint8List.fromList(utf8.encode('%PDF-1.7\n'+List.filled(100,'x').join()));
 final ids=<String>[];
 var status=200;
 NeonDeviceAuth session()=>NeonDeviceAuth(origin:Uri.parse('https://central.example'),epoch:epoch,sender:(_,__,___,____)async=>profile,aiSender:(method,uri,bearer,body)async{
   check(uri.origin=='https://central.example'&&uri.path=='/api/v1/companies/'+c+'/reports/email'&&method=='POST'&&bearer==jwt,'route/auth');
   final d=jsonDecode(body!) as Map;
   check(d['companyId']==c&&d['to']=='qa@example.com'&&d['cc']==''&&d['pdfBase64']==base64Encode(bytes),'scoped payload');
   check(!d.containsKey('syncKey')&&!d.containsKey('authToken'),'no legacy credentials');
   ids.add(d['requestId'] as String);
   return CentralResponse(status,jsonEncode({'ok':true,'message':'QA accepted'}));
 });
 Future<Map<String,dynamic>> send(NeonDeviceAuth a,{String company='legacy-a',String to='QA@EXAMPLE.COM'})=>a.originalReportEmail(company,inspectionId:'qa-inspection',to:to,cc:'qa@example.com',fileName:'qa.pdf',bytes:bytes);
 final a=session();
 await fails(()async{await send(a);},'authentication_required');
 await a.login('qa@example.com','password');
 await fails(()async{await send(a,company:'other');},'forbidden');
 await fails(()async{await send(a,to:'bad');},'invalid_request');
 check(ids.isEmpty,'no unauthorized send');
 check((await send(a))['ok']==true,'accepted');
 final b=session();await b.login('qa@example.com','password');
 await send(b,company:c);
 check(ids.length==2&&ids[0]==ids[1]&&ids[0].startsWith('report-'),'same dispatch after restart');
 status=503;await fails(()async{await send(b);},'email_unconfirmed_check_history');
 check(ids.length==3&&ids[2]==ids[0],'no automatic retry and same ID');
 print('ORIGINAL_REPORT_EMAIL_CLIENT_OK');
}
