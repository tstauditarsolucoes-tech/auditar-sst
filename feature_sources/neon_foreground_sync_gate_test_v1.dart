import 'dart:async';
import 'neon_foreground_sync_gate_v1.dart';
void check(bool ok,String label){if(!ok)throw StateError(label);}
Future<void> main()async{
 var time=DateTime.utc(2026,12,9),calls=0,connected=false,valid=true;
 final session=Object();
 final gate=NeonForegroundSyncGate(now:()=>time);
 Future<void> attempt({bool reconnect=false,Object? identity,Future<bool> Function()? probe,
  Future<void> Function()? task})=>gate.run(session:identity??session,current:()=>valid,
   online:probe??()async=>connected,sync:task??()async{calls++;throw StateError('temporary');},
   reconnect:reconnect);
 await attempt();check(calls==0,'no network no write');
 connected=true;
 await attempt();check(calls==1,'attempt after reconnect');
 await attempt();check(calls==1,'cooldown');
 await attempt(reconnect:true);check(calls==2,'explicit reconnection bypasses cooldown');
 time=time.add(const Duration(seconds:10));
 final pending=Completer<bool>();
 final first=attempt(probe:()=>pending.future);
 check(gate.running,'lock before awaiting connectivity');
 await attempt(reconnect:true);check(calls==2,'concurrent trigger suppressed');
 pending.complete(true);await first;
 check(calls==3&&!gate.running,'lock released after failure');
 await attempt(identity:Object(),task:()async{calls++;});
 check(calls==4,'new session ignores previous cooldown');
 valid=false;
 await attempt(reconnect:true);check(calls==4,'logout skips request');
 valid=true;
 final blocked=Completer<bool>();
 final stopping=attempt(identity:Object(),probe:()=>blocked.future);
 valid=false;blocked.complete(true);await stopping;
 check(calls==4,'session switch during connectivity probe');
 valid=true;gate.dispose();
 await attempt(reconnect:true);check(calls==4,'disposed gate cannot send');
 print('NEON_FOREGROUND_SYNC_GATE_QA_OK');
}
