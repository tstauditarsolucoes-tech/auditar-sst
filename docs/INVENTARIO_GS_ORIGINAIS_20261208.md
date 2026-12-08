# Auditar SST — Inventário de paridade dos GS originais

Data: 08/12/2026. Referência para migração Android, Windows e Web, sem recriar o sistema.

17 arquivos de código/interface recebidos; 15 conteúdos distintos após normalização de espaços nas extremidades; 559 ocorrências de declarações nomeadas `function nome(...)`. A contagem é lexical, não prova de funções executáveis distintas e não inclui callbacks anônimos, arrow functions ou todas as regras de negócio.

Nenhuma função deve ser considerada migrada apenas por constar neste inventário. Conferir equivalência de entrada, saída, autorização, efeitos, dados e teste nas plataformas. CIPA, Painel do Cliente e EPI separado permanecem em pausa, não excluídos.

## Arquivos e integridade

| Arquivo | Declarações | SHA-256 |
|---|---:|---|
| WorksiteFollowupCloud.txt | 2 | `91a362d25f1fa982896198c36f90b096b90a51e429997b652d41a79eaf7528f8` |
| OperationalAgendaV1.txt | 8 | `72f450b6edc4d198f92d58e35f14384f1dde29245dae858606b6fb48712ad28c` |
| multiuser.txt | 34 | `b542253e0340a5fc839af79dcddfdf50382fd4f2f92caf292eca691f64409b12` |
| tratativas.txt | 1 | `e64b8310099705e3b17440e09ffa9888951801241cb271c6dddd0e7be7bf1b5b` |
| igmil, alertas.txt | 19 | `4b3810094021fa80a7d1c4b010373b827e464334cddc5a2fdf971d29ca86e59e` |
| ClientPortalTreatments.txt | 8 | `ff44894be26a2e6afb2ed10d1d08df6a7df6ff42e0770303a7ae538478e262e5` |
| ClientPortal.txt | 174 | `fa32ffb8d3c67f5aeb0d1408213a2be6e6db4857b97a42b7f76fb781a1d1fb41` |
| biblioteca tecnica.txt | 2 | `ca5616c6d97b00b2287ece563390c601f273b8d0a67372d5afd4d8f19cffab00` |
| clientPortalmanager.txt | 30 | `47f17fc00a128b1154b1fc8d10e48734606202d77b486e30a797578777fb7a2f` |
| GrupoEmpresariais.txt | 66 | `4351ddbf46ada22d44ff3aa4dff63c59c08309d0657c85a01470b76f727a95aa` |
| ClientPortalBackend.txt | 82 | `4716b2894d38b42236e7e91152ed8e03b8245ea570c34c6e6ba55c7256fd9f64` |
| gs central.txt | 93 | `03b4dd0a95c3fe4239f80e898fc4386a5454d7d023329a315d753ae8a19b540f` |
| Votacao.txt | 2 | `97ec9119da01b3b936d285a9af50ba2747b2527d3cc9cb468a8e45c6352ef3f5` |
| Index.txt | 21 | `eea11218611a134bf26df9b80ddb9b9e8ddd53e3692b670bdd222e9396d798cf` |
| EpiSync.txt | 17 | `8fe38ac0d4d3fdca02a6c40f8cec268c3e753b70940914caf9f9272d40923c81` |

Duplicatas normalizadas: WorksiteFollowupCloud.gs → WorksiteFollowupCloud.txt; ClientPortalTreatments.gs → ClientPortalTreatments.txt.

## Contrato da IA atual (gs central.txt)

16 modos aceitos por runAiAssistant_:

- [ ] `checklist_photo`
- [ ] `safety_observation_photo`
- [ ] `report_conclusion`
- [ ] `report_review_chat`
- [ ] `report_template_import`
- [ ] `company_priorities`
- [ ] `training_management`
- [ ] `training_document_import`
- [ ] `employee_pdf_import`
- [ ] `medical_pdf_import`
- [ ] `pgr_extract`
- [ ] `pgr_question`
- [ ] `checklist_builder`
- [ ] `dds_suggestions`
- [ ] `dds_generate`
- [ ] `prevention_suggestions`

## Rotas identificadas na Central

- [ ] `agenda_tecnicos_v1`
- [ ] `ai_assistant`
- [ ] `audit_list`
- [ ] `cipa_close`
- [ ] `cipa_participation`
- [ ] `cipa_publish`
- [ ] `client_treatment_v2`
- [ ] `company_groups_sync_v1`
- [ ] `device_sync_pull`
- [ ] `device_sync_push`
- [ ] `drive_connect`
- [ ] `drive_upload`
- [ ] `epi_sync_merge`
- [ ] `media_download`
- [ ] `media_lookup`
- [ ] `media_manifest`
- [ ] `media_upload`
- [ ] `offline_knowledge_sync_v1`
- [ ] `pgr_upload`
- [ ] `report_email_send`
- [ ] `sync`
- [ ] `technician_supervision_v1`
- [ ] `test_notifications`
- [ ] `worksite_followup_sync_v1`

