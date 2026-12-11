// Foreground scheduling only: never persists tokens, acknowledges records,
 // schedules background work or changes the original SQLite queue.
class NeonForegroundSyncGate {
 final DateTime Function() now;
 NeonForegroundSyncGate({DateTime Function()? now}):now=now??DateTime.now;
 Object? _session;
 bool _running=false,_disposed=false;
 int _failures=0;
 DateTime? _retryAfter;
 bool get running=>_running;
 void dispose(){_disposed=true;_session=null;_retryAfter=null;}
 Future<void> run({required Object session,required bool Function() current,
  required Future<bool> Function() online,required Future<void> Function() sync,
  bool reconnect=false})async{
  if(_disposed||_running||!current())return;
  if(!identical(_session,session)){
   _session=session;_failures=0;_retryAfter=null;
  }
  if(!reconnect&&_retryAfter!=null&&now().isBefore(_retryAfter!))return;
  _running=true;
  try{
   // Lock also covers asynchronous connectivity checks and opening SQLite.
   if(!await online()||_disposed||!current())return;
   await sync();
   if(!_disposed&&current()){_failures=0;_retryAfter=null;}
  }catch(_){
   if(!_disposed&&current()){
    _failures=_failures<4?_failures+1:4;
    _retryAfter=now().add(Duration(seconds:5*(1<<(_failures-1))));
   }
   // Original persisted operation is untouched, even after lost response.
  }finally{_running=false;}
 }
}
