import 'package:flutter/material.dart';
import '../database.dart';
import '../neon_pilot/neon_original_session_v1.dart';
import '../neon_pilot/neon_original_inspection_insert_v1.dart';
import 'neon_sync_conflict_review.dart';

class NeonOriginalConflictButton extends StatelessWidget {
 const NeonOriginalConflictButton({super.key});
 @override Widget build(BuildContext context){
  if(!neonOriginalQa||!neonOriginalSaveQa||!NeonOriginalSession.signedIn)return const SizedBox.shrink();
  return IconButton(tooltip:'Revisar conflitos de sincronização',
   icon:const Icon(Icons.sync_problem),onPressed:()=>_open(context));
 }
 Future<void> _open(BuildContext context)async{
  final auth=NeonOriginalSession.auth,profile=auth?.profile;
  if(auth==null||profile==null)return;
  final companies=profile.companies.where((c)=>c.legacyId!=null&&
   const ['technician','auditar_admin'].contains(c.role)).toList();
  if(companies.isEmpty)return;
  final selected=await showDialog<String>(context:context,builder:(dialog)=>SimpleDialog(
   title:const Text('Selecionar empresa'),
   children:[for(final c in companies)SimpleDialogOption(
    onPressed:()=>Navigator.pop(dialog,c.legacyId),child:Text(c.name))]));
  if(selected==null||!context.mounted)return;
  final company=companies.singleWhere((c)=>c.legacyId==selected);
  bool valid()=>identical(auth,NeonOriginalSession.auth)&&
   auth.profile?.account==profile.account&&
   auth.profile?.legacyUserId==profile.legacyUserId&&
   auth.profile?.companies.any((c)=>c.id==company.id&&c.legacyId==selected&&
    const ['technician','auditar_admin'].contains(c.role))==true;
  if(!valid())return;
  await showDialog<void>(context:context,builder:(_)=>NeonSyncConflictReview(
   companyName:company.name,valid:valid,
   load:()async{
    if(!valid())throw StateError('Sessão encerrada.');
    final db=await AppDatabase.instance.database;
    if(!valid())throw StateError('Sessão encerrada.');
    return NeonOriginalInspectionInsert.listConflicts(db,selected);
   },
   resolve:(row,keep)async{
    if(!valid())throw StateError('Sessão encerrada.');
    final db=await AppDatabase.instance.database;
    if(!valid())throw StateError('Sessão encerrada.');
    await NeonOriginalInspectionInsert.resolveTextConflict(db,selected,
     table:row['table_name'] as String,id:row['record_id'] as String,
     expectedLocal:row['change_json'] as String,expectedRemote:row['conflict_json'] as String,
     keepLocal:keep);
   }));
 }
}