## Rotas delegadas de autenticação (multiuser.txt)

Além das 24 ações tratadas diretamente em `doPost`, `handleAuthAction_` recebe sete ações adicionais. Total: 31 ações de entrada identificadas, sem contar métodos HTML via `google.script.run`.

- [ ] `auth_status`
- [ ] `auth_bootstrap_admin`
- [ ] `auth_login`
- [ ] `auth_session`
- [ ] `auth_logout`
- [ ] `auth_users_list`
- [ ] `auth_user_save`

A migração deve preservar o comportamento e as permissões dos usuários, substituindo os mecanismos de autenticação antigos por autenticação central segura; não copiar a chave compartilhada para clientes nem reativar bootstrap público. A presença de uma rota correspondente não comprova paridade. O roteador de notificações atual configura preferências, mas explicitamente não envia e-mails nem executa tarefas agendadas. Validar envio de relatório individual, alertas e relatórios semanais/mensais antes de retirar o Apps Script. Não alterar produção nesta auditoria.

## Checklist por declaração

### WorksiteFollowupCloud.txt (2)

- [ ] `worksiteFollowupCloudV1_` — linha 2
- [ ] `worksiteValidatePayloadV1_` — linha 31

### OperationalAgendaV1.txt (8)

- [ ] `agendaV1Clean_` — linha 16
- [ ] `agendaV1Date_` — linha 20
- [ ] `agendaV1Existing_` — linha 28
- [ ] `agendaV1Writable_` — linha 36
- [ ] `agendaV1Rows_` — linha 42
- [ ] `agendaV1Public_` — linha 46
- [ ] `agendaV1Authorized_` — linha 51
- [ ] `agendaTecnicosV1_` — linha 61

### multiuser.txt (34)

- [ ] `setupAuthStorage_` — linha 15
- [ ] `ensureAuthStorage_` — linha 36
- [ ] `authSheet_` — linha 54
- [ ] `handleAuthAction_` — linha 60
- [ ] `authorizeMultiUserToken_` — linha 79
- [ ] `requestCompanyIdMultiUser_` — linha 94
- [ ] `userCanAccessCompany_` — linha 104
- [ ] `authStatus_` — linha 114
- [ ] `readAuthUsers_` — linha 126
- [ ] `authBool_` — linha 154
- [ ] `authCompanyIds_` — linha 160
- [ ] `normalizeAuthEmail_` — linha 171
- [ ] `authHex_` — linha 175
- [ ] `authPasswordHashLegacy_` — linha 181
- [ ] `authPasswordDigest_` — linha 189
- [ ] `authPasswordHash_` — linha 207
- [ ] `authPasswordMatches_` — linha 212
- [ ] `authTokenHash_` — linha 223
- [ ] `authTokenMatches_` — linha 231
- [ ] `authPublicUser_` — linha 239
- [ ] `authBootstrapAdmin_` — linha 252
- [ ] `authLogin_` — linha 299
- [ ] `authCreateSession_` — linha 345
- [ ] `authUserFromToken_` — linha 366
- [ ] `authSession_` — linha 404
- [ ] `authLogout_` — linha 416
- [ ] `authUsersList_` — linha 434
- [ ] `authUserSave_` — linha 445
- [ ] `auditAuthEvent_` — linha 571
- [ ] `auditDeviceChangesMultiUser_` — linha 593
- [ ] `listAuditEventsMultiUser_` — linha 625
- [ ] `pushDeviceChangesMultiUser_` — linha 664
- [ ] `pullDeviceChangesMultiUser_` — linha 864
- [ ] `syncCompanyIdForRow_` — linha 945

### tratativas.txt (1)

- [ ] `technicianSupervisionV1_` — linha 7

### igmil, alertas.txt (19)

- [ ] `ctemSheetV1_` — linha 23
- [ ] `ctemRowsV1_` — linha 31
- [ ] `ctemEligibleV1_` — linha 32
- [ ] `ctemEmailV1_` — linha 41
- [ ] `ctemRecipientEmailV1_` — linha 47
- [ ] `ctemPrefsLookupV1_` — linha 52
- [ ] `ctemPrefResponseV1_` — linha 55
- [ ] `clientTreatmentEmailPrefsGet` — linha 61
- [ ] `clientTreatmentEmailPrefsSet` — linha 68
- [ ] `ctemUsersMapV1_` — linha 92
- [ ] `ctemEventMatchesV1_` — linha 97
- [ ] `ctemCollectNewV1_` — linha 106
- [ ] `ctemMessageV1_` — linha 154
- [ ] `ctemUpdateQueueRowV1_` — linha 168
- [ ] `ctemSendPendingV1_` — linha 179
- [ ] `ctemProcessV1_` — linha 223
- [ ] `ctemInstallHomologationV1_` — linha 228
- [ ] `ctemStopFromEditorV1_` — linha 241
- [ ] `clientTreatmentEmailStatusAdminV1` — linha 248

