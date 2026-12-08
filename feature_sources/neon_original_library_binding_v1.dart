// Explicit binding after both the original local login and Neon session
// have verified the same legacy user ID. Never creates another local user.
import 'dart:convert';
import '../services/auth_service.dart';
import '../services/offline_knowledge_cloud_service.dart';
import 'neon_device_auth_v1.dart';

class NeonOriginalLibraryBinding {
  NeonOriginalLibraryBinding._();
  static void bind(NeonDeviceAuth auth) {
    final user=AuthService.currentUser;
    if(!AuthService.isSignedIn||user==null||
       auth.profile?.matchesLegacyUser(user.id)!=true||
       !const ['admin','tecnico'].contains(user.role.toLowerCase())) {
      throw StateError('Identidade da biblioteca não corresponde ao usuário original.');
    }
    final originalId=user.id;
    final profile=auth.profile!;
    final scope=jsonEncode([auth.origin.origin,auth.epoch,profile.account]);
    OfflineKnowledgeCloudService.bindNeonRead(legacyUserId:originalId,centralScope:scope,
      read:(cursor,limit) async {
        if(!AuthService.isSignedIn||AuthService.currentUser?.id!=originalId||
            auth.profile?.matchesLegacyUser(originalId)!=true) {
          throw StateError('Sessão da biblioteca encerrada.');
        }
        return auth.knowledgeModelsForLegacyUser(originalId,cursor:cursor,limit:limit);
      });
  }
  static void unbind() => OfflineKnowledgeCloudService.unbindNeonRead();
}
