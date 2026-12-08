// Explicit QA entrypoint for the assembled Auditar SST app. No legacy DB,
// SyncCoordinator, Apps Script, automatic import, or offline grant activation.
import 'package:flutter/material.dart';
import 'neon_device_auth_v1.dart';
import 'neon_login_pilot_v1.dart';

const neonPilotEnabled=bool.fromEnvironment('SST_NEON_PILOT',defaultValue:false);
const _origin=String.fromEnvironment('SST_NEON_ORIGIN');
const _epoch=String.fromEnvironment('SST_NEON_EPOCH');

Widget neonPilotApp({String origin=_origin,String epoch=_epoch,NeonDeviceAuth? auth}){
  Widget screen;
  try{
    final instance=auth??NeonDeviceAuth(origin:Uri.parse(origin),epoch:epoch);
    screen=NeonLoginPilot(auth:instance);
  }catch(_){
    screen=const Scaffold(body:Center(child:Text('Central de homologação não configurada. Nenhuma conexão iniciada.')));
  }
  return MaterialApp(debugShowCheckedModeBanner:false,title:'Auditar SST — Homologação',
    theme:ThemeData(useMaterial3:true,colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xFF15384F))),
    home:screen);
}