### ClientPortalTreatments.txt (8)

- [ ] `clientTreatmentActorV2_` — linha 3
- [ ] `clientTreatmentAuthorized_` — linha 9
- [ ] `clientTreatmentSheetV1_` — linha 22
- [ ] `clientPortalTreatmentTopics` — linha 27
- [ ] `clientPortalTreatmentList` — linha 36
- [ ] `clientPortalTreatmentPost` — linha 43
- [ ] `clientPortalTreatmentInbox` — linha 72
- [ ] `clientTreatmentAppV2_` — linha 97

### ClientPortal.txt (174)

- [ ] `call` — linha 754
- [ ] `setMessage` — linha 759
- [ ] `setLoginBusy` — linha 763
- [ ] `showLogin` — linha 788
- [ ] `showDashboard` — linha 795
- [ ] `v57SetAdminCentralMode` — linha 800
- [ ] `v57AdminRefreshNav` — linha 809
- [ ] `v53AdminBar` — linha 810
- [ ] `v52AdminBar` — linha 828
- [ ] `v53CompanyName` — linha 831
- [ ] `v53AdminHeader` — linha 835
- [ ] `v53AdminKpi` — linha 845
- [ ] `v53AdminOpen` — linha 848
- [ ] `v53AdminOverview` — linha 861
- [ ] `v53EmptyCompanies` — linha 881
- [ ] `v53CompanyCard` — linha 884
- [ ] `v53AdminCompaniesView` — linha 893
- [ ] `v53OpenCompany` — linha 903
- [ ] `v53AdminAccess` — linha 915
- [ ] `v57Modal` — linha 923
- [ ] `v57ArchiveDialog` — linha 924
- [ ] `v57CopyConfigDialog` — linha 925
- [ ] `v53AdminValidations` — linha 926
- [ ] `v53AdminArchived` — linha 927
- [ ] `v53AdminGroups` — linha 928
- [ ] `v57RenderLoaded` — linha 943
- [ ] `load` — linha 955
- [ ] `safeNum` — linha 963
- [ ] `formatPortalDate` — linha 967
- [ ] `statusBucket` — linha 972
- [ ] `v54ActionBucket` — linha 979
- [ ] `renderKanban` — linha 984
- [ ] `openImprovementFromKanban` — linha 1008
- [ ] `renderTrainingAndDds` — linha 1019
- [ ] `renderRecentRecords` — linha 1047
- [ ] `trainingStatusClass` — linha 1059
- [ ] `renderExecutiveAttention` — linha 1065
- [ ] `renderTrainingWorkers` — linha 1079
- [ ] `draw` — linha 1098
- [ ] `managerOpenProblems` — linha 1114
- [ ] `printManagerPlan` — linha 1122
- [ ] `renderImprovementPlan` — linha 1145
- [ ] `downloadPublishedReport` — linha 1181
- [ ] `renderReportHighlights` — linha 1197
- [ ] `add` — linha 1204
- [ ] `renderList` — linha 1226
- [ ] `showEvidenceForm` — linha 1245
- [ ] `renderMyEvidence` — linha 1270
- [ ] `renderQueue` — linha 1308
- [ ] `adminNotice` — linha 1344
- [ ] `adminCompanies` — linha 1347
- [ ] `adminForm` — linha 1356
- [ ] `adminLoadUsers` — linha 1382
- [ ] `v5Config` — linha 1412
- [ ] `v5On` — linha 1418
- [ ] `v5Home` — linha 1419
- [ ] `v54Highlights` — linha 1420
- [ ] `v54Order` — linha 1421
- [ ] `v5Initials` — linha 1423
- [ ] `v5CompanyBrand` — linha 1424
- [ ] `v5ApplyNav` — linha 1425
- [ ] `v5Management` — linha 1433
- [ ] `v5ConfigDialog` — linha 1434
- [ ] `addRow` — linha 1450
- [ ] `applyPresetLocal` — linha 1459
- [ ] `vNode` — linha 1484
- [ ] `vButton` — linha 1485
- [ ] `vBox` — linha 1486
- [ ] `vEmpty` — linha 1490
- [ ] `vStatus` — linha 1491
- [ ] `vMetric` — linha 1492
- [ ] `vHeaderContext` — linha 1494
- [ ] `vSetNavigation` — linha 1497
- [ ] `vMark` — linha 1502
- [ ] `vRememberOverviewCopy` — linha 1503
- [ ] `vApplyView` — linha 1508
- [ ] `vSectionJump` — linha 1541
- [ ] `vAttention` — linha 1549
- [ ] `vCoverageIndividual` — linha 1563
- [ ] `vKanban` — linha 1568
- [ ] `vTraining` — linha 1571
- [ ] `vDownloadBytes` — linha 1576
- [ ] `vReportDownload` — linha 1578
- [ ] `vReports` — linha 1583
- [ ] `vHistory` — linha 1588
- [ ] `vTrendBox` — linha 1591
- [ ] `vCoverageInline` — linha 1605
- [ ] `v51IsoDay` — linha 1610
- [ ] `v51Range` — linha 1611
- [ ] `v51Date` — linha 1612
- [ ] `v51InPeriod` — linha 1613
- [ ] `v51PeriodLabel` — linha 1614
- [ ] `v51SetPeriod` — linha 1615
- [ ] `v51Rerender` — linha 1616
- [ ] `v51ControlBar` — linha 1617
- [ ] `v51Metric` — linha 1618
- [ ] `v51Scroll` — linha 1619
- [ ] `v51FilteredActivities` — linha 1620
- [ ] `v51FilteredImprovements` — linha 1621
- [ ] `v51ActivityTimeline` — linha 1622
- [ ] `v51Attention` — linha 1623
- [ ] `v51SearchDataset` — linha 1624
- [ ] `v51ApplySearch` — linha 1625
- [ ] `v51ImprovementBox` — linha 1626
- [ ] `v51MobileNav` — linha 1627
- [ ] `v51SyncMobileNav` — linha 1628
- [ ] `v51GroupOn` — linha 1629
- [ ] `v54ApplyGroupNav` — linha 1630
- [ ] `v51GroupBrand` — linha 1636
- [ ] `v54StatusClass` — linha 1640
- [ ] `v54Wrap` — linha 1641
- [ ] `v54Empty` — linha 1642
- [ ] `v56SafeNum` — linha 1643
- [ ] `v56ViewForModule` — linha 1645
- [ ] `v56MonthCounts` — linha 1646
- [ ] `v56StatusCounts` — linha 1647
- [ ] `v56ChartData` — linha 1648
- [ ] `v56ChartVisual` — linha 1669
- [ ] `v56HomeChart` — linha 1671
- [ ] `v56ModuleChart` — linha 1672
- [ ] `v56AttentionCompact` — linha 1673
- [ ] `v56HomeDashboard` — linha 1674
- [ ] `v54MetricCatalog` — linha 1675
- [ ] `v54TopMetrics` — linha 1694
- [ ] `v54Safety` — linha 1699
- [ ] `v54Corrections` — linha 1707
- [ ] `v55EvidenceCacheKey` — linha 1720
- [ ] `v55LoadEvidence` — linha 1721
- [ ] `v55LoadEvidenceFile` — linha 1722
- [ ] `v55OpenEvidenceGallery` — linha 1723
- [ ] `render` — linha 1723
- [ ] `v55EvidenceLink` — linha 1724
- [ ] `v55PhotoEvidence` — linha 1725
- [ ] `v54Activities` — linha 1727
- [ ] `v54Evolution` — linha 1732
- [ ] `v54Cipa` — linha 1738
- [ ] `v54RecordsModule` — linha 1743
- [ ] `v54AdminRecordForm` — linha 1749
- [ ] `v54Requests` — linha 1755
- [ ] `v54Training` — linha 1775
- [ ] `v54Actions` — linha 1776
- [ ] `v54Improvements` — linha 1777
- [ ] `v54Reports` — linha 1778
- [ ] `v54History` — linha 1779
- [ ] `v54OrderedModules` — linha 1780
- [ ] `ctemCallPrefsV2` — linha 1792
- [ ] `ctemRenderEmailSettingsV1` — linha 1805
- [ ] `load` — linha 1829
- [ ] `renderCompany` — linha 1858
- [ ] `renderRecentRecordsToNode` — linha 1874
- [ ] `renderClassicCompanies` — linha 1875
- [ ] `loadGroup` — linha 1881
- [ ] `renderGroup` — linha 1891
- [ ] `vDownloadReportFile` — linha 1959
- [ ] `loadGroupUnit` — linha 1960
- [ ] `vRequest` — linha 1982
- [ ] `vInput` — linha 1983
- [ ] `vSelect` — linha 1984
- [ ] `vModal` — linha 1985
- [ ] `vFormValues` — linha 1986
- [ ] `vOptionsUnits` — linha 1987
- [ ] `vAdminForm` — linha 1988
- [ ] `vUpload` — linha 2020
- [ ] `armAutoRefresh` — linha 2087
- [ ] `auditarTreatmentRole` — linha 2105
- [ ] `auditarTreatmentCompanies` — linha 2106
- [ ] `auditarTreatmentStatus` — linha 2111
- [ ] `auditarTreatmentSetup` — linha 2112
- [ ] `auditarTreatmentSyncTypes` — linha 2126
- [ ] `auditarTreatmentLoadTopics` — linha 2137
- [ ] `auditarTreatmentLoadInbox` — linha 2158
- [ ] `auditarTreatmentLoadEvents` — linha 2171
- [ ] `auditarTreatmentNewId` — linha 2187
- [ ] `auditarTreatmentPost` — linha 2191

### biblioteca tecnica.txt (2)

- [ ] `offlineKnowledgeSyncV1_` — linha 2
- [ ] `offlineKnowledgeValidateV1_` — linha 45

### clientPortalmanager.txt (30)

- [ ] `clientPortalManagerSpreadsheet_` — linha 11
- [ ] `clientPortalManagerSheet_` — linha 18
- [ ] `clientPortalGroupsSheet_` — linha 22
- [ ] `clientPortalActionUpdatesSheet_` — linha 28
- [ ] `clientPortalValiditySheet_` — linha 34
- [ ] `clientPortalRequestsSheet_` — linha 40
- [ ] `clientPortalManagerActor_` — linha 46
- [ ] `clientPortalManagerAdmin_` — linha 50
- [ ] `clientPortalJson_` — linha 55
- [ ] `clientPortalSyncRowsByTable_` — linha 62
- [ ] `clientPortalNestedPayload_` — linha 79
- [ ] `clientPortalCompanyCatalog_` — linha 86
- [ ] `clientPortalGroups_` — linha 118
- [ ] `clientPortalGroupCanAccess_` — linha 130
- [ ] `clientPortalAccessibleCompanyIds_` — linha 136
- [ ] `clientPortalMaskCpf_` — linha 147
- [ ] `clientPortalCipaByCompany_` — linha 153
- [ ] `clientPortalLatestActionUpdates_` — linha 219
- [ ] `clientPortalValidityRows_` — linha 234
- [ ] `clientPortalRequestRows_` — linha 244
- [ ] `clientPortalSnapshotSummary_` — linha 253
- [ ] `clientPortalManagerBundle` — linha 265
- [ ] `clientPortalAdminSaveGroup` — linha 301
- [ ] `clientPortalAdminDeleteGroup` — linha 321
- [ ] `clientPortalCanAccessManagerCompany_` — linha 329
- [ ] `clientPortalActionSetStatus` — linha 335
- [ ] `clientPortalAdminSaveValidity` — linha 352
- [ ] `clientPortalServiceRequestSave` — linha 364
- [ ] `clientPortalAdminRequestStatus` — linha 376
- [ ] `clientPortalCipaReportData` — linha 386

### GrupoEmpresariais.txt (66)

- [ ] `agErr_` — linha 23
- [ ] `agRun_` — linha 24
- [ ] `agText_` — linha 25
- [ ] `agId_` — linha 26
- [ ] `agNow_` — linha 27
- [ ] `agDate_` — linha 28
- [ ] `agFlag_` — linha 29
- [ ] `agCnpj_` — linha 30
- [ ] `agSheet_` — linha 31
- [ ] `agCipaVisibleGroup_` — linha 32
- [ ] `agCipaVisibleUnit_` — linha 33
- [ ] `agRows_` — linha 34
- [ ] `agWriteRow_` — linha 35
- [ ] `agWithLock_` — linha 36
- [ ] `agHash_` — linha 37
- [ ] `agPassHash_` — linha 38
- [ ] `agUsername_` — linha 39
- [ ] `agValidUsername_` — linha 40
- [ ] `agUserPublic_` — linha 41
- [ ] `agAdmin_` — linha 42
- [ ] `agActor_` — linha 43
- [ ] `agRequire_` — linha 44
- [ ] `agAdminOnly_` — linha 45
- [ ] `agGroup_` — linha 46
- [ ] `agUnit_` — linha 47
- [ ] `agScope_` — linha 48
- [ ] `agLog_` — linha 49
- [ ] `agNormKey_` — linha 58
- [ ] `agAppGroupId_` — linha 59
- [ ] `agPublishedCatalog_` — linha 60
- [ ] `agValidCnpjSoft_` — linha 66
- [ ] `agReconcilePublishedGroups_` — linha 73
- [ ] `agSyncGroupsFromApp` — linha 176
- [ ] `agLogin` — linha 178
- [ ] `agLogout` — linha 181
- [ ] `agBootstrap` — linha 182
- [ ] `agUnitPublic_` — linha 183
- [ ] `agCipaPublic_` — linha 184
- [ ] `agCipaStatus_` — linha 185
- [ ] `agVisitPublic_` — linha 186
- [ ] `agActionPublic_` — linha 187
- [ ] `agSaveGroup` — linha 188
- [ ] `agSaveUnit` — linha 189
- [ ] `agBulkUnits` — linha 190
- [ ] `agSaveCipa` — linha 191
- [ ] `agSaveGroupUser` — linha 192
- [ ] `agSaveVisit` — linha 193
- [ ] `agPublishVisit` — linha 194
- [ ] `agSaveAction` — linha 195
- [ ] `agVerifyEvidence` — linha 196
- [ ] `agFolder_` — linha 197
- [ ] `agFileBlob_` — linha 198
- [ ] `agUploadFile` — linha 199
- [ ] `agGetFile` — linha 200
- [ ] `agUnitPanel` — linha 201
- [ ] `agGetPanelPdf` — linha 202
- [ ] `agAudit` — linha 203
- [ ] `agAvailablePanels` — linha 206
- [ ] `agArchiveGroup` — linha 209
- [ ] `agArchiveUnit` — linha 210
- [ ] `agGroupRollup` — linha 212
- [ ] `agUnifiedLogin` — linha 217
- [ ] `agUnitPortalData` — linha 232
- [ ] `agPhotoEvidenceList` — linha 262
- [ ] `agPhotoEvidenceFile` — linha 263
- [ ] `agUnitCompanyLogo` — linha 265

### ClientPortalBackend.txt (82)

- [ ] `clientPortalPermissions_` — linha 13
- [ ] `clientPortalDefaultPermissions_` — linha 22
- [ ] `clientPortalUsername_` — linha 27
- [ ] `clientPortalValidUsername_` — linha 33
- [ ] `clientPortalSyntheticEmail_` — linha 37
- [ ] `clientPortalLogin` — linha 41
- [ ] `clientPortalAuthorizedUser_` — linha 85
- [ ] `clientPortalLogout` — linha 93
- [ ] `clientPortalArchiveSheet_` — linha 101
- [ ] `clientPortalArchivedMap_` — linha 105
- [ ] `clientPortalSnapshotCache_` — linha 113
- [ ] `clientPortalFindSnapshot_` — linha 130
- [ ] `clientPortalPublishedCompaniesCatalog_` — linha 142
- [ ] `clientPortalRow_` — linha 165
- [ ] `clientPortalRows_` — linha 194
- [ ] `clientPortalSummary_` — linha 202
- [ ] `clientPortalPendingTrainingRows_` — linha 220
- [ ] `clientPortalPanelConfigSheet_` — linha 265
- [ ] `clientPortalPanelDefaults_` — linha 276
- [ ] `clientPortalPanelPreset_` — linha 289
- [ ] `clientPortalPanelConfigRows_` — linha 318
- [ ] `clientPortalPanelNormalize_` — linha 331
- [ ] `clientPortalResolvedPanelConfig_` — linha 357
- [ ] `clientPortalResolvedGroupPanelConfig_` — linha 361
- [ ] `clientPortalPanelAdmin_` — linha 365
- [ ] `clientPortalAdminPanelConfig` — linha 368
- [ ] `clientPortalAdminSavePanelConfig` — linha 374
- [ ] `clientPortalDeviceTableCache_` — linha 385
- [ ] `clientPortalDeviceRowsByTable_` — linha 404
- [ ] `clientPortalNestedRecordPayload_` — linha 409
- [ ] `clientPortalAggregateWorkforce_` — linha 410
- [ ] `clientPortalManagementSummary_` — linha 414
- [ ] `clientPortalIndexRows_` — linha 475
- [ ] `clientPortalPhotoEvidenceCatalog_` — linha 478
- [ ] `clientPortalPhotoEvidenceSummary_` — linha 523
- [ ] `clientPortalPhotoEvidencePublicItems_` — linha 528
- [ ] `clientPortalPhotoEvidenceList` — linha 531
- [ ] `clientPortalPhotoEvidenceFileData_` — linha 535
- [ ] `clientPortalPhotoEvidenceFile` — linha 543
- [ ] `clientPortalLogoCandidate_` — linha 548
- [ ] `clientPortalCompanyLogoData_` — linha 549
- [ ] `clientPortalCompanyLogo` — linha 555
- [ ] `clientPortalManagementRecordSheet_` — linha 560
- [ ] `clientPortalManagementRecordRows_` — linha 568
- [ ] `clientPortalManagementRecordPublic_` — linha 574
- [ ] `clientPortalManagementRecords_` — linha 582
- [ ] `clientPortalAdminSaveManagementRecord` — linha 593
- [ ] `clientPortalSubmitRequest` — linha 611
- [ ] `clientPortalCipaInfo_` — linha 622
- [ ] `clientPortalData` — linha 637
- [ ] `clientPortalPublishedReport_` — linha 725
- [ ] `clientPortalReportDriveId_` — linha 740
- [ ] `clientPortalReportPdf` — linha 745
- [ ] `clientPortalEvidenceRows_` — linha 782
- [ ] `clientPortalEvidenceSummary_` — linha 788
- [ ] `clientPortalEvidenceSheet_` — linha 798
- [ ] `clientPortalEvidenceFolder_` — linha 806
- [ ] `clientPortalSubmitEvidence` — linha 817
- [ ] `clientPortalEvidenceQueue` — linha 871
- [ ] `clientPortalMyEvidence` — linha 888
- [ ] `clientPortalReviewEvidence` — linha 906
- [ ] `clientPortalEvidencePhoto` — linha 937
- [ ] `clientPortalSharePayload_` — linha 978
- [ ] `clientPortalDeviceSstRecords_` — linha 995
- [ ] `clientPortalOperationalSummary_` — linha 1020
- [ ] `clientPortalLiteCompany_` — linha 1047
- [ ] `clientPortalStartData` — linha 1058
- [ ] `clientPortalCompanyData` — linha 1066
- [ ] `clientPortalAdminStats` — linha 1081
- [ ] `clientPortalAdminPendingValidations` — linha 1086
- [ ] `clientPortalAdminCopyPanelConfig` — linha 1092
- [ ] `clientPortalAdminArchivePanel` — linha 1095
- [ ] `clientPortalAdminArchivedPanels` — linha 1102
- [ ] `clientPortalAdminRestorePanel` — linha 1105
- [ ] `clientPortalAdminActor_` — linha 1116
- [ ] `clientPortalContactEmailValidV1_` — linha 1124
- [ ] `clientPortalContactSheetV1_` — linha 1129
- [ ] `clientPortalContactMapV1_` — linha 1143
- [ ] `clientPortalContactEmailV1_` — linha 1152
- [ ] `clientPortalContactSaveV1_` — linha 1160
- [ ] `clientPortalAdminUsers` — linha 1174
- [ ] `clientPortalAdminSaveClient` — linha 1189

### gs central.txt (93)

- [ ] `setupAuditar` — linha 22
- [ ] `configurarGoogleDrive` — linha 63
- [ ] `configurarAssistenteIA` — linha 69
- [ ] `removerConfiguracaoAssistenteIA` — linha 80
- [ ] `verificarAssistenteIA` — linha 88
- [ ] `testarAssistenteIA` — linha 99
- [ ] `doPost` — linha 124
- [ ] `pushDeviceChanges_` — linha 311
- [ ] `pullDeviceChanges_` — linha 456
- [ ] `ensureDeviceSyncStorage_` — linha 513
- [ ] `connectGoogleDrive_` — linha 523
- [ ] `uploadReportToDrive_` — linha 537
- [ ] `uploadPgrToDrive_` — linha 593
- [ ] `uploadMediaAsset_` — linha 633
- [ ] `downloadMediaAsset_` — linha 691
- [ ] `lookupMediaAsset_` — linha 721
- [ ] `listMediaManifest_` — linha 764
- [ ] `parseMediaEntityDescription_` — linha 800
- [ ] `parseMediaIdDescription_` — linha 810
- [ ] `mediaIdForEntity_` — linha 816
- [ ] `safeMediaId_` — linha 822
- [ ] `authorizedPgrBlob_` — linha 827
- [ ] `ensureDriveRootFolder_` — linha 844
- [ ] `findOrCreateDriveFolder_` — linha 848
- [ ] `findOrCreateCompanyDriveFolder_` — linha 853
- [ ] `prepareCompanyDriveFolder_` — linha 895
- [ ] `formatCnpj_` — linha 907
- [ ] `safeDriveName_` — linha 917
- [ ] `runAiAssistant_` — linha 925
- [ ] `aiGenerationConfig_` — linha 1342
- [ ] `aiJsonFallbackInstruction_` — linha 1371
- [ ] `aiLooksLikeInvalidArgument_` — linha 1405
- [ ] `aiPhotoJsonFallbackInstruction_` — linha 1409
- [ ] `aiNormalizeChecklistPhotoResult_` — linha 1428
- [ ] `aiNormalizeSafetyObservationPhotoResult_` — linha 1445
- [ ] `aiSafeDeadlineDays_` — linha 1464
- [ ] `aiSafePriority_` — linha 1470
- [ ] `aiSafeConfidence_` — linha 1478
- [ ] `aiStringArray_` — linha 1485
- [ ] `parseAiJson_` — linha 1493
- [ ] `extractGeminiFinishReason_` — linha 1516
- [ ] `aiSafetyInstructions_` — linha 1525
- [ ] `aiUserPrompt_` — linha 1538
- [ ] `aiOutputSchema_` — linha 1770
- [ ] `extractGeminiText_` — linha 2213
- [ ] `panelCompanyLogoDataUri_` — linha 2227
- [ ] `publicPanelPayload_` — linha 2279
- [ ] `doGet` — linha 2322
- [ ] `registrarVoto` — linha 2372
- [ ] `publishCipaElection_` — linha 2429
- [ ] `closeCipaElection_` — linha 2503
- [ ] `getCipaStatus_` — linha 2516
- [ ] `getCipaParticipation_` — linha 2578
- [ ] `findCipaElection_` — linha 2614
- [ ] `countVotes_` — linha 2636
- [ ] `savePanelPayload_` — linha 2643
- [ ] `findPanelPayload_` — linha 2658
- [ ] `ensureSheet_` — linha 2671
- [ ] `ensureCipaStorage_` — linha 2692
- [ ] `normalizeDigits_` — linha 2707
- [ ] `hashIdentity_` — linha 2711
- [ ] `getSpreadsheet_` — linha 2715
- [ ] `getSheet_` — linha 2726
- [ ] `findRowByToken_` — linha 2733
- [ ] `upsertByToken_` — linha 2743
- [ ] `deleteRowsForToken_` — linha 2749
- [ ] `hashCode_` — linha 2757
- [ ] `installAutomaticTrigger_` — linha 2766
- [ ] `processAutomaticNotifications` — linha 2775
- [ ] `sendCompanyAlerts_` — linha 2795
- [ ] `sendWeeklyReportIfDue_` — linha 2883
- [ ] `sendMonthlyReportIfDue_` — linha 2913
- [ ] `sendTestNotification_` — linha 2949
- [ ] `appendExecutiveProblems_` — linha 2983
- [ ] `createMonthlyPdf_` — linha 3000
- [ ] `createWeeklyPdf_` — linha 3067
- [ ] `emailRecipients_` — linha 3106
- [ ] `companyPanelUrl_` — linha 3112
- [ ] `trainingStatusText_` — linha 3118
- [ ] `dueStatusText_` — linha 3123
- [ ] `emailEventSent_` — linha 3129
- [ ] `markEmailEvent_` — linha 3134
- [ ] `formatDate_` — linha 3141
- [ ] `daysUntilDate_` — linha 3145
- [ ] `safeFileName_` — linha 3154
- [ ] `escapeHtml_` — linha 3158
- [ ] `htmlTable_` — linha 3164
- [ ] `safeJsonForHtml_` — linha 3172
- [ ] `jsonResponse_` — linha 3179
- [ ] `unavailablePage_` — linha 3184
- [ ] `auditarSendReportPdfV2_` — linha 3201
- [ ] `companyGroupsSync_` — linha 3313
- [ ] `visibleItems` — linha 3344

### Votacao.txt (2)

- [ ] `showMessage` — linha 45
- [ ] `vote` — linha 46

### Index.txt (21)

- [ ] `dateParts` — linha 143
- [ ] `formatDate` — linha 143
- [ ] `daysUntil` — linha 143
- [ ] `dueText` — linha 143
- [ ] `agendaDone` — linha 144
- [ ] `dayKey` — linha 144
- [ ] `friendlyStatus` — linha 145
- [ ] `statusChip` — linha 162
- [ ] `metricCard` — linha 162
- [ ] `miniMetric` — linha 162
- [ ] `renderTable` — linha 163
- [ ] `clampBrand` — linha 165
- [ ] `rgbToHslBrand` — linha 166
- [ ] `hslToRgbBrand` — linha 182
- [ ] `rgbHexBrand` — linha 198
- [ ] `applyCompanyThemeFromLogo` — linha 201
- [ ] `setupCompanyBranding` — linha 239
- [ ] `sectorConformity` — linha 285
- [ ] `renderTrend` — linha 286
- [ ] `openTab` — linha 292
- [ ] `printExecutiveReport` — linha 292

### EpiSync.txt (17)

- [ ] `epiSyncMerge_` — linha 16
- [ ] `epiSyncStatus_` — linha 42
- [ ] `normalizeEpiSnapshot_` — linha 56
- [ ] `blankEpiSnapshot_` — linha 79
- [ ] `mergeEpiSnapshots_` — linha 83
- [ ] `ensureDeliveryStockMovements_` — linha 111
- [ ] `mergeRecordsById_` — linha 158
- [ ] `recordTime_` — linha 178
- [ ] `normalizeArray_` — linha 184
- [ ] `normalizeMap_` — linha 188
- [ ] `uniqueStrings_` — linha 195
- [ ] `earliestIso_` — linha 206
- [ ] `getEpiDataFolder_` — linha 215
- [ ] `getEpiSyncFile_` — linha 220
- [ ] `readEpiSnapshot_` — linha 227
- [ ] `writeEpiSnapshot_` — linha 236
- [ ] `configurarAuditarEpi` — linha 241
